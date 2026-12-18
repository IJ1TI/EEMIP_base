#=
-- Shared helpers for low-frequency (LF) classification 

Step/sigmoid models with precomputed Jacobians (LsqFit) and `classify_lf`,
used by classifiers that branch into the LF regime (e.g. FreqInterval). 
 =#

# ---- COMMON LF CLASSIFIER 

"""
    lf_aware(clf::Classifier) -> Bool

Whether the classifier uses the shared LF branch ([`classify_lf`](@ref))
(default: `false`; `true` for [`FreqInterval`](@ref)).
"""
lf_aware(::Classifier) = false

# CLASSES ASSIGNED BY LF CLASSIFIER 
const CLASS_TS_LF = ["LF_STEP", "LF_DRIFT", "LF_IMP", "LF_UNKW"]

"""
    classify_lf(clf::FreqInterval, params, ts::UnivariateTimeseries, ctx::NamedTuple) -> ClassResult

Low-frequency branch shared by LF-aware classifiers: fits a sigmoid to the
(centered, scaled) pulse and separates LF_STEP / LF_DRIFT / LF_UNKW. The
estimated rise time is stored in `export_params`. A failed fit yields LF_UNKW
instead of aborting the whole run.
"""
function classify_lf(clf::Classifier, params, ts::UnivariateTimeseries, ctx::NamedTuple)

    lf_aware(clf) ||
        throw(ArgumentError("Classifier $(typeof(clf)) is not LF-aware (lf_aware) and cannot use classify_lf!"))


    voltage_class = classify_by_vct(ctx.max_volt, 3, params.vct)

    ts_std = moving_std(ts, clf.lf_std_window)

    center!(ts)
    scale!(ts)

    res = try
        fit_first_sigm(ts, [ts.data[1], ts.data[end], ts.dims[1][argmax(ts_std)], 0.01]; jacobi=generate_sigm_jacobi(length(ts.data)))
    catch e
        @warn "Sigmoid fit failed, classifying as $(CLASS_TS_LF[4])! ($e)"
        return ClassResult(CLASS_TS_LF[4], voltage_class, "")
    end

    if maximum(ts_std) < clf.lf_std_ratio*mean(ts_std)
        return ClassResult(CLASS_TS_LF[2], voltage_class, "")
    end

    if mean(res.resid.^2) > clf.resid_thr
        return ClassResult(CLASS_TS_LF[4], voltage_class, "")
    end

    # export rising edge when meaningful
    t_rise_est = 4.394/res.param[4]
    export_str = string(round(t_rise_est; sigdigits = 3))

    if !isfinite(t_rise_est) || t_rise_est > clf.rise_time_drift_ns
        return ClassResult(CLASS_TS_LF[2], voltage_class, export_str)
    end

    return ClassResult(CLASS_TS_LF[1], voltage_class, export_str)
end

# ---- LF models 
# -- Switched zero order step model 

"""
    function m_first_order_step(t, p)
Implements a first order step response model
It is convenient for distinguishing between slow drifts and fast steps, as a fit will have different damping constants!
    * It can model both step and drift 
    * p = [c, A, t_0, τ]
        * c ... offset 
        * A ... Amplitude of exponenital growth
        * t_0 ... time of switch 
        * τ ... damping ratio
"""

function m_first_order_step(t, p)
    c, A, t0, τ = p
    [tᵢ ≥ t0 ? c + A * (1 - exp(-(tᵢ - t0) / τ)) : c for tᵢ in t]
end

"""
    function generate_step_jacobi(size_t)

Generates a jacobi function for first order step `j_first_order_step()` so there is no need to regenerate it each clasification run!

"""
function generate_first_order_step_jacobi(size_t)
    J = zeros(size_t, 4)
    J[:, 1] .= 1.0 

    function j_first_order_step(t, p)
        c, A, t0, τ = p
        for (i, tk) in enumerate(t)
            if tk < t0 
                fill!(@view(J[i, 2:end]), 0)
                continue
            end
            u = tk - t0
            e = exp(-u / τ)
            J[i, 2] = 1 - e                       # ∂A
            J[i, 3] = -A * e / τ                  # ∂t0
            J[i, 4] = -A * u * e / τ^2            # ∂τ
        end
        J
    end

    return j_first_order_step
end

## -- Sigmoid model 

function m_sigm(t, p)
    c, A, t₀, τ = p
    [c + A / (1 + exp(-τ*(ti - t₀))) for ti in t]
end

function generate_sigm_jacobi(size_t)
    J = zeros(size_t, 4)
    J[:, 1] .= 1.0 

    function j_sigm(t, p)
        c, A, t0, τ = p
        @inbounds for (i, ti) in enumerate(t)
            z  = 1/(1 + exp(-τ*(ti - t0)))
            dz = z*(1 - z)                 # σ'(z)
            J[i, 1] = 1.0                  # ∂y/∂c
            J[i, 2] = z                    # ∂y/∂A
            J[i, 3] = -A * τ * dz          # ∂y/∂t₀
            J[i, 4] =  A * dz * (ti - t0)  # ∂y/∂τ
        end
        J
    end

    return j_sigm
end 


"""
    function fit_first_sigm(ts::UnivariateTimeseries; jacobi::Union{Nothing, Function} = nothing)

Returns: 
    * `results` object from `LsqFit.jl` 
        * `.param` Resulting parameters, `[c, A, t_0, τ]`
        * `.resid` Residual vector
"""
function fit_first_sigm(ts::UnivariateTimeseries, p0 = [ts.data[1], ts.data[end], ts.dims[1][Int(length(ts.dims[1])÷2)], 1000]; jacobi::Union{Nothing, Function} = nothing)

    if isnothing(jacobi)
        @debug "Jacobi not provided!"
        res = curve_fit(m_sigm, ts.dims[1].val.data, ts.data, p0)
    else 
        @debug "Using precomputated Jacobi matrix"
        res = curve_fit(m_sigm, jacobi, ts.dims[1].val.data, ts.data, p0)
    end 

    return res
end 

