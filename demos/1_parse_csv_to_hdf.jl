using EEMIP_base
using Logging

## -- Toggle logging 
global_logger(Logging.ConsoleLogger(stderr, Logging.Info))

## -- Parse CSV to HDF Single | Calibration | path def 

# data_type = Registration()
data_type = Calibration()

etape = "ES_E02"

path_to_csv_folder = "/home/jt/DevOps/ABemc/data_csv"
path_to_hdf_folder = "/home/jt/DevOps/ABemc/data_hdf"

## 

ds_csv = DatasetSettings(path_to_csv_folder, data_type, etape, "", "", FreqInterval())
ds_hdf = DatasetSettings(path_to_hdf_folder, data_type, etape, "", "", FreqInterval())

contents = get_etape_content(ds_hdf)

## - Parse CSV to HDF | run 

for folder_name in get_etape_content(ds_csv)
    ds_csv.mp_idr = folder_name
    ds_hdf.mp_idr = folder_name
    ds_csv.anal = folder_name
    ds_hdf.anal = folder_name
    convert_eemp_data!(ds_csv, ds_hdf)
end 
