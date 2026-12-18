
export ClassAlgType, ClassResult, classifier, register_classifier!
export init_params, classify_pulse!, save_class_res!
export class_columns, export_pairs, class_groups, xlsx_col_widths
export classify, classify_pulses
export classify_by_vct, class_generate_summary

export NaNClassifier

# -- Core protocol ------------------------------------------------------------
#
# A classification algorithm is a subtype of `Classifier` with its tunable
# parameters as fields (use `@kwdef` so it gets a keyword constructor), four methods:
#
#   init_params(classifier, ds, pulse_metaparams)           # load calibration data etc. (default: `nothing`)
#   classify_pulse!(classifier, init_params, ts, ts_ctx)  # classify one pulse -> `ClassResult`
#   save_class_res!(classifier, init_params, h5f, ds, results) # persist per-run results (default: `nothing`)
#   
# `ts_ctx` is a NamedTuple with at least `:max_volt`;
#  
#  Register a new algorithm with
# `register_classifier!(MyAlg)` at the end of its file.

"""
    ClassResult

Result of classifying a single pulse:
- `class_ts` — timeseries class (e.g. `"LF_STEP"`, `"0,5 ÷ 2,5 MHz"`, `"OW"`)
- `class_volt` — voltage class (`"1"` … `"5"`, or [`UNKNOWN_CLASS`](@ref))
- `export_params` — per-pulse extra information for the XLSX export
  (frequency peaks or rise time, depending on the algorithm)
"""
struct ClassResult
    class_ts::String
    class_volt::String
    export_params::String
end


# -- Registry -----------------------------------------------------------------

const CLASSIFIERS = Dict{String, Type{<:Classifier}}()

"""
    register_classifier!(::Type{C}) where C <: Classifier
Registers the classifier type `C` under its name, so it can be constructed with
[`classifier`](@ref)("C"). Call it at the end of the algorithm's file.
"""
register_classifier!(::Type{C}) where {C<:Classifier} = (CLASSIFIERS[string(nameof(C))] = C; C)

"""
    classifier(s::AbstractString) -> Classifier
Returns an instance of the registered classifier named `s`
(e.g. `classifier("FreqInterval")`). Throws `ArgumentError` for unknown names.
"""
function classifier(s::AbstractString)
    haskey(CLASSIFIERS, s) || throw(ArgumentError("Unknown Classifier: \"$s\". Registered: $(sort(collect(keys(CLASSIFIERS))))"))
    return CLASSIFIERS[s]()
end

## -- No classifier 

"""
    NaNClassifier <: Classifier

Default "no classifier selected" placeholder
"""
struct NaNClassifier <: Classifier end

Base.string(::C) where {C<:Classifier} = string(nameof(C))


# `struct NaNClassifier` is defined just above (loaded before DatasetSettings.jl uses it)
register_classifier!(NaNClassifier)

# -- Protocol defaults ---------------------------------------------------------

"""
    init_params(clf::Classifier, ds::DatasetSettings, pulse_meta::DataFrame)
Loads the per-run parameters of the classifier (default: `nothing`).
"""
init_params(::Classifier, ds::DatasetSettings, pulse_meta::DataFrame) = nothing

"""
    classify_pulse!(clf::Classifier, clf_params, ts::UnivariateTimeseries, ts_ctx::NamedTuple) -> ClassResult

Classifies a single pulse and returns a [`ClassResult`](@ref). `ts_ctx` carries the
per-pulse context. May mutate `ts`, hence the `!` at the end.

default: `ArgumentError`
"""
classify_pulse!(clf::Classifier, clf_params, ts::UnivariateTimeseries, ts_ctx::NamedTuple) =
    throw(ArgumentError("classify_pulse! not implemented for $(typeof(clf))!"))

"""
    save_class_res!(::Classifier, h5f::HDF5.File, params, results::Vector{ClassResult})
Persists per-run classifier results into the HDF5 dataset (default: `nothing`).
"""
save_class_res!(::Classifier, h5f::HDF5.File, params, results::Vector{ClassResult}) = nothing


"""
    class_columns(clf::Classifier) -> Vector{String}

Class labels used as columns of the classification summary sheet and as group
keys in the per-pulse XLSX export.

default: `CLASS_DEF` (`["<6LSB", "--"]`) — safe for unclassified data.
"""
class_columns(::Classifier) = CLASS_DEF

# -- XLSX export protocol defaults -------------------------------------------

# generic per-pulse column → header mappings (registration / calibration)
const XLSX_REG_PER_PULSE_DEFAULT = [:time => "Čas", :class_ts => "Dynamika", :class_volt => "Nap. třída", :max_volt => "Max. Amplituda [V]", :export_params => "Export"]
const XLSX_CALB_PER_PULSE_DEFAULT = [:class_ts => "Dynamika vstupu", :class_volt => "Nap. třída vstupu", :polarity => "Polarita", :max_volt => "Max. Amplituda [V]", :freq_peaks => "Frek. špičky [MHz]"]

"""
    export_pairs(clf::Classifier, key::String) -> Vector{Pair{Symbol,String}}

Column → header mapping for the per-pulse XLSX block of class `key`.

default: `XLSX_REG_PER_PULSE_DEFAULT`
"""
export_pairs(::Classifier, key::String) = XLSX_REG_PER_PULSE_DEFAULT

"""
    export_pairs(clf::Classifier, ::Calibration) -> Vector{Pair{Symbol,String}}

Column → header mapping for the per-pulse XLSX sheet of a calibration dataset.

default: `XLSX_CALB_PER_PULSE_DEFAULT`
"""
export_pairs(::Classifier, ::Calibration) = XLSX_CALB_PER_PULSE_DEFAULT


# -- In-memory, testing -------------------------------------------------------------

"""
    classify_pulses(clf::Classifier, clf_params, ts_list, meta::DataFrame) -> Vector{ClassResult}

Classifies a list of timeseries in memory (no HDF5 involved) — the testable
core of [`classify`](@ref). `meta` must provide a `:max_volt` column aligned
with `ts_list`.
""" 
function classify_pulses(clf::Classifier, clf_params, ts_list, meta::DataFrame)
    results = Vector{ClassResult}(undef, length(ts_list))
    for (i, ts) in enumerate(ts_list)
        results[i] = classify_pulse!(clf, clf_params, ts, (max_volt = meta.max_volt[i],))
    end
    return results
end

# -- HDF5 driver -----------------------------------------------------------------

"""
    classify(ds::DatasetSettings, clf = nothing; skip = nothing)

Classifies every pulse of the channel dataset described by `ds`. The classifier
is resolved as: explicit `clf` argument, else `ds.classifier` (see
[`DatasetSettings`](@ref)) — e.g. `DatasetSettings(...; classifier = FreqInterval())`
or `ds.classifier = classifier("FreqInterval")`.

Reads `pulse_metadata`, runs
[`classify_pulse!`](@ref) per pulse (skipping pulses whose `class_ts` is in
`skip`, default `("<6LSB",)`), writes the updated `class_ts` / `class_volt`
columns back into the HDF5 dataset, calls [`save_class_res!`](@ref), and records
the classifier name in the `classifier` attribute of the channel group (used by
`export_to_xlsx`).
"""
function classify(ds::DatasetSettings, clf::Union{Classifier, Nothing} = nothing; skip::Tuple = (CLASS_DEF[1],))

    clf = clf === nothing ? ds.classifier : clf
    clf isa NaNClassifier &&
        throw(ArgumentError("No classifier selected: pass `clf` or set `ds.classifier` (e.g. `ds.classifier = FreqInterval()`)"))

    path = get_dataset_path_hdf(ds)

    @info "Classification started for $(path)!"

    h5open(path, "r+") do h5f

        pulse_metadata = h5_to_df(h5f, "", "pulse_metadata")
        clf_params = init_params(clf, ds, pulse_metadata)

        results = Vector{ClassResult}(undef, nrow(pulse_metadata))

        @info "To be classified: $(nrow(pulse_metadata))!"

        for (i, name) in enumerate(pulse_metadata[!, :name])

            # skip classification of problematic regs!
            if pulse_metadata[i, :class_ts] in skip
                @debug "Skipping classification of $(name), time series type: $(pulse_metadata[i, :class_ts])!"
                results[i] = ClassResult(pulse_metadata[i, :class_ts], pulse_metadata[i, :class_volt], "")
                continue
            end

            dset = h5f[h5_joinpath("data", name)]
            ts = read_timeseries(h5f, h5_joinpath("data", name))
            a = HDF5.attrs(dset)
            ts_ctx = (max_volt = pulse_metadata[i, :max_volt],
                   LSB = get(a, "LSB", Inf),
                   Ts = get(a, "Ts", NaN))

            results[i] = classify_pulse!(clf, clf_params, ts, ts_ctx)

            i % 500 == 0 && @info "Classified $(i) pulses"
        end

        pulse_metadata[!, :class_ts] = [r.class_ts for r in results]
        pulse_metadata[!, :class_volt] = [r.class_volt for r in results]

        df_to_h5!(h5f, pulse_metadata, "", "pulse_metadata", true, true)
        save_class_res!(clf, h5f, clf_params, results)

        # remember which classifier produced the results, so export_to_xlsx
        # can parametrize its sheets by classification type
        attrs(h5f["data"])["classifier"] = string(nameof(typeof(clf)))

        @info "Classification finished!"
    end

    return nothing
end

## -- General functions ---------------------------------------------------------

"""
    function class_generate_summary(pulse_metadata::DataFrame; columns = vcat(CLASS_TS_FREQINTER, CLASS_TS_LF, CLASS_DEF))
Generates summary of classification out of `pulse_metadata`. The summary columns
are the class labels in `columns` (default: frequency intervals + LF classes +
`CLASS_DEF`; pass `class_columns(clf)` for a specific [`Classifier`](@ref)).
"""
function class_generate_summary(pulse_metadata::DataFrame; columns = vcat(CLASS_TS_FREQINTER, CLASS_TS_LF, CLASS_DEF))

    summary_dataframe = hcat(DataFrame("Nap. Třída"=>XLSX_CLASS_VOLTAGE), DataFrame(zeros(Int,length(XLSX_CLASS_VOLTAGE),length(columns)), columns))
    long = DataFrames.combine(groupby(pulse_metadata, [:class_ts, :class_volt]), nrow => :count)

    above_first_class = 0

    for row in eachrow(long)
        if !(row.class_ts in columns)
            @warn "$(row.class_ts) is not supported for export to XLSX!"
            continue
        end

        if row.class_volt in CLASS_VOLTAGE
            index = parse(Int, row.class_volt)
            if index > 1
                above_first_class += row.count
            end 
            summary_dataframe[parse(Int, row.class_volt), row.class_ts] = row.count
        end
        summary_dataframe[end, row.class_ts]+=row.count
    end 

    return summary_dataframe, above_first_class, sum(summary_dataframe[end, 2:end])
end 


"""
    classify_by_vct(voltage_ampl::Float64, i::Int64, vct::DataFrame)
Assigns the voltage class of an amplitude: the first row of column `i` of the
voltage class table `vct` whose threshold exceeds `voltage_ampl` (or one past
the last row if none does).
"""
function classify_by_vct(voltage_ampl::Float64, i::Int64, vct::DataFrame)
    found = findfirst(x->x>voltage_ampl, vct[:, i])
    isnothing(found) && return string(size(vct)[1]+1)
    return string(found)
end

## -- algorithms (each file ends with register_classifier!(...)) ----------------

include("lf_common.jl")
include("freq_interval.jl") 
