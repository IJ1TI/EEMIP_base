export find_peaks

# -- FEATURES 

# -- Simple raw features 

"""
    get_amplitude(ts)
Maximal absolute amplitude of the timeseries (or of a raw vector/matrix).
"""
function get_amplitude(ts::AbstractTimeseries)
    return get_amplitude(ts.data)
end 

function get_amplitude(ts::AbstractVecOrMat)
    return maximum(abs.(ts))
end 

"""
    get_amplitude_pp(ts)
Peak-to-peak amplitude of the timeseries (or of a raw vector/matrix): `maximum - minimum`.
"""
function get_amplitude_pp(ts::AbstractTimeseries)
    return get_amplitude_pp(ts.data)
end 

function get_amplitude_pp(ts::AbstractVecOrMat)
    return maximum(ts) - minimum(ts)
end 

"""
    lsb_estimate(data::AbstractVecOrMat{Float64})
Estimates the digitizer LSB as the smallest nonzero absolute difference
between consecutive samples (`Inf` if all differences are zero).
"""
function lsb_estimate(data::AbstractVecOrMat{Float64})
    return minimum(filter(!iszero, abs.(@view(data[2:end]) .- @view data[1:end-1])); init=Inf)
end

"""
    refresh_estimate(data::AbstractVecOrMat{Float64})
First difference of the series `data[2] - data[1]`, used as a sampling-period
estimate from a CSV time column.
"""
function refresh_estimate(data::AbstractVecOrMat{Float64})
    return  data[2] - data[1]
end 

"""
    trigger_pos(data::AbstractVecOrMat{Float64})
Index of the sample closest to zero (the trigger position).
"""
function trigger_pos(data::AbstractVecOrMat{Float64})
    return argmin(abs.(data))
end 

# -- Peaks 
"""
    PeakParams

Result of [`find_peaks`](@ref): `freq_peaks` (frequencies [MHz], sorted by
descending height), `relative_power_peaks` (heights relative to the strongest
peak) and `absolute_power_peaks` (spectral density at the peaks).
"""
struct PeakParams
    freq_peaks::Vector{Float64}
    relative_power_peaks::Vector{Float64}
    absolute_power_peaks::Vector{Float64}
end

"""
    function find_peaks(es::UnivariateSpectrum; window_size = 1, height_ratio = 1.0, prominence_ratio=0.1)
Find Peaks in given `::DataSeries`

# Params:
* `window_size=1` Size of window, only one peak per window is allowed
* `height_ratio=0.3` Only points with height higher than this threshold relative to maximal amplitude are allowed
* `prominence_ratio=0.3` Only points with prominence higher than this threshold relative to maximal amplitude are allowed

"""
function find_peaks(es::UnivariateSpectrum; window_size = 1, height_ratio = 0.3, prominence_ratio=0.3)
    
    max_val = maximum(es.data)

    pks = findmaxima(es.data, Int64(window_size))
    peakheights!(pks; min=height_ratio*max_val)
    peakproms!(pks; min=prominence_ratio*max_val)

    sort_i = sortperm(pks.heights; rev = true)
    indices_sorted = pks.indices[sort_i]
    max_power = maximum(es.data[indices_sorted], init=-Inf)
    freq_peaks = [es.dims[1][i] for i in indices_sorted]
    absolute_power = es.data[indices_sorted]
    relative_power = absolute_power./max_power

    return PeakParams(freq_peaks, relative_power, absolute_power)
end

# - ZERO CROSSINGS 

"""
    function count_zero_crossings_hysteresis(val_vec::AbstractVector, threshold::Float64=0.0; center::Float64 = 0.0)
Computes number of zero(`center`) crossings with histeresis defined by `threshold`

# Returns 
* `crossings_number`

"""
function count_zero_crossings_hysteresis(val_vec_::AbstractVector, threshold::Float64=0.0; center::Float64 = 0.0, lp_order =3, lp_bw = 0.005)
    
    val_vec = filtfilt(digitalfilter(Lowpass(lp_bw) , Butterworth(lp_order)), val_vec_)

    crossings = 0
    
    above = false 
    below = false
    in_thresh = false
    entered = false

    neg_thresh = -threshold+center
    pos_thresh = threshold+center

    for (i,val) in enumerate(val_vec)
        # Check if current and previous values are on opposite sides of zero
        # AND both are outside the hysteresis threshold
        if (val >= neg_thresh && val <= pos_thresh) 
            in_thresh = true
        elseif  (val < neg_thresh)
            in_thresh = false 
            if entered && above
                crossings+=1
                above = false
            end
            below = true 
        elseif  (val > pos_thresh)
            in_thresh = false 
            if entered && below
                crossings+=1
                below = false
            end
            above = true 
        end 
        
        if (below && in_thresh) || (above && in_thresh)
            entered = true 
        end

    end
    return crossings
end 

function count_zero_crossings_hysteresis(ts::AbstractTimeseries, threshold::Float64=0.0; center::Float64 = 0.0)
    return count_zero_crossings_hysteresis(ts.data, threshold; center = center)
end 