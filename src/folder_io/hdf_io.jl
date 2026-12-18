
export read_timeseries, h5_to_df, df_to_h5!, h5_joinpath, h5_export_by_key

# -- READING TIMESERIES 

"""
    function read_timeseries(h5::HDF5.File, hdfpath::String)
Reads timeseries from HDF file on `hdfpath`
"""
function read_timeseries(h5::HDF5.File, hdfpath::String)
    @debug "HDF Reading: $(hdfpath)"
    x = read(h5, hdfpath)
    Ts = Ts_base
    try
        Ts = read_attribute(h5[hdfpath], "Ts") * ts_multiplier
    catch
        @warn "Problem with reading Ts from HDF. Using $(Ts_base)!"
    end
    t = 0:Ts:(length(x) - 1) * Ts
    return Timeseries(x, t)
end

"""
    function read_timeseries(ds::DatasetSettings, id::Int64)
Reads timeseries from the HDF5 file `get_dataset_path_hdf(ds)`, `id`-th entry
of the `data` group (`id` keys from `keys(h5file["data"])`)
"""
function read_timeseries(ds::DatasetSettings, id::Int64)
    h5open(get_dataset_path_hdf(ds), "r") do h5
        data_hdf_path = get_hdf_path(ds, "data")
        name = keys(h5[data_hdf_path])[id]
        return read_timeseries(h5, h5_joinpath(data_hdf_path, name))
    end
end

# -- READING METADATA FROM HDF 
# - GENERAL DF IO 
"""
    df_to_h5!(h5::HDF5.File, df::AbstractDataFrame, hdf_path::String, name::String, keys::Vector{String} = names(df))
    df_to_h5!(h5::HDF5.File, df::AbstractDataFrame, hdf_path::String, name::String, save_TS_class::Bool, save_V_class::Bool)

Writes columns of `df` as datasets under the group `hdf_path/name` (one dataset
per column in `keys`; the two-`Bool` variant writes only the `class_ts` /
`class_volt` columns that are set to `true`).
"""
function df_to_h5!(h5::HDF5.File, df::AbstractDataFrame, hdf_path::String, name::String, keys::Vector{String}= names(df))
    hdf_path = hdf_path*"/"*name
    for c in keys
        if haskey(h5, hdf_path*"/$(c)")
            write(h5[hdf_path*"/$(c)"], df[!, c])
        else 
            h5[hdf_path*"/$(c)"] = df[!, c]
        end
    end
end

function df_to_h5!(h5::HDF5.File, df::AbstractDataFrame, hdf_path::String, name::String, save_TS_class::Bool, save_V_class::Bool)
    keys = String[]
    save_TS_class ? append!(keys, ["class_ts"]) : nothing 
    save_V_class ? append!(keys, ["class_volt"]) : nothing 
    df_to_h5!(h5, df, hdf_path, name, keys)
end

"""
    h5_to_df(h5::HDF5.File, hdf_path::String, name::String)
Reads the group `hdf_path/name` (one dataset per column) into a `DataFrame`.
"""
function h5_to_df(h5::HDF5.File, hdf_path::String, name::String)
    hdf_path = hdf_path*"/"*name
    cols = keys(h5[hdf_path])
    return DataFrame([c => h5[hdf_path*"/"*c] |> read for c in cols])
end

# -- Utils 

"""
    h5_joinpath(parts::AbstractString...)
Joins HDF5 path parts with `"/"`, e.g. `h5_joinpath("CH1", "data", name)` -> `"CH1/data/<name>"`.
"""
function h5_joinpath(parts::AbstractString...)
    join(parts, "/")
end

# -- Export the data from hdfs 

"""
    h5_export_by_key(origin::AbstractString, target::AbstractString, key::AbstractString; channels::Vector{String} = CHANNELS)

Copies every timeseries whose `class_ts` equals `key` from the `origin` HDF5
file into `target` (grouped under a `key` group), preserving the `Ts` and
`LSB` attributes. Current-layout files (single channel per file, `data` group
and `pulse_metadata` at the root) are exported as a whole; legacy files with
per-channel groups (`CH1/pulse_metadata`, `CH1/data/...`) are exported per
`channels` entry. Keys absent from the metadata are skipped with an info
message.
"""
function h5_export_by_key(origin::AbstractString, target::AbstractString, key::AbstractString; channels::Vector{String} = CHANNELS)
    origin == target && throw(ErrorException("Could not use same origin and target hdf files!"))

    h5open(origin, "r") do h5d_origin
        h5open(target, "cw") do h5d_target
            if haskey(h5d_origin, "data") && haskey(h5d_origin, "pulse_metadata")
                # current layout: one channel per file, everything at the root
                _h5_export_by_key!(h5d_origin, h5d_target, "", "data", key, origin)
            else
                # legacy layout: per-channel groups
                for channel in channels
                    haskey(h5d_origin, channel) || continue
                    _h5_export_by_key!(h5d_origin, h5d_target, channel, h5_joinpath(channel, "data"), key, "$(origin)/$(channel)")
                end
            end
        end
    end
end

function _h5_export_by_key!(h5d_origin::HDF5.File, h5d_target::HDF5.File, meta_hdf_path::AbstractString, data_prefix::AbstractString, key::AbstractString, origin_label::AbstractString)
    df = h5_to_df(h5d_origin, meta_hdf_path, "pulse_metadata")
    if !(key in unique(df[!, :class_ts]))
        @info "Key $(key) not in $(origin_label)"
        return
    end
    counter = 0

    for name in df[df.class_ts .== key, :name]
        target_hdf_path = h5_joinpath(key, name)
        origin_hdf_path = h5_joinpath(data_prefix, name)
        h5d_target[target_hdf_path] = read(h5d_origin, origin_hdf_path)
        Ts = read_attribute(h5d_origin[origin_hdf_path], "Ts")
        LSB = read_attribute(h5d_origin[origin_hdf_path], "LSB")
        HDF5.attributes(h5d_target[target_hdf_path])["LSB"] = LSB
        HDF5.attributes(h5d_target[target_hdf_path])["Ts"] = Ts
        counter += 1
    end

    @info "Exported $(counter) timeseries of type $(key) from $(origin_label)"
end
