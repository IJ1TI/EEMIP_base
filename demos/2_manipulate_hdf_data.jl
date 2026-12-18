using DataFrames
using HDF5
using EEMIP_base
using Logging

## -- Toggle logging 
global_logger(Logging.ConsoleLogger(stderr, Logging.Info))

## -- Parse CSV to HDF Single | Calibration | path def 

path = "/home/jt/DevOps/ABemc/data_hdf"
data_type = Calibration()
# data_type = Registration()

etape = "ES_E02"
# etape = "2RB_1"

mp_idr = ""
anal = ""

ds = DatasetSettings(path, data_type, etape, anal, mp_idr, FreqInterval())

etape_content = get_etape_content(ds)

i = 10
hdf_filename = etape_content[i]
update_by_hdf_filename!(ds, hdf_filename)

## EXPLORE 

h5f = h5open(get_dataset_path_hdf(ds), "r")

id = 1
name = keys(h5f["data"])[id]

ts = read_timeseries(h5f, "data"*"/"*name)
attrs = HDF5.attrs(h5f[h5_joinpath("data", name)])

h5_to_df(h5f, "", "class_metadata")

close(h5f)

## CLASSIFY 
for file in etape_content
    update_by_hdf_filename!(ds, file)   
    classify(ds, FreqInterval())
end 

## EXPORT TO XLSX 

for file in etape_content
    update_by_hdf_filename!(ds, file)
    export_to_xlsx(ds, get_xlsx_path(ds))
end 