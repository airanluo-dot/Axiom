#include "AxiomNormal.h"
#include <mpfr.h>
#include <flint/arb.h>
#include <flint/arb_hypgeom.h>
#include <flint/flint.h>
#include <cmath>
#include <new>

namespace {
struct Real {
    mpfr_t value;
    explicit Real(mpfr_prec_t precision) { mpfr_init2(value, precision); }
    ~Real() { mpfr_clear(value); }
};
struct Ball {
    arb_t value;
    Ball() { arb_init(value); }
    ~Ball() { arb_clear(value); }
};
struct SavedFlags {
    mpfr_flags_t value = mpfr_flags_save();
    ~SavedFlags() { mpfr_flags_restore(value, MPFR_FLAGS_ALL); }
};

bool same_projection(mpfr_srcptr lower, mpfr_srcptr upper, double *output)
{
    const double a = mpfr_get_d(lower, MPFR_RNDN);
    const double b = mpfr_get_d(upper, MPFR_RNDN);
    if (a != b || (a == 0 && std::signbit(a) != std::signbit(b))) return false;
    *output = a;
    return true;
}

void probability_bounds(mpfr_ptr lower, mpfr_ptr upper, double x, double mean,
                        double deviation, bool upper_tail, uint32_t multiplier,
                        mpfr_prec_t precision)
{
    Real coordinate(precision), location(precision), scale(precision);
    Real argument_lower(precision), argument_upper(precision);
    Real root_lower(precision), root_upper(precision);
    // All binary64 inputs are exact at these per-call precisions. Subtraction
    // and scaling remain outward even when their double intermediates would
    // overflow, underflow, or lose a small difference.
    mpfr_set_d(coordinate.value, x, MPFR_RNDN);
    mpfr_set_d(location.value, mean, MPFR_RNDN);
    mpfr_set_d(scale.value, deviation, MPFR_RNDN);
    mpfr_sub(argument_lower.value, upper_tail ? coordinate.value : location.value,
             upper_tail ? location.value : coordinate.value, MPFR_RNDD);
    mpfr_sub(argument_upper.value, upper_tail ? coordinate.value : location.value,
             upper_tail ? location.value : coordinate.value, MPFR_RNDU);
    mpfr_div(argument_lower.value, argument_lower.value, scale.value, MPFR_RNDD);
    mpfr_div(argument_upper.value, argument_upper.value, scale.value, MPFR_RNDU);
    mpfr_sqrt_ui(root_lower.value, 2, MPFR_RNDD);
    mpfr_sqrt_ui(root_upper.value, 2, MPFR_RNDU);
    // Division by a positive interval reverses the denominator choice for a
    // negative numerator. erfc is decreasing, so its endpoint order reverses.
    mpfr_div(argument_lower.value, argument_lower.value,
             mpfr_sgn(argument_lower.value) < 0 ? root_lower.value : root_upper.value, MPFR_RNDD);
    mpfr_div(argument_upper.value, argument_upper.value,
             mpfr_sgn(argument_upper.value) < 0 ? root_upper.value : root_lower.value, MPFR_RNDU);
    mpfr_erfc(lower, argument_upper.value, MPFR_RNDD);
    mpfr_erfc(upper, argument_lower.value, MPFR_RNDU);
    if (multiplier == 1) {
        mpfr_div_2ui(lower, lower, 1, MPFR_RNDD);
        mpfr_div_2ui(upper, upper, 1, MPFR_RNDU);
    }
}
}

extern "C" {
const char *axiom_normal_probability_backend_version(void) noexcept { return mpfr_get_version(); }
const char *axiom_normal_quantile_backend_version(void) noexcept { return flint_version; }

AxiomNativeStatus axiom_normal_probability_binary64(double x, double mean,
    double standard_deviation, int32_t upper_tail, uint32_t multiplier,
    double *output, uint32_t *working_precision) noexcept
{
    if (output) *output = 0;
    if (working_precision) *working_precision = 0;
    if (!output || !working_precision || !std::isfinite(x) || !std::isfinite(mean)
        || !std::isfinite(standard_deviation) || standard_deviation <= 0
        || (upper_tail != 0 && upper_tail != 1) || (multiplier != 1 && multiplier != 2))
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    try {
        SavedFlags flags;
        for (mpfr_prec_t precision = 128; precision <= 4096; precision *= 2) {
            *working_precision = static_cast<uint32_t>(precision);
            Real lower(precision), upper(precision);
            probability_bounds(lower.value, upper.value, x, mean, standard_deviation,
                               upper_tail != 0, multiplier, precision);
            if (same_projection(lower.value, upper.value, output)) return AXIOM_NATIVE_SUCCESS;
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}

AxiomNativeStatus axiom_normal_interval_binary64(double lower, double upper,
    double mean, double standard_deviation, double *output,
    uint32_t *working_precision) noexcept
{
    if (output) *output = 0;
    if (working_precision) *working_precision = 0;
    if (!output || !working_precision || !std::isfinite(lower) || !std::isfinite(upper)
        || !std::isfinite(mean) || !std::isfinite(standard_deviation) || standard_deviation <= 0)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (lower > upper) return AXIOM_NATIVE_DOMAIN;
    if (lower == upper) return AXIOM_NATIVE_SUCCESS;
    try {
        SavedFlags flags;
        // For a right-side interval use SF(lower) - SF(upper). Otherwise
        // use CDF(upper) - CDF(lower). This avoids subtracting two near-ones.
        const bool upper_tail = lower >= mean;
        const double first = upper_tail ? lower : upper;
        const double second = upper_tail ? upper : lower;
        for (mpfr_prec_t precision = 128; precision <= 4096; precision *= 2) {
            *working_precision = static_cast<uint32_t>(precision);
            Real lo(precision), hi(precision), other_lo(precision), other_hi(precision);
            probability_bounds(lo.value, hi.value, first, mean, standard_deviation,
                               upper_tail, 1, precision);
            probability_bounds(other_lo.value, other_hi.value, second, mean, standard_deviation,
                               upper_tail, 1, precision);
            // Each erfc enclosure stays at working precision through subtraction.
            // Intersect with [0,1] before rounding. The mathematical mass is
            // nonnegative even when overlapping enclosures give a negative
            // lower bound, or directed subtraction produces negative zero.
            mpfr_sub(lo.value, lo.value, other_hi.value, MPFR_RNDD);
            mpfr_sub(hi.value, hi.value, other_lo.value, MPFR_RNDU);
            if (mpfr_sgn(lo.value) <= 0) mpfr_set_zero(lo.value, 1);
            if (mpfr_cmp_ui(hi.value, 1) > 0) mpfr_set_ui(hi.value, 1, MPFR_RNDU);
            if (same_projection(lo.value, hi.value, output)) return AXIOM_NATIVE_SUCCESS;
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}

AxiomNativeStatus axiom_normal_quantile_binary64(double probability, double mean,
    double standard_deviation, double *output, uint32_t *working_precision) noexcept
{
    if (output) *output = 0;
    if (working_precision) *working_precision = 0;
    if (!output || !working_precision || !std::isfinite(probability) || !std::isfinite(mean)
        || !std::isfinite(standard_deviation) || standard_deviation <= 0)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (probability <= 0 || probability >= 1) return AXIOM_NATIVE_DOMAIN;
    if (probability == 0.5) { *output = mean; return AXIOM_NATIVE_SUCCESS; }
    try {
        SavedFlags flags;
        for (mpfr_prec_t precision = 128; precision <= 4096; precision *= 2) {
            *working_precision = static_cast<uint32_t>(precision);
            Ball argument, inverse, root_two, scale, location, result;
            arb_set_d(argument.value, probability);
            // For p > 1/2, 1-p is exact at these precisions. For a tiny p use
            // p itself: forming 1-2*p would lose the inverse's defining tail.
            if (probability > 0.5) {
                arb_sub_ui(argument.value, argument.value, 1, precision);
                arb_neg(argument.value, argument.value);
            }
            arb_mul_2exp_si(argument.value, argument.value, 1);
            arb_hypgeom_erfcinv(inverse.value, argument.value, precision);
            arb_sqrt_ui(root_two.value, 2, precision);
            arb_mul(result.value, inverse.value, root_two.value, precision);
            if (probability < 0.5) arb_neg(result.value, result.value);
            arb_set_d(scale.value, standard_deviation);
            arb_set_d(location.value, mean);
            arb_mul(result.value, result.value, scale.value, precision);
            arb_add(result.value, result.value, location.value, precision);
            if (!arb_is_finite(result.value)) continue;
            Real lower(precision), upper(precision);
            arb_get_interval_mpfr(lower.value, upper.value, result.value);
            if (same_projection(lower.value, upper.value, output)) return AXIOM_NATIVE_SUCCESS;
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}
}
