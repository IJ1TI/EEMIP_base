# normalization 
export scale!, center!
# main transforms 
export segment!, energy_spectrum, wavelet_denoise, denseg_ts, denseg_energy_spectrum, find_zero_window
# running stat.
export moving_std, central_diff, moving_median

## NORMALIZATION 
"""
    scale!(ts::UnivariateTimeseries)
Scales the timeseries in place so that the maximal absolute amplitude is 1.
An all-zero timeseries is left unchanged.
"""
function scale!(ts::UnivariateTimeseries)
    m = maximum(abs.(ts.data))
    m > 0 || return ts
    ts.data .= ts.data./m
    return ts
end

"""
    center!(ts::UnivariateTimeseries)
Subtracts the mean from the timeseries in place.
"""
function center!(ts::UnivariateTimeseries)
    ts.data .= ts.data.-mean(ts.data)
end 

## HIGH LEVEL FUNCTIONS 

"""
    denseg_ts(ts::UnivariateTimeseries)
Denoised and segmented timeseries: `segment!(wavelet_denoise(ts))`.
"""
function denseg_ts(ts::UnivariateTimeseries)
    return segment!(wavelet_denoise(ts))
end 

"""
    denseg_energy_spectrum(ts::UnivariateTimeseries)
Energy spectrum of the denoised and segmented timeseries:
`energy_spectrum(segment!(wavelet_denoise(ts)))`.
"""
function denseg_energy_spectrum(ts::UnivariateTimeseries)
    return(energy_spectrum(segment!(wavelet_denoise(ts))))
end 


## MAIN TRANSFORM FUNCTIONS 

"""
    wavelet_denoise(ts::UnivariateTimeseries)
Wavelet denoising (translation-invariant) of the timeseries; returns a new `UnivariateTimeseries`.
"""
function wavelet_denoise(ts::UnivariateTimeseries)
    return Timeseries(denoise(ts.data, TI=true), ts.dims[1].val.data)
end

"""
    energy_spectrum(data::AbstractVecOrMat, Ts::Float64)
    energy_spectrum(ts::UnivariateTimeseries)

One-sided energy spectral density computed from `rfft` (scaled by the sampling
period `Ts`), returned as a `UnivariateSpectrum` with frequencies in MHz.
The DC bin (and the Nyquist bin for even lengths) are corrected for the missing
negative-frequency mirror.
"""
function energy_spectrum(data::AbstractVecOrMat, Ts::Float64)
    n = length(data)
    X = rfft(data) .* Ts            # continuous Fourier transform, up to sampling approximation
    S = 2 .* abs2.(X)               # one-sided energy spectral density
    S[1] /= 2                       # DC has no negative-frequency mirror
    iseven(n) && (S[end] /= 2)      # Nyquist bin has no mirror either

    S = S*energy_dens_multiplier
    freqs = rfftfreq(n, 1/Ts) * freq_multiplier # to MHz

    return Spectrum(freqs, S)
end 

function energy_spectrum(ts::UnivariateTimeseries)
    return energy_spectrum(ts.data, samplingperiod(ts))
end

"""
    segment!(ts::UnivariateTimeseries; zero_window_size = 8, threshold = 0.005)

Segments the pulse in place using the Hilbert envelope: starting from the
global maximum, searches forward and backward for a run of `zero_window_size`
samples whose envelope stays below `threshold`, and zeroes everything outside
that window. Returns `ts`.
"""
function segment!(ts::UnivariateTimeseries; zero_window_size = 8, threshold = 0.005)
    start = argmax(abs.(ts.data))
    span = abs.(hilbert(ts.data))
    borders = find_zero_window(span, start; zero_window_size = zero_window_size, threshold = threshold)
    ts.data[1:borders[1]].=0
    ts.data[borders[2]:end].=0
    return ts
end


"""
    find_zero_window(vec::AbstractVecOrMat, start::Int; zero_window_size=5, threshold=3e-3)

Searches forward and backward from `start` for the first run of
`zero_window_size` consecutive samples whose value is `≤ threshold`.

# Returns
* `(backward_index, forward_index)` — the boundaries of the zero window.
"""
function find_zero_window(vec::AbstractVecOrMat, start::Int64; zero_window_size = 5, threshold = 3e-3)
    
    # Function to find the first valid index in a given direction
    function find_index(direction::Int)
        n = direction == -1 ? 1 : length(vec)
        current_window_start = -1
        for i in start:direction:n
            if vec[i] <= threshold
                if current_window_start == -1
                    current_window_start = i
                end
                # Check if the current window meets the size requirement
                if abs(i - current_window_start) + 1 == zero_window_size
                    return direction == 1 ? i : current_window_start
                end
            else
                current_window_start = -1
            end
        end
        return n
    end

    # Search forward and backward
    forward_index = find_index(1)
    backward_index = find_index(-1)

    return backward_index, forward_index
end

# -- MOVING STATISTICS 

"""
    moving_median(ts::UnivariateTimeseries, w::Integer) -> UnivariateTimeseries

Sliding median filter of window width `w` (even `w` is rounded up to `w+1`
so the median is unambiguous). Edge samples are filled by clamping to the
nearest computed value.
"""
function moving_median(ts::UnivariateTimeseries, w::Integer)
    n = length(ts)
    T = float(eltype(ts.data))
    n == 0 && return ts

    w ≥ 1 || throw(ArgumentError("window width must be ≥ 1"))
    w < length(ts) || throw(ArgumentError("window width must be larger than length of timeseries"))

    isodd(w) || (w += 1)          # enforce odd width
    half = w ÷ 2

    out = Vector{T}(undef, n)

    @inbounds for i in (half+1):(n-half)
        out[i] = median(ts.data[i-half:i+half])
    end

    out[1:half] .= out[half+1]
    out[n-half+1:end] .= out[n-half]
    
    return Timeseries(out, ts.dims[1].val.data)
end

"""
    moving_std(ts::UnivariateTimeseries, w::Integer) -> UnivariateTimeseries

Sliding sample standard deviation of window width `w` (even `w` is rounded
up to `w+1` so the window is symmetric around each point). Edge samples are
filled by clamping to the nearest computed value.
"""
function moving_std(ts::UnivariateTimeseries, w::Integer)
    n = length(ts)
    T = float(eltype(ts.data))
    n == 0 && return ts

    w ≥ 1 || throw(ArgumentError("window width must be ≥ 1"))
    w < length(ts) || throw(ArgumentError("window width must be larger than length of timeseries"))

    isodd(w) || (w += 1)          # enforce odd width
    half = w ÷ 2

    out = Vector{T}(undef, n)

    @inbounds for i in (half+1):(n-half)
        out[i] = std(ts.data[i-half:i+half])
    end

    out[1:half] .= out[half+1]
    out[n-half+1:end] .= out[n-half]

    return Timeseries(out, ts.dims[1].val.data)
end

"""
    central_diff(ts::UnivariateTimeseries) -> UnivariateTimeseries

Approximate the derivative of a uniformly sampled timeseries using the
second-order central difference

Endpoints use one-sided second-order differences
"""
function central_diff(ts::UnivariateTimeseries)
    n = length(ts)
    n == 0 && return ts
    n < 2 && throw(ArgumentError("need at least 2 points"))

    x = ts.data
    T = float(eltype(x))
    out = Vector{T}(undef, n)

    # assume uniform sampling: Δt from the first two timestamps
    Δt = ts.dims[1][2] - ts.dims[1][1]
    Δt > 0 || throw(ArgumentError("timestamps must be strictly increasing"))
    

    @inbounds begin
        if n == 2
            # fall back to first-order difference
            d = (x[2] - x[1]) / Δt
            out[1] = d
            out[2] = d
        else
            for i in 2:n-1
                out[i] = (x[i+1] - x[i-1]) / (2Δt)
            end
            out[1] = (-3x[1] + 4x[2] - x[3]) / (2Δt)
            out[n] = (3x[n] - 4x[n-1] + x[n-2]) / (2Δt)
        end
    end

    return Timeseries(out, ts.dims[1].val.data)
end