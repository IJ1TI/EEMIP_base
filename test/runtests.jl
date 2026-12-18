using Test
using DataFrames
using HDF5
using XLSX
using Statistics
using TimeseriesBase

using EEMIP_base
using EEMIP_base: h5_to_df, df_to_h5!, get_dataset_path_hdf, get_dataset_path_csv

@testset "moving statistics edge fill" begin
    ts = Timeseries(collect(1.0:10.0), 0:1.0:9)
    mm = EEMIP_base.moving_median(ts, 3)
    @test mm.data[9] == median(ts.data[8:10]) == 9.0
    @test mm.data[10] == 9.0
    ms = EEMIP_base.moving_std(ts, 3)
    @test ms.data[9] == std(ts.data[8:10])
    @test ms.data[10] == std(ts.data[8:10])
    @test ms.data[1] == std(ts.data[1:3])
end

@testset "scale! / center!" begin
    ts = Timeseries(zeros(5), 0:1.0:4)
    EEMIP_base.scale!(ts)
    @test all(isfinite, ts.data)   # all-zero must not produce NaN
    ts2 = Timeseries([1.0, 2.0, 3.0], 0:1.0:2)
    EEMIP_base.center!(ts2)
    EEMIP_base.scale!(ts2)
    @test maximum(abs.(ts2.data)) == 1.0
end

@testset "filename parsers" begin
    @test EEMIP_base.parse_input_type("01+02-3") == ("01", "+0", "3")
    @test_throws ArgumentError EEMIP_base.parse_input_type("0102")
    @test EEMIP_base.parse_metadata_from_filename("A26_20250609_14-00-30__3566_CH1", Registration()) == "2025/06/09 14:00:30 3566"
    @test EEMIP_base.parse_hdf_name("A26_CH1__.h5d") == ("A26_CH1", "")
end

@testset "voltage class table" begin
    vct = EEMIP_base.generate_empty_vct()
    EEMIP_base.update_vct!(vct, "02", "1", 0.5)
    EEMIP_base.update_vct!(vct, "02", "1", 0.7)   # larger value does not overwrite
    @test vct[1, "02"] == 0.5
    EEMIP_base.interpolate_missing!(vct)
    @test vct[2, "02"] == 1.0 && vct[4, "02"] == 4.0
    # generic (Missing) vector
    v = Vector{Union{Missing,Float64}}([missing, 4.0, missing])
    EEMIP_base.interpolate_missing!(v)
    @test v == [2.0, 4.0, 8.0]
    # classify_by_vct
    vct2 = DataFrame(["02" => [0.5, 1.0, 2.0, 4.0], "03" => [1.0, 2.0, 4.0, 8.0], "04" => [2.0, 4.0, 8.0, 16.0],
                      "05" => [2.0, 4.0, 8.0, 16.0], "06" => [2.0, 4.0, 8.0, 16.0], "07" => [2.0, 4.0, 8.0, 16.0]])
    @test EEMIP_base.classify_by_vct(1.5, 1, vct2) == "3"
    @test EEMIP_base.classify_by_vct(100.0, 3, vct2) == "5"
end

@testset "FreqInterval mapping" begin
    clf = FreqInterval()
    vct = DataFrame(["02" => [0.5, 1.0, 2.0, 4.0], "03" => [1.0, 2.0, 4.0, 8.0], "04" => [2.0, 4.0, 8.0, 16.0],
                     "05" => [2.0, 4.0, 8.0, 16.0], "06" => [2.0, 4.0, 8.0, 16.0], "07" => [2.0, 4.0, 8.0, 16.0]])
    @test EEMIP_base.map_freq_to_interval(clf, 0.505, 1.5, vct)[1] == "0,5 MHz <"
    @test EEMIP_base.map_freq_to_interval(clf, 2.5, 1.5, vct)[1] == "0,5 ÷ 2,5 MHz"
    @test EEMIP_base.map_freq_to_interval(clf, 20.05, 1.5, vct)[1] == "2,5 ÷ 20 MHz"
    @test EEMIP_base.map_freq_to_interval(clf, 100.0, 100.0, vct) == ("> 20 MHz", "5")
    @test EEMIP_base.map_freq_to_interval(clf, NaN, 1.5, vct)[1] == UNKNOWN_CLASS
    # custom intervals are honored
    clf2 = FreqInterval(intervals = [(1.0, "low", 1), (Inf, "high", 2)])
    @test EEMIP_base.map_freq_to_interval(clf2, 0.7, 1.5, vct)[1] == "low"
    @test EEMIP_base.class_columns(clf2)[1:2] == ["low", "high"]
end
# -- end-to-end: CSV -> HDF -> classify -> XLSX ---------------------------------

function make_synth_dataset(root)
    csvdir = joinpath(root, "registrace", "ETAPE", "A11")
    mkpath(csvdir)
    N = 2000
    Ts = 2e-9
    t = (0:N-1) .* Ts
    mkcsv(name, sig) = open(joinpath(csvdir, name), "w") do io
        for i in 1:N
            println(io, t[i], ";", sig[i])
        end
    end
    mkcsv("A11_20020609_14-00-30__1_CH1.csv", 2.0 .* sin.(2π*5e6 .* t))    # 5 MHz
    mkcsv("A11_20020609_14-01-30__2_CH1.csv", 5.0 .* sin.(2π*30e6 .* t))   # 30 MHz
    mkcsv("A11_20020609_14-02-30__3_CH1.csv", 0.01 .* round.(sin.(2π*5e6 .* t), digits=0))  # < 6 LSB

    # calibration HDF with a voltage class table
    caldir = joinpath(root, "kalibrace", "ETAPE")
    mkpath(caldir)
    vct = DataFrame(["02" => [0.5, 1.0, 2.0, 4.0], "03" => [1.0, 2.0, 4.0, 8.0], "04" => [2.0, 4.0, 8.0, 16.0],
                     "05" => [2.0, 4.0, 8.0, 16.0], "06" => [2.0, 4.0, 8.0, 16.0], "07" => [2.0, 4.0, 8.0, 16.0]])
    h5open(joinpath(caldir, "A11_CH1__MP_IDR.h5d"), "w") do f
        df_to_h5!(f, vct, "class_metadata", "vct")
    end
end

@testset "CSV -> HDF -> classify -> XLSX round trip" begin
    root = mktempdir()
    make_synth_dataset(root)

    ds_csv = DatasetSettings(root, "registrace", "ETAPE", "A11", "MP_IDR", FreqInterval())
    ds_hdf = DatasetSettings(root, "registrace", "ETAPE", "A11", "MP_IDR", FreqInterval())

    # mismatched measurement types must throw
    ds_bad = DatasetSettings(root, "kalibrace", "ETAPE", "A11", "MP_IDR")
    @test_throws ArgumentError convert_eemp_data!(ds_csv, ds_bad)

    convert_eemp_data!(ds_csv, ds_hdf)
    hdf_path = joinpath(root, "registrace", "ETAPE", "A11_CH1__MP_IDR.h5d")
    @test isfile(hdf_path)

    h5open(hdf_path, "r") do f
        @test HDF5.attrs(f["data"])["classifier"] == "NaNClassifier"
        pm = h5_to_df(f, "", "pulse_metadata")
        @test nrow(pm) == 3                       # corrupted CSV was skipped
        @test "<6LSB" in pm[!, :class_ts]         # tiny pulse flagged at conversion
    end

    ds = DatasetSettings(root, "registrace", "ETAPE", "A11_CH1", "MP_IDR", FreqInterval())
    @test get_dataset_path_hdf(ds) == hdf_path

    # read_timeseries(ds, id) works
    ts = read_timeseries(ds, 1)
    @test ts isa UnivariateTimeseries && length(ts.data) == 2000

    classify(ds)
    h5open(hdf_path, "r") do f
        @test HDF5.attrs(f["data"])["classifier"] == "FreqInterval"
        pm = h5_to_df(f, "", "pulse_metadata")
        @test "2,5 ÷ 20 MHz" in pm[!, :class_ts]
        @test "> 20 MHz" in pm[!, :class_ts]
        @test "<6LSB" in pm[!, :class_ts]         # skipped by classify, label preserved
        @test all(!isempty, pm[!, :class_volt])
        @test haskey(f, "class_metadata")
    end

    # summary generation works with default and classifier columns
    h5open(hdf_path, "r") do f
        pm = h5_to_df(f, "", "pulse_metadata")
        s1, a1, o1 = EEMIP_base.class_generate_summary(pm)
        s2, a2, o2 = EEMIP_base.class_generate_summary(pm; columns = EEMIP_base.class_columns(FreqInterval()))
        @test o1 == o2 == nrow(pm)
    end

    # XLSX export (classifier resolved from the HDF attribute)
    xlsx_path = joinpath(root, "xlsx_export", "registrace_E01.xlsx")
    export_to_xlsx(ds, xlsx_path)
    XLSX.openxlsx(xlsx_path) do xf
        sheets = XLSX.sheetnames(xf)
        @test "metadata_registrace" in sheets
        @test "MP_IDR_per_ts" in sheets
        @test "MP_IDR_class_sum" in sheets
    end
end
