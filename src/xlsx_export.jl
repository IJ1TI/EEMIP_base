export export_to_xlsx

# -- UTILS

"""
    select_add(df, pairs)
Selects with addition of `""` for keys that do not exist in original dataframe! 
"""
select_add(df::DataFrame, pairs::Vector{Pair{Symbol,String}}) = 
    DataFrame([Pair(v, hasproperty(df, k) ? df[1, k] : "") for (k, v) in pairs])


# -- EXPORT FILE METASHEETS

"""
    export_to_xlsx(ds::DatasetSettings, xf_path::String; clf = nothing)

Exports an XLSX report for the dataset described by `ds` into `xf_path`
(created if it does not exist): a `metadata_<type>` sheet with channel-level
metadata, a `<idr>_per_ts...` sheet with per-pulse metadata, and a
`<idr>_class_sum` sheet with the classification summary from
[`class_generate_summary`](@ref). Sheet names are based on `get_idr(ds; use_data_type = false)`,
so channels exported into the same file do not collide.

The class-results and per-pulse sheets are parametrized by the classification
type. The classifier is resolved as: explicit `clf` keyword, else the
`classifier` attribute stored in the HDF5 file by [`classify`](@ref), else
[`NaNClassifier`](@ref) (generic layout).

A classifier customizes its export via [`class_columns`](@ref), [`export_pairs`](@ref).
"""
function export_to_xlsx(ds::DatasetSettings, xf_path::String; clf::Union{Classifier, Nothing} = nothing)

    metadata_sheet = "metadata_"*string(ds.data_type)
    sheetname = ds.mp_idr[1:min(21, length(ds.mp_idr))]

    # make sure path exist! 
    mkpath(dirname(xf_path))

    # if file does not exist, create! 
    if !isfile(xf_path)
        XLSX.openxlsx(xf_path, mode="w") do xf
        end 
    end 

    XLSX.openxlsx(xf_path, mode="rw") do xf
        
        h5open(get_dataset_path_hdf(ds), "r") do h5d
            
            pulse_metadata = h5_to_df(h5d, "", "pulse_metadata")
            clf = resolve_classifier(h5d)

            # make entry in metadata sheet
            export_channel_metadata!(ds, xf, h5d, clf, metadata_sheet, ds.data_type)

            # write per file metadata
            export_per_file_metadata!(ds, xf, h5d, clf, sheetname*"_per_ts", pulse_metadata, ds.data_type)

            # write classification results, etc...
            export_class_results(xf, clf, sheetname*"_class_sum", pulse_metadata, ds.data_type)

        end
    end
end

# Classifier resolution order: explicit argument > `classifier` attribute in
# the HDF5 file > NaNClassifier (generic layout).
function resolve_classifier(h5d::HDF5.File)
    a = attrs(h5d["data"])
    haskey(a, "classifier") && return classifier(String(read_attribute(h5d["data"], "classifier")))
    return NaNClassifier()
end

# -- CHANNEL METADATA EXPORT

"""
    export_channel_metadata!(ds::DatasetSettings, xf::XLSXFile, h5d::HDF5.File, clf::Classifier, sheetname::AbstractString, ::MeasType)

Writes (or appends to) the channel-level metadata sheet in the XLSX file.
"""
function export_channel_metadata!(ds::DatasetSettings, xf::XLSXFile, h5d::HDF5.File, clf::Classifier, sheetname::AbstractString, ::MeasType)
    
    metadata = h5_to_df(h5d, get_hdf_path(ds), "metadata")
    df_to_write = select_add(metadata, XLSX_META_SHEET_PAIRS)
    df_to_write[1, "IDR"] = get_idr(ds; use_data_type = false)
    df_to_write[1, "Měř. bod"] = ds.mp_idr
    df_to_write[1, "Klasifikátor"] = string(clf)

    # check existance of metadata_sheet
    if !(hassheet(xf, sheetname))
        sheet = addsheet!(xf, sheetname)
        XLSX.writetable!(sheet, df_to_write; as_table=true, table_style="TableStyleMedium1", table_name = "metadata")
        if hassheet(xf, "Sheet1")
            deletesheet!(xf, "Sheet1")
        end
        
        # style header 
        XLSX.setAlignment(sheet, 1, :; wrapText=true) 
        # XLSX.setRowHeight(sheet, 1; height=450)
        XLSX.setColumnWidth(sheet, "E"; width=14.5)
    else
        sheet = xf[sheetname]
        XLSX.appendtable!(sheet, "metadata", df_to_write) 
    end 
end 

#  -- EXPORT PER FILE METADATA 
"""
    export_per_file_metadata!(ds::DatasetSettings, xf::XLSXFile, h5d::HDF5.File, clf::Classifier, sheetname::String, pulse_metadata::DataFrame, type::Calibration)
Exports `Calibration` metadata to XLSX file. 
* exports one sheet: `per file` -> `get_idr(ds)` sheet gets created or replaced
* it is expected that `vct` Voltage Class Table is always present! 
* columns are given by `export_pairs(clf, type)`
"""
function export_per_file_metadata!(ds::DatasetSettings, xf::XLSXFile, h5d::HDF5.File, clf::Classifier, sheetname::String, pulse_metadata::DataFrame, type::Calibration)

    vct = h5_to_df(h5d, "class_metadata", "vct")

    # - prepare sheet 
    if hassheet(xf, sheetname)
        @warn("Rewriting existing sheet $(sheetname)")
        deletesheet!(xf, sheetname)
    end 

    sheet = addsheet!(xf, sheetname)

    XLSX.writetable!(sheet, select(pulse_metadata, XLSX_CALB_PER_PULSE_FREQINT);
           as_table=true, table_style="TableStyleMedium1") 
    XLSX.writetable!(sheet, insertcols(vct, 1, "Nap. Třída\\Dynamika"=>["01", "02", "03", "04"];
               copycols=false);
           as_table=true, table_style="TableStyleMedium1", anchor_cell = CellRef("F1")) 

    # - format 
    XLSX.setAlignment(sheet, 1, 1:12; wrapText=true) 
    # XLSX.setRowHeight(sheet, 1; height=450)
    XLSX.setColumnWidth(sheet, "A"; width=11.0)
    XLSX.setColumnWidth(sheet, "B"; width=11.0)
    XLSX.setColumnWidth(sheet, "C"; width=9.5)
    XLSX.setColumnWidth(sheet, "D"; width=15.0)
    XLSX.setColumnWidth(sheet, "E"; width=13.5)
    XLSX.setColumnWidth(sheet, "F"; width=16.5)
    XLSX.setColumnWidth(sheet, "G:L"; width=7.0)
           
end 

"""
    function export_per_file_metadata!(ds::DatasetSettings, xf::XLSXFile, h5d::HDF5.File, sheetname::String, pulse_metadata::DataFrame, clf, type::Registration)
Exports `Registration` metadata to XLSX file. 
* exports two sheets: `per file` and `summary`
"""
function export_per_file_metadata!(ds::DatasetSettings, xf::XLSXFile, h5d::HDF5.File, clf::Classifier,  sheetname::String, pulse_metadata::DataFrame, type::Registration)

    export_params = if haskey(h5d, "class_metadata")
        h5_to_df(h5d, "", "class_metadata")
    else
        DataFrame(:export_params => fill("", nrow(pulse_metadata)))
    end

    # - prepare sheet 
    if hassheet(xf, sheetname)
        @warn("Rewriting existing sheet $(sheetname)")
        deletesheet!(xf, sheetname)
    end 

    sheet = addsheet!(xf, sheetname)

    # - save data 

    res = hcat(pulse_metadata, export_params, makeunique=false)
    sort!(res, :max_volt; rev = true)
    group = groupby(res, :class_ts)
    
    num_cols_per_key = num_export_pairs(clf)
    for (i,key) in enumerate(class_columns(clf))
                
        if (key,) in keys(group.keymap)

            head_map = export_pairs(clf, key)

            XLSX.writetable!(sheet, select(group[group.keymap[(key,)]], head_map);
            as_table=true, table_style="TableStyleMedium1", anchor_cell = CellRef(2, (i-1)*num_cols_per_key+1))
            
            # STYLE 
            XLSX.setAlignment(sheet, 2, (i-1)*num_cols_per_key+1; wrapText=true, vertical = "center", horizontal = "center")
            XLSX.setColumnWidth(sheet, (i-1)*num_cols_per_key+1; width=10.0)
            XLSX.setColumnWidth(sheet, (i-1)*num_cols_per_key+2; width=11.5)
            XLSX.setColumnWidth(sheet, (i-1)*num_cols_per_key+3; width=6.5)
            XLSX.setColumnWidth(sheet, (i-1)*num_cols_per_key+4; width=11.5)
            XLSX.setColumnWidth(sheet, (i-1)*num_cols_per_key+5; width=15.5)
            XLSX.setAlignment(sheet, :, (i-1)*num_cols_per_key+1; wrapText=true)
            XLSX.setAlignment(sheet, :, (i-1)*num_cols_per_key+5; wrapText=true)
            setBorder(sheet, :,(i-1)*num_cols_per_key+5 ; right = ["style" => "thick"], 
                                top      = ["style" => "thin"],
                                bottom   = ["style" => "thin"],)
        end 

        sheet[1,(i-1)*num_cols_per_key+1:i*num_cols_per_key] = ""
        XLSX.mergeCells(sheet, 1:1, ((i-1)*num_cols_per_key+1):i*num_cols_per_key)
        sheet[1, (i-1)*num_cols_per_key+1] = key
        XLSX.setFont(sheet, 1, (i-1)*num_cols_per_key+1; name="Lato Black", size=22, bold=true)
        XLSX.setAlignment(sheet, 1, (i-1)*num_cols_per_key+1; wrapText=true, vertical = "center", horizontal = "center") 
    end 

    XLSX.setAlignment(sheet, 2, :; wrapText=true, vertical = "top") 
           
end 

# -- EXPORT CLASS RESULTS

"""
    export_class_results(xf::XLSXFile, clf::Classifier, sheetname::String, pulse_metadata::DataFrame, type::Calibration)

No-op for calibration data (no classification summary is exported).
"""
function export_class_results(xf::XLSXFile, clf::Classifier, sheetname::String, pulse_metadata::DataFrame, type::Calibration)
    return nothing
end

"""
    export_class_results(xf::XLSXFile, clf::Classifier,  sheetname::String, pulse_metadata::DataFrame, type::Registration)

Creates the classification summary sheet (from [`class_generate_summary`](@ref))
in the XLSX file, with borders and totals. The summary columns come from
`class_columns(clf)`.
"""
function export_class_results(xf::XLSXFile, clf::Classifier,  sheetname::String, pulse_metadata::DataFrame, type::Registration)
    
    if hassheet(xf, sheetname)
        @warn("Rewriting existing sheet $(sheetname)")
        deletesheet!(xf, sheetname)
    end 

    sheet = addsheet!(xf, sheetname)

    summary_df, above_first_class, overall_num = class_generate_summary(pulse_metadata; columns = class_columns(clf))

    # header
    sheet["A1"] = "Úroveň"
    sheet["B1"] = "Kmitočtový rozsah"
    sheet["F1"] = "Ostatní"
    sheet["B2"] = names(summary_df)[2:end]

    XLSX.writetable!(sheet, summary_df; anchor_cell = CellRef("A3"), write_columnnames = false)
    
    sheet["A9"] = "Celkem impulsů nad 1. úrovní:";         sheet["D9"] = above_first_class
    sheet["A10"] = "Celkem všech detekovaných impulsů:";    sheet["D10"] = overall_num
    sheet["A11"] = "Poznámka:"; sheet["B11"] = sheetname

    # merge "Kmitočtový rozsah" across B1:E1
    XLSX.mergeCells(sheet, "B1:E1")

    # waking up cells for formatting! 
    sheet["E9"] = ""
    sheet["E10"] = ""
    sheet["E11"] = ""
    sheet["C11"] = ""
    sheet["D11"] = ""
    sheet["B10"] = ""
    sheet["C10"] = ""

    # formatting
    XLSX.setBorder(sheet, "B1:E8",   allsides =  ["style" => "thin"])   
    XLSX.setBorder(sheet, "A3:A8",   allsides =  ["style" => "thin"]) 
    XLSX.setBorder(sheet, "A9:E9";   outside = ["style" => "thin"])
    XLSX.setBorder(sheet, "A10:E10"; outside = ["style" => "thin"])
    XLSX.setBorder(sheet, "A11:E11"; outside = ["style" => "thin"])
end 

