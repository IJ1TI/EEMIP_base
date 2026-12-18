export lsb_estimate, refresh_estimate, filter_csv_files

"""
    read_timeseries(csv_folder::String, id::Int64)

Reads the timeseries from the `id`-th CSV file (1-based, sorted alphabetically)
in `csv_folder`.
"""
function read_timeseries(csv_folder::String, id::Int64)
    files = sort(readdir(csv_folder))
    1 <= id <= length(files) || throw(BoundsError(files, id))
    file = joinpath(csv_folder, files[id])
    return read_timeseries(file)
end

"""
    function read_timeseries(csv_file::String; raw::Bool = true)
Reads timeseries from CSV file `csv_file`. If `raw = true`, returns `Matrix`, else returns `Timeseries`
"""
function read_timeseries(csv_file::String; raw::Bool = true)
    delim = sniffdelim(csv_file)
    @debug "CSV Reading: $(csv_file)"
    ts_matrix = readdlm(csv_file, delim, Float64, '\n';)
    if raw 
        return ts_matrix
    end

    Ts = Ts_base
    try
        Ts = round(refresh_estimate(ts_matrix[:,1]) * ts_multiplier, sigdigits = 2)
    catch
        @warn "Problem with estimating Ts from CSV. Using $(Ts_base * 1/ts_multiplier)!"
    end

    t = 0:Ts:(size(ts_matrix)[1] - 1) * Ts
    return Timeseries(ts_matrix[:,2], t)
end

# -- Utils 

"""
    sniffdelim(path; delim_cand = [';', ','])
Returns the first candidate delimiter found in the first line of the file at
`path`; throws if none is found.
"""
function sniffdelim(path; delim_cand::Vector{Char} = [';', ','])
    line = readline(path)
    for cand in delim_cand
        if cand in line 
            @debug "Found delimiter for $(path): $(cand)"
            return cand
        end 
    end 
    throw("Delimiter not found!")
end
