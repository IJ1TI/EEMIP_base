
export convert_eemp_data!

include("filename_parsers.jl")
include("csv_io.jl")
include("hdf_io.jl")

## ---- CONVERSION CSV <-> HDF 

# -- PULSE METADATA GENERATOR 

generate_pulse_metadata(::Calibration) = DataFrame(
            "name" => String[], 
            "max_volt" => Float64[],  
            "class_ts" => String[],
            "class_volt" => String[],
            "polarity" => String[],
            "freq_peaks" => String[])

generate_pulse_metadata(::Registration) = DataFrame(
            "name" => String[], 
            "max_volt" => Float64[],  
            "class_ts" => String[],
            "class_volt" => String[],
            "time" => String[])

# -- FILE METADATA UPDATER 

function update_pulse_metadata(name::String, ts_matrix::Matrix{Float64}, pulse_metadata::DataFrame, curr_Ts::Float64, type::Calibration, class_ts::String)
    input_type, eq_type, cable_type = parse_metadata_from_filename(name, type)
    input_dynm, polarity, voltage_class = parse_input_type(input_type)

    max_voltage = maximum(abs.(@view ts_matrix[:,2]))
    S = energy_spectrum(@view(ts_matrix[:,2]), curr_Ts*ts_multiplier)
    
    freq_peaks = round.(find_peaks(S).freq_peaks; sigdigits = 3)
    
    if argmax(S) == 1
        freq_peaks = append!([0.0], freq_peaks)
    end 
    
    push!(pulse_metadata, [name, round(max_voltage; digits = 2), input_dynm, voltage_class, polarity, string(freq_peaks)])
end

function update_pulse_metadata(name::String, ts_matrix::Matrix{Float64}, pulse_metadata::DataFrame, curr_Ts::Float64, type::Registration, class_ts::String)
    max_voltage = maximum(abs.(@view ts_matrix[:,2]))
    time = parse_metadata_from_filename(name, type)
    push!(pulse_metadata, [name, round(max_voltage; digits = 2), class_ts, "--", time])
end

# -- CHANNEL METADATA WRITER  

function parse_channel_metadata(f5d::HDF5.File, pulse_metadata::DataFrame, num_pulses::Int64, less_than_n_lsb_num::Int64, Ts_list::AbstractVector{Float64}, LSB_list::AbstractVector{Float64}, trigg_pose::AbstractVector{Int64}, type::Registration)
    times = pulse_metadata[!, :time]
    timespan = isempty(times) ? "" : "$(times[1])-$(times[end])"
    channel_dict =  DataFrame("num_pulses"=>num_pulses, "less_than_n_lsb_num" => less_than_n_lsb_num, "Ts_list" => "$(Ts_list)", "LSB_list" => "$(LSB_list)", "trigg_pose" => "$(trigg_pose)", "timespan" => timespan)
    df_to_h5!(f5d, channel_dict, "", "metadata")
end

function parse_channel_metadata(f5d::HDF5.File, pulse_metadata::DataFrame, num_pulses::Int64, less_than_n_lsb_num::Int64, Ts_list::AbstractVector{Float64}, LSB_list::AbstractVector{Float64}, trigg_pose::AbstractVector{Int64},  type::Calibration) 
    channel_dict = DataFrame("num_pulses"=>num_pulses, "less_than_n_lsb_num" => less_than_n_lsb_num, "Ts_list" => "$(Ts_list)", "LSB_list" => "$(LSB_list)", "trigg_pose" => "$(trigg_pose)")
    df_to_h5!(f5d, channel_dict, "", "metadata")
end

# -- CLASS METADATA WRITER  

function parse_class_metadata(f5d::HDF5.File, pulse_metadata::DataFrame, type::Calibration)
    vct = generate_empty_vct()

    for row in eachrow(pulse_metadata)
        if row[:class_ts] != "01"
            update_vct!(vct, row[:class_ts], row[:class_volt], row[:max_volt])
        end 
    end 

    interpolate_missing!(vct)
    df_to_h5!(f5d, vct, "class_metadata", "vct")

end

function parse_class_metadata(f5d::HDF5.File, pulse_metadata::DataFrame, type::MeasType)
    return nothing 
end

# CSV -> HDF PARSING 

"""
    convert_eemp_data!(f5d::HDF5.File, fileset::Vector{String}, origin_path::String, meas_type::MeasType)
"""
function convert_eemp_data!(f5d::HDF5.File, fileset::Vector{AbstractString}, origin_path::AbstractString, meas_type::MeasType)

    group_name = "/data"
    channel_file_group = create_group(f5d, group_name)
    
    @info "Number of registrations: ", size(fileset)

    # file parameters 
    Ts = nothing 
    Ts_stability_flag = true
    unique_Ts = Float64[]
    unique_LSB = Float64[]
    unique_trigg_pos = Int64[]
    reg_num = 0
    less_than_n_lsb_num = 0

    # dataframes 
    pulse_metadata = generate_pulse_metadata(meas_type)
    
    for (i,file) in enumerate(fileset)

        ts_matrix = try
            read_timeseries(joinpath(origin_path, file))
        catch e
            @warn "Problematic $(file). CSV file might be corrupted ($(e))! Skipping this file..."
            continue
        end
        ts_class = "--"

        curr_trigg_pos = trigger_pos(@view ts_matrix[:,1])
        curr_Ts = round(refresh_estimate(@view ts_matrix[:,1]), sigdigits=2)
        curr_LSB_est = round(lsb_estimate(@view ts_matrix[:,2]), sigdigits=2)
        if curr_LSB_est == Inf
            @warn "Problematic $(file). Could not compute LSB, but it will be parsed!"
        end

        unique_Ts = unique(append!(unique_Ts, curr_Ts))
        unique_LSB = unique(append!(unique_LSB, curr_LSB_est))
        unique_trigg_pos = unique(append!(unique_trigg_pos, curr_trigg_pos))

        ampl_pp = get_amplitude_pp(@view ts_matrix[:,2])
        
        if !isinf(curr_LSB_est) && curr_LSB_est > ampl_pp/LSB_MIN_DYNAMIC
            less_than_n_lsb_num+=1
            @debug "Pulse $(file) has smaller p-p amplitude ($(ampl_pp)) than $(LSB_MIN_DYNAMIC)x LSB ($(LSB_MIN_DYNAMIC*curr_LSB_est))!"
            ts_class = CLASS_DEF[1]
        end

        reg_num+=1
        
        name = splitext(file)[1]
        channel_file_group[name] = @view ts_matrix[:,2]
        HDF5.attributes(channel_file_group[name])["LSB"] = curr_LSB_est
        HDF5.attributes(channel_file_group[name])["Ts"] = curr_Ts
        HDF5.attributes(channel_file_group[name])["Trig_id"] = curr_trigg_pos

        update_pulse_metadata(name, ts_matrix, pulse_metadata, curr_Ts, meas_type, ts_class)
        
        i % 100 == 0 && @info "Converted $(i) pulses"
    end
    
    @info "Overall statistics: "
    @info "Registration number: $(reg_num)"
    @info "Pulse number with amplitude smaller than $(LSB_MIN_DYNAMIC) LSB: $(less_than_n_lsb_num)"
    @info "Sampling rate in dataset: $(unique_Ts)"
    @info "LSB in dataset: $(unique_LSB)"

    df_to_h5!(f5d, pulse_metadata, "", "pulse_metadata")

    parse_channel_metadata(f5d, pulse_metadata, reg_num, less_than_n_lsb_num, unique_Ts, unique_LSB, unique_trigg_pos, meas_type)
    
    # work out additional parameters -> possible second pass 
    parse_class_metadata(f5d, pulse_metadata, meas_type) 

end

"""
    function convert_eemp_data!(ds_csv::DatasetSettings, ds_hdf::DatasetSettings; channels::Vector{String} = [])
Converts the CSV dataset described by `ds_csv` into the HDF5 dataset file
`get_dataset_path_hdf(ds_hdf)` (one file per channel: `ds_hdf.anal` is set to
`<analyz>_<channel>`).
"""
function convert_eemp_data!(ds_csv::DatasetSettings, ds_hdf::DatasetSettings; channels::Vector{String} = String[]) 
    
    path_to_csv = get_dataset_path_csv(ds_csv)

    @debug "Parsing CSV to HDF from $(path_to_csv)"

    if ds_csv.data_type != ds_hdf.data_type
        throw(ArgumentError("Could not convert! Measurement types do not match!"))
    end 
    
    # SAVE SINGLE HDF FOR GIVEN CHANNELS
    
    files = readdir(path_to_csv)
    
    files_per_channel, analyz, channels = filter_csv_files(files, channels)

    for (j,fileset) in enumerate(files_per_channel)
        
        if isnothing(fileset) || length(fileset) == 0
        @warn "For $(channels[j]) no files were found!"    
            continue
        end

        ds_hdf.anal = analyz*"_"*channels[j]
        path_to_hdf = get_dataset_path_hdf(ds_hdf)

        mkpath(dirname(path_to_hdf))

        if isfile(path_to_hdf)
            @info "File $(path_to_hdf) will be rewritten!"
        else 
            @info "File $(path_to_hdf) will be generated!"
        end

        h5open(path_to_hdf, "w") do h5d
            convert_eemp_data!(h5d, fileset, path_to_csv, ds_csv.data_type)
            attrs(h5d["data"])["classifier"] = string(nameof(NaNClassifier))
        end 
    end 
end

