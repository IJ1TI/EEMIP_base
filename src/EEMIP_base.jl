module EEMIP_base

# -- dependencies
using TimeseriesBase, HDF5, Makie, FFTW, Wavelets, DelimitedFiles, Dates, DataFrames, Peaks, Statistics, XLSX, LsqFit

# -- re-export part 
import TimeseriesBase: lookup, UnivariateTimeseries, ToolsArray
import DSP: hilbert, filtfilt, Butterworth, Lowpass, digitalfilter
import HDF5: AttributeDict
export lookup, UnivariateTimeseries, ToolsArray, UnivariateSpectrum


# source
include("config.jl")
include("types.jl")
include("DatasetSettings.jl")
include("classification/classification.jl")
include("folder_io/folder_parsing_io.jl")
include("features.jl")
include("transforms.jl")
include("recipes.jl")
include("xlsx_export.jl")
include("voltage_class_extraction.jl")

end
