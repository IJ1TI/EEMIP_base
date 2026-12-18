export generate_empty_vct, update_vct!, interpolate_missing!

"""
    generate_empty_vct()
Empty voltage class table: a 4×6 `DataFrame` filled with `NaN`, with columns
`"02"` … `"07"` (the dynamics classes).
"""
function generate_empty_vct()
    return DataFrame(fill(NaN, 4, 6), ["02","03","04","05","06","07"])
end 

"""
    function update_vcv!(vec::Vector, id, value)
Updates voltage class vector \\
If `vec[id]` is `missing`, then `vec[id]` gets updated to `value`\\
If `vec[id]>value`, then `vec[id]` gets updated to `value`
"""
function update_vct!(df::DataFrame, dynamics_class, voltage_class, value)
    row_id = parse(Int, voltage_class)
    if isnan(df[row_id, dynamics_class]) || df[row_id, dynamics_class]>value
        df[row_id, dynamics_class] = value
    end
end

"""
    function interpolate_missing!(v::AbstractVector)
Interpolates missing/NaN values in an AbstractVector, assuming linear dependence with factor of two!
It is expected that there is a single slice of the vector that has values, interpolation is done from this slice to start and end

"""
function interpolate_missing!(v::AbstractVector)
    n = length(v)
    missing_val(x) = ismissing(x) || (x isa AbstractFloat && isnan(x))

    # Backward pass for leading missing values
    for i in n:-1:1
        if missing_val(v[i])
            if i < n && !missing_val(v[i+1])
                v[i] = v[i+1] / 2
            end
        end
    end

    # Forward pass for trailing missing values
    for i in 1:n
        if missing_val(v[i])
            if i > 1 && !missing_val(v[i-1])
                v[i] = v[i-1] * 2
            end
        end
    end
end

function interpolate_missing!(df::DataFrame)
    for col in eachcol(df)
        interpolate_missing!(col)
    end
end 