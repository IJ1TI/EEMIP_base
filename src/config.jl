export UNKNOWN_CLASS

# ---- FOLDER AND IO PROPERTIES 

const CHANNELS = ["CH1", "CH2"]
 
# ---- DATA PROPERTIES 
const Ts_base = 2 

# -- Unit Multipliers 
const ts_multiplier = 1e9
const freq_multiplier = 1000
const energy_dens_multiplier = 1/1000000

# 
# Classifications 

# LSB cover 
const LSB_MIN_DYNAMIC = 6 

"""
    UNKNOWN_CLASS

Class label (`"--"`) assigned to pulses whose class could not be determined.
"""
const UNKNOWN_CLASS = "--"
const CLASS_DEF = ["<$(LSB_MIN_DYNAMIC)LSB", "--"]

const CLASS_RESID_UNKW_THRS = 0.05
const CLASS_LF_FREQPEAK_THRS = 0.005 # if peak in freq. domain lower than 5 kHz -> LF probably! ()

# VOLTAGE CLASSES DEFAULTS 
const CLASS_VOLTAGE = ["1", "2", "3", "4", "5"]
const XLSX_CLASS_VOLTAGE = ["0-1", "1-2", "2-3", "3-4", ">4", "Celkem"]


# Types 

const MEAS_TYPE = Dict{String, String}("0101"=>"Pozadí", "0201"=>"+,100kHz", "0202"=>"-,100kHz", "0301"=>"+,1MHz", "0302"=>"-,1MHz",
"0402"=>"-,Burst", "0401"=>"+,Burst", "0501"=>"+,3MHz", "0502"=>"-,3MHz", "0601"=>"+,10MHz", "0602"=>"-,10MHz", "0701"=>"+,30MHz", "0702"=>"-,30MHz")

const MEAS_TYPE_ABSOLUTE = Dict{String, Int}("0101"=>0, "0201"=>100000, "0202"=>100000, "0301"=>1000000, "0302"=>1000000,
"0402"=>-1, "0401"=>-1, "0501"=>3000000, "0502"=>3000000, "0601"=>10000000, "0602"=>10000000, "0701"=>30000000, "0702"=>30000000)

const INPUT_VOLT = Dict{String, String}("00"=>"0 V", "01"=>"I. Třída", "02"=>"II. Třída", "03"=>"III. Třída", "04"=>"IV. Třída")

# Feature Thresholds!

const THR_ZERO_CROSS = 3 

# maximal number of frequency peaks to be exported 
const MAX_FREQ_LIST_NUM = 5

# -- EXCEL EXPORT DEFAULTS 
# NOTE: In /data_parsing.jl, keys for exporting metaparameters are fixed! 
const XLSX_META_SHEET_PAIRS = [:meas_point => "Měř. bod", :idr => "IDR", :class_name => "Klasifikátor", :num_pulses => "Celkem pulsů", :less_than_n_lsb_num=>"Počet neklas. pulsů", :Ts_list=>"Ts list", :LSB_list=>"LSB list", :trigg_pose =>"Trigger id", :timespan=>"Datum, rozsah"]
