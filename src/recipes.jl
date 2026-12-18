
export plot!, plot, label_timeplot!, label_spectraplot!, spectrumplot, spectrumplot!

# transforms into observables 

const MayObs{T} = Union{T, Makie.Observable{<:T}}

"""
    label_timeplot!(ax)
Sets the default labels for a timeseries axis: x = "Čas [ns]", y = "Amplituda [V]".
"""
function label_timeplot!(ax::MayObs{Makie.Axis})
    ax.xlabel = "Čas [ns]"
    ax.ylabel = "Amplituda [V]"
    ax.limits = (nothing, nothing)
    ax.xticks = Makie.automatic

end

"""
    label_spectraplot!(ax)
Sets the default labels and limits for a spectrum axis: x = "Frekvence [MHz]",
y = "Spektrální hustota [V^2/MHz^2]".
"""
function label_spectraplot!(ax::MayObs{Makie.Axis})
    ax.limits = ((-2,80),nothing)
    ax.xticks = [1,3,6,10,15,20,25,30,40,50,60,70,80]
    ax.xlabel = "Frekvence [MHz]"
    ax.ylabel = "Spektrální hustota [V^2/MHz^2]"
end

# recipe for timeseries 
"""
    plot!(ax::Makie.Axis, s::UnivariateTimeseries; kwargs...)
Plots a `UnivariateTimeseries` into an existing axis with `lines!` and applies
[`label_timeplot!`](@ref).
"""
function Makie.plot!(
        ax::Makie.Axis, s::MayObs{<:UnivariateTimeseries}; kwargs...
    )
    p = lines!(ax, s; kwargs...)
    label_timeplot!(ax)
    return p
end

"""
    plot(s::UnivariateTimeseries; axis = (), kwargs...)
Plots a `UnivariateTimeseries` into a new `Figure`/`Axis` and applies
[`label_timeplot!`](@ref). Returns the `FigureAxisPlot`.
"""
function Makie.plot(s::MayObs{<:UnivariateTimeseries}; axis = (), kwargs...)
    f = Figure()
    ax = Axis(f[1, 1]; axis...)
    p = lines!(ax, s; kwargs...)
    label_timeplot!(ax)
    return Makie.FigureAxisPlot(f, ax, p)
end

## recipe for peaks 
@recipe SpectrumWithPeaks begin

    color = :blue
    linewidth = 2
    linestyle = :solid
    label = ""
    
end

function Makie.convert_arguments(::Type{<:SpectrumWithPeaks}, s::UnivariateSpectrum)
    return (s,)
end

function Makie.plot!(p::SpectrumWithPeaks; kwargs...)
    s = p[1]                    # Observable{<:UnivariateSpectrum} — always
    lines!(p, s; linewidth = p.linewidth, linestyle = p.linestyle, label = p.label, color = p.color)                # plotting into a plot = subplot into its scene

    pk  = lift(find_peaks, s)
    pos = lift(q -> Point2f.(q.freq_peaks, q.absolute_power_peaks), pk)
    scatter!(p, pos; color = :black)

    txt = lift((q) -> ["$(round(f; digits = 2))" for f in q.freq_peaks], pk)
    text!(p, pos; text = txt, align = (:center, :bottom))
    return p
end

# axis-level

"""
    spectrumplot!(ax::Makie.Axis, s::UnivariateSpectrum; kwargs...)
Plots a `UnivariateSpectrum` with detected peaks (see [`spectrumplot`](@ref))
into an existing axis and applies [`label_spectraplot!`](@ref).
"""
function spectrumplot!(ax::Makie.Axis, s::MayObs{<:UnivariateSpectrum}; kwargs...)
    label_spectraplot!(ax)
    return spectrumwithpeaks!(ax, s; kwargs...)
end

# figure-level: the macro-generated version returns FigureAxisPlot with a real .axis
"""
    spectrumplot(s::UnivariateSpectrum; kwargs...)
Plots a `UnivariateSpectrum` in a new figure using the `SpectrumWithPeaks`
recipe: the spectrum line plus markers at the peaks found by
[`find_peaks`](@ref), annotated with their frequencies, and applies
[`label_spectraplot!`](@ref) to the axis. Returns the `FigureAxisPlot`.
"""
function spectrumplot(s::MayObs{<:UnivariateSpectrum}; kwargs...)
    fap = spectrumwithpeaks(s; kwargs...)
    label_spectraplot!(fap.axis)
    return fap
end