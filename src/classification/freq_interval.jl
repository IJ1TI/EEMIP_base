#=
-- FREQUENCY INTERVAL

Classifier that looks at which interval sits highest frequency peak

Notes: 
* FREQUENCY: higher bound of the interval gets atteched to the interval, lower one belongs to previous! 
* VOLTAGE: if voltage of registration perfectly matches voltage of class, it gets attached to lower interval 
        * Example: class 1 ... 1.25 V , reg. ... 1.25 V implies that that reg will be counted in 0-1 Voltage Class! 
=#

export FreqInterval

# -- NECCESARY IMPLEMENTATIONS

# classes assigned by FreqInterval (default interval labels)
const CLASS_TS_FREQINTER = ["0,5 MHz <", "0,5 ÷ 2,5 MHz", "2,5 ÷ 20 MHz", "> 20 MHz"]

"""
    FreqInterval <: Classifier

Classification algorithm that assigns each pulse to the frequency interval
containing its dominant spectral peak (default intervals: `"0,5 MHz <"`,
`"0,5 ÷ 2,5 MHz"`, `"2,5 ÷ 20 MHz"`, `"> 20 MHz"`; the upper bound belongs to
the interval, the lower one to the previous). The voltage class is looked up
from the voltage class table `vct` loaded from the calibration dataset.

All thresholds are keyword-configurable fields:
`lf_freq_thr_MHz`, `zero_cross_thr`, `min_zero_crossings`, `dc_ratio`,
`max_freq_peaks`, `lf_std_window`, `lf_std_ratio`, `resid_thr`,
`rise_time_drift_ns`, and the interval table itself: `intervals` is a vector of
`(upper_bound_MHz, class_label, vct_column)` tuples, matched in order.
"""
@kwdef struct FreqInterval <: Classifier
    lf_freq_thr_MHz::Float64    = CLASS_LF_FREQPEAK_THRS # dominant peak below this (MHz) -> LF
    lf_std_window::Int            = 300                      # window for the moving std in the LF branch
    lf_std_ratio::Float64       = 1.7                    # max/mean std ratio below which -> LF_DRIFT
    zero_cross_thr::Float64     = 0.1                    # hysteresis threshold for zero crossings
    min_zero_crossings::Int       = THR_ZERO_CROSS           # fewer crossings than this -> LF
    dc_ratio::Float64           = 20.0                   # DC bin this many times stronger than peak -> LF
    max_freq_peaks::Int           = MAX_FREQ_LIST_NUM        # peaks exported to XLSX
    resid_thr::Float64          = CLASS_RESID_UNKW_THRS  # mean squared sigmoid residual above which -> LF_UNKW
    rise_time_drift_ns::Float64 = 5000.0                # rise time above which -> LF_DRIFT
    intervals::Vector{Tuple{Float64,String,Int}} = [     # (upper bound [MHz], class label, vct column)
        (0.505, CLASS_TS_FREQINTER[1], 1),
        (2.5,   CLASS_TS_FREQINTER[2], 2),
        (20.05, CLASS_TS_FREQINTER[3], 3),
        (Inf,   CLASS_TS_FREQINTER[4], 3),
    ]
end

lf_aware(::FreqInterval) = true

## -- MAIN FUNCTIONS 

# -- params: the voltage class table comes from the calibration dataset
function init_params(::FreqInterval, ds::DatasetSettings, pulse_meta::DataFrame)

    @info "Using FreqInterval classifier"
    
    etape_path = get_etape_path(ds, Calibration())
    calb_filename_list = filter(x->contains(x, ds.mp_idr),filter(x->endswith(x, ".h5d") , readdir(etape_path)))

    length(calb_filename_list) > 0 || throw(ArgumentError("Could not find calibration dataset on $(etape_path)"))

    path = joinpath(etape_path, calb_filename_list[1])

    @info "Calibration parameters loaded from $(path)!"

    h5open(path, "r") do calb_h5d
        vct = h5_to_df(calb_h5d, "class_metadata", "vct")
        return (vct = vct,)
    end
end


function classify_pulse!(clf::FreqInterval, params, ts::UnivariateTimeseries, ctx::NamedTuple)

    S = energy_spectrum(ts)
    ts_ampl = ctx.max_volt
    
    flag_DC = argmax(S) == 1
    DC_max = flag_DC ? S[1] : 0.0

    center!(ts)
    scale!(ts)

    S = energy_spectrum(ts)
    argm = argmax(S)

    if (argm == 2 && flag_DC) || S.dims[1][argm] < clf.lf_freq_thr_MHz
        return classify_lf(clf, params, ts, ctx)
    end

    if argm < 6 && (count_zero_crossings_hysteresis(ts, clf.zero_cross_thr) < clf.min_zero_crossings || DC_max > clf.dc_ratio*S[argm])
        return classify_lf(clf, params, ts, ctx)
    end 

    peaks_original = find_peaks(S).freq_peaks
    isempty(peaks_original) && return ClassResult(UNKNOWN_CLASS, UNKNOWN_CLASS, "")

    peaks_span = find_peaks(energy_spectrum(denseg_ts(ts))).freq_peaks

    freq_list = (!isempty(peaks_span) && peaks_span[1] > peaks_original[1]) ? peaks_span : peaks_original

    export_str = string(round.(freq_list[1:min(clf.max_freq_peaks, length(freq_list))]; sigdigits = 3))

    dynamics, class_volt = map_freq_to_interval(clf, freq_list[1], ts_ampl, params.vct)
    return ClassResult(dynamics, class_volt, export_str)
end 

function save_class_res!(::FreqInterval, h5f::HDF5.File, params, results::Vector{ClassResult})
    export_params = DataFrame(:export_params => [r.export_params for r in results])
    df_to_h5!(h5f, export_params, "", "class_metadata")
end

register_classifier!(FreqInterval)

# -- FUNCTIONS AND CONSTANTS FOR XLSX EXPORT 

const XLSX_CALB_PER_PULSE_FREQINT = [:class_ts => "Dynamika vstupu", :class_volt => "Nap. třída vstupu", :polarity => "Polarita", :max_volt => "Max. Amplituda [V]", :freq_peaks => "Frek. špičky [MHz]"]
const XLSX_REG_PER_PULSE_FREQINT_F = [:time => "Čas", :class_ts => "Dynamika", :class_volt => "Nap. třída", :max_volt => "Max. Amplituda [V]", :export_params => "Frek. špičky [MHz]"]
const XLSX_REG_PER_PULSE_FREQINT_LF = [:time => "Čas", :class_ts => "Dynamika", :class_volt => "Nap. třída", :max_volt => "Max. Amplituda [V]", :export_params => "Čas náběhu [nS]"]


export_pairs(::FreqInterval, key::String) =
    key in CLASS_TS_LF ? XLSX_REG_PER_PULSE_FREQINT_LF : XLSX_REG_PER_PULSE_FREQINT_F

export_pairs(::FreqInterval, ::Calibration) = XLSX_CALB_PER_PULSE_FREQINT

class_columns(clf::FreqInterval) = vcat([i[2] for i in clf.intervals], CLASS_TS_LF, CLASS_DEF)

num_export_pairs(::FreqInterval) = 5

# -- HELPERS  

"""
    map_freq_to_interval(clf::FreqInterval, freq::Float64, voltage_ampl, vct::DataFrame)

Maps the dominant peak frequency to a class label using `clf.intervals`
(`(upper_bound_MHz, label, vct_column)` tuples matched in order; the upper bound
belongs to the interval) and assigns the voltage class from column `vct_column`
of the voltage class table `vct`.
"""
function map_freq_to_interval(clf::FreqInterval, freq::Float64, voltage_ampl, vct::DataFrame)

    isnan(freq) && return UNKNOWN_CLASS, classify_by_vct(voltage_ampl, clf.intervals[end][3], vct)

    for (upper, label, vct_col) in clf.intervals
        freq <= upper && return label, classify_by_vct(voltage_ampl, vct_col, vct)
    end

    label, vct_col = clf.intervals[end][2], clf.intervals[end][3]
    return label, classify_by_vct(voltage_ampl, vct_col, vct)
end
