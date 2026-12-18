export Classifier, Calibration, Registration, MeasType

"""
    Classifier

Abstract supertype of classification algorithms. Concrete subtypes:
[`FreqInterval`](@ref).

To add a new algorithm: define `struct MyAlg <: Classifier ... end` (with `@kwdef`
for configurable fields), implement [`classify_pulse!`](@ref),
[`init_params`](@ref), [`save_class_res!`](@ref), and call `register_classifier!(MyAlg)`.
"""
abstract type Classifier end

"""
    MeasType

Abstract supertype of measurement types. Concrete subtypes: [`Calibration`](@ref)
(`"kalibrace"`) and [`Registration`](@ref) (`"registrace"`). Parse from a
string with `parse(MeasType, "registrace")`.
"""
abstract type MeasType end 

"""
    Calibration <: MeasType

Calibration measurement (`string(::Calibration) == "kalibrace"`): runs with
known input levels used to build the voltage class table.
"""
struct Calibration <: MeasType end 

"""
    Registration <: MeasType

Registration measurement (`string(::Registration) == "registrace"`): the
actual recorded pulses to be classified.
"""
struct Registration <: MeasType end 

Base.string(::Calibration) = "kalibrace"
Base.string(::Registration) = "registrace"

## -- MEASTYPE_TYPES PARSER 

const MEASTYPE_TYPES = Dict(
    "kalibrace" => Calibration(),
    "registrace" => Registration(),
)

function Base.parse(::Type{MeasType}, s::AbstractString)
    get(MEASTYPE_TYPES, s) do
        throw(ArgumentError("Unknown MeasType: \"$s\""))
    end
end