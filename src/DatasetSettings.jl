export DatasetSettings, get_dataset_path_csv, get_dataset_path_hdf, get_etape_content, get_etape_path
export update_by_hdf_filename!, get_xlsx_path, get_idr

"""
    DatasetSettings(path, data_type::MeasType, etape, anal, channel, mp_idr, classifier = nothing)
    DatasetSettings(path, type_str::AbstractString, etape, anal, channel, mp_idr, classifier = nothing)

Bundles the classifier selection and paths:
* root `path` to data
* `data_type` ([`MeasType`](@ref); the string constructor parses `type_str`)
* `etape` (measurement etape identification)
* `anal` (measure device identification)
* `mp_idr` (measurement point identification)
* `classifier` to be applied on the data (default: [`NaNClassifier`](@ref),
  i.e. none selected)

All dataset paths should be derived from `ds` via `get_dataset_path`, `get_hdf_path`,
`get_idr`, etc.
"""
mutable struct DatasetSettings
    path::AbstractString
    data_type::MeasType
    etape::AbstractString
    anal::AbstractString
    mp_idr::AbstractString
    classifier::Classifier

    function DatasetSettings(path::AbstractString, data_type::MeasType, etape::AbstractString, anal::AbstractString,
                             mp_idr::AbstractString, classifier::Union{Classifier, Nothing} = nothing)
        isnothing(classifier) && (classifier = NaNClassifier())
        new(path, data_type, etape, anal, mp_idr, classifier)
    end
end

DatasetSettings(path::AbstractString, data_type_str::AbstractString, etape::AbstractString, anal::AbstractString,
                mp_idr::AbstractString, classifier::Union{Classifier, Nothing} = nothing) =
    DatasetSettings(path, parse(MeasType, data_type_str), etape, anal, mp_idr, classifier)

"""
    get_dataset_path(ds::DatasetSettings; postfix = "")
    get_dataset_path(ds::DatasetSettings, data_type::MeasType; postfix = "") 
Generates dataset path from `DatasetSettings` representation! 
"""
get_dataset_path_csv(ds::DatasetSettings) = ds.data_type == Calibration() ? joinpath(ds.path, string(ds.data_type), ds.etape, ds.mp_idr) : joinpath(ds.path, string(ds.data_type), ds.etape, ds.anal)

get_dataset_path_hdf(ds::DatasetSettings) = joinpath(ds.path, string(ds.data_type), ds.etape, ds.anal*"__"*ds.mp_idr*".h5d")
"""
    get_hdf_path(ds::DatasetSettings, parts::AbstractString...)
HDF5-internal path for the channel, e.g. `get_hdf_path(ds, "data")` -> `"CH1/data"`.
"""
get_hdf_path(ds::DatasetSettings, parts::AbstractString...) = h5_joinpath(parts...)

"""
    get_idr(ds::DatasetSettings; use_data_type = true)
Unique identifier of the channel dataset, e.g. `"registrace_E01_A01_CH1"`
(or without the data-type prefix when `use_data_type = false`).
"""
get_idr(ds::DatasetSettings; use_data_type = true) = use_data_type ? join([string(ds.data_type), ds.etape, ds.anal], "_" ) : join([ds.etape, ds.anal], "_")

"""
    get_etape_path(ds::DatasetSettings)W
Path of the etapa folder: `joinpath(ds.path, string(ds.data_type), ds.etape)`.
"""
get_etape_path(ds::DatasetSettings) = joinpath(ds.path, string(ds.data_type), ds.etape)
get_etape_path(ds::DatasetSettings, data_type::MeasType) = joinpath(ds.path, string(data_type), ds.etape)

"""
    get_etape_content(ds::DatasetSettings)
`readdir` of the etapa folder.
"""
get_etape_content(ds::DatasetSettings) = readdir(joinpath(ds.path, string(ds.data_type), ds.etape))

function update_by_hdf_filename!(ds::DatasetSettings, hdf_filename::AbstractString)
    anal, mp_idr = parse_hdf_name(hdf_filename)
    ds.anal = anal
    ds.mp_idr = mp_idr
end 

get_xlsx_path(ds::DatasetSettings) = joinpath(ds.path, "xlsx_export", string(ds.data_type)*"_"*ds.etape*".xlsx")
