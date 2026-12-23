## -- Data from name of the timeseries extraction

export filter_csv_files

# -- CSV 
"""
    filter_csv_files(files::Vector{<:AbstractString}, channels::Vector{<:AbstractString})
Vector containing file names gets first filtered by `"csv"`. Filtered files are then splitted accordingly to `channels`. 
If `channels` are empty, they are deduced from dataset names! 

# Returns: 
* `channels::Vector{AbstractString}` same as argument `channels` or populated if arg. was empty! 
* `analyz::AbstractString` Analyzator, which was used to get the data!  
* `vec::Vector{Vector{AbstractString}}` with same number of subvectors as `length(channels)`

"""
function filter_csv_files(files::Vector{<:AbstractString}, channels::Vector{<:AbstractString})
    
    files = filter(f -> occursin("csv", f), files)
    
    if length(channels) == 0
        channels = unique(parse_channel_from_filename.(files))
    end

    analyz = unique(parse_analyz_from_filename.(files))

    if length(analyz) != 1
        error("Too many analyzers in CSV folder! There should be ONLY ONE!")
    end 
    
    vect = Vector{Vector{AbstractString}}()
    
    for catg in channels
        push!(vect, filter(f -> occursin(catg, f), files))
    end

    return vect, analyz[1], channels
end

function parse_channel_from_filename(filename::AbstractString)
    m = match(r"[^A-Za-z](CH\d+)[^A-Za-z]", filename)
    m === nothing && error("no channel token found in \"$filename\"")
    return m.captures[1]
end

function parse_analyz_from_filename(filename::AbstractString)
    return filename[1:3]
end

"""
    parse_metadata_from_filename(filename::AbstractString, ::Calibration)

Returns metadata from name of timeseries

# Returns
* `input_type`, `eq_type`, `cable_type`
"""
function parse_metadata_from_filename(filename::AbstractString, ::Calibration)
    keys = split(filename, "_")
    keylen = length(keys)
    
    if keylen == 10
        if keys[2] == "CH1"
            return keys[3], keys[4], ""
        elseif keys[2] == "CH2"
            return keys[3], keys[7], ""
        else 
            @warn "Neznámá pozice 2 v názvu: $(keys[2])! Podporováno je pouze `CH1` nebo `CH2`"
        end
    elseif keylen == 12
        if keys[2] == "CH1"
            return keys[3], keys[4], keys[5]
        elseif keys[2] == "CH2"
            return keys[3], keys[8], keys[9]
        else
            @warn "Neznámá pozice 2 v názvu: $(keys[2]) Podporováno je pouze `CH1` nebo `CH2`"
        end
    elseif keylen < 10 && keylen >= 5
        if keys[2] == "CH1" || keys[2] == "CH2"
            return keys[3], keys[4], keys[5]
        else
            @warn "Neznámá pozice 2 v názvu: $(keys[2]) Podporováno je pouze `CH1` a `CH2`"
        end
    else
        @warn "Nepodporovaný formát názvu! Problém v názvu $(filename)"
    end

    return "", "", ""
end

"""

# Returns
* `yyyy/mm/dd hh:mm:ss id`

"""
function parse_metadata_from_filename(filename::AbstractString, ::Registration)
    splitted = split(filename, "_")
    if length(splitted) == 3
        date_str = split(splitted[1], "-")[2]
        time_str = splitted[2]
        id_num = split(time_str, '-')[end]
    elseif length(splitted) == 6 || length(splitted) == 7
        date_str = splitted[2]
        time_str = splitted[3]
        id_num = splitted[5]
    else 
        throw("ERROR: Bad format of file name!")
    end

    date = Date(date_str, dateformat"yyyymmdd")
    formatted_date = Dates.format(date, "yyyy/mm/dd")

    parts = split(time_str, '-')
    hh, mm, ss = parts[1:3]
    return "$(formatted_date) $hh:$mm:$ss $id_num"
end

"""
    function parse_input_type(input_type)
Returns: `input_dynamics`, `polarity`, `voltage level type`
"""
function parse_input_type(input_type)
    parts = split(input_type, "-")
    length(parts) >= 2 || throw(ArgumentError("Bad input type token \"$input_type\" (expected \"<dynamics><polarity>-<voltage class>\")"))
    input_dynamics_polarity, voltage_level = parts[1], parts[2]
    length(input_dynamics_polarity) >= 4 || throw(ArgumentError("Bad input type token \"$input_type\""))

    input_dynamics = input_dynamics_polarity[1:2]
    polarity = input_dynamics_polarity[3:4]

    return input_dynamics, polarity, voltage_level
end

# -- HDF 

function parse_hdf_name(hdf_filename::AbstractString)
    anal, mp_idr = split(splitext(hdf_filename)[1], "__")
    
    return anal, mp_idr
end 