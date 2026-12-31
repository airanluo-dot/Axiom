#include "AxiomInferenceTails.h"
#include <mpfr.h>
#include <flint/arb.h>
#include <flint/arb_hypgeom.h>
#include <cmath>
#include <new>

namespace {
struct Ball {
    arb_t v;
    Ball() { arb_init(v); }
    ~Ball() { arb_clear(v); }
    Ball(const Ball &) = delete;
    Ball &operator=(const Ball &) = delete;
};
struct SavedFlags {
    mpfr_flags_t flags = mpfr_flags_save();
    ~SavedFlags() { mpfr_flags_restore(flags, MPFR_FLAGS_ALL); }
};

void student(arb_t result, double score, double degrees, int32_t side, slong bits) {
    // Two-sided probability I_z(nu/2,1/2), z=nu/(nu+t^2). Compute both
    // arguments independently, preserving tiny t^2 and huge t^2.
    Ball nu, a, half, square, total, z, w;
    arb_set_d(nu.v, degrees);
    arb_mul_2exp_si(a.v, nu.v, -1);
    arb_set_d(half.v, 0.5);
    arb_set_d(square.v, score);
    arb_mul(square.v, square.v, square.v, bits);
    arb_add(total.v, square.v, nu.v, bits);
    arb_div(z.v, nu.v, total.v, bits);
    arb_div(w.v, square.v, total.v, bits);
    // In the beta integral (1-u)^(-1/2) <= 1/sqrt(1-z) on [0,z]
    // and a B(a,1/2) >= 1. Proving z^a/sqrt(1-z) below the halfway
    // point avoids an expensive evaluation of a certainly invisible tail.
    Ball bound, scale;
    arb_pow(bound.v, z.v, a.v, bits);
    arb_sqrt(scale.v, w.v, bits);
    arb_div(bound.v, bound.v, scale.v, bits);
    arb_mul_2exp_si(bound.v, bound.v, 1075);
    arb_one(scale.v);
    if (arb_lt(bound.v, scale.v)) {
        arb_zero(result);
    } else if (arb_le(z.v, half.v)) {
        arb_hypgeom_beta_lower(result, a.v, half.v, z.v, 1, bits);
    } else {
        arb_hypgeom_beta_lower(result, half.v, a.v, w.v, 1, bits);
        arb_sub_ui(result, result, 1, bits);
        arb_neg(result, result);
    }
    if (side == 2) return;
    arb_mul_2exp_si(result, result, -1);
    if ((side == 0 && score > 0) || (side == 1 && score < 0)) {
        arb_sub_ui(result, result, 1, bits);
        arb_neg(result, result);
    }
}

void chi_squared(arb_t result, double score, double degrees, int32_t side, slong bits) {
    // Markov inequality with the chi-square moment generating function at
    // 1/4 bounds the survival probability by exp(-score/4) * 2^(df/2).
    if (score >= 4 * (1075 + degrees)) {
        arb_set_ui(result, side == 0 ? 1 : 0);
        return;
    }
    Ball a, argument;
    arb_set_d(a.v, degrees);
    arb_set_d(argument.v, score);
    arb_mul_2exp_si(a.v, a.v, -1);
    arb_mul_2exp_si(argument.v, argument.v, -1);
    if (side == 0 && score < degrees) {
        arb_hypgeom_gamma_lower(result, a.v, argument.v, 1, bits);
    } else {
        arb_hypgeom_gamma_upper(result, a.v, argument.v, 1, bits);
        if (side == 0) {
            arb_sub_ui(result, result, 1, bits);
            arb_neg(result, result);
        }
    }
}
}

extern "C" AxiomNativeStatus axiom_inference_probability_binary64(
    int32_t family, double statistic, double degrees, int32_t side,
    double *output, uint32_t *working_precision) noexcept
{
    if (output) *output = 0;
    if (working_precision) *working_precision = 0;
    if (!output || !working_precision || (family != 1 && family != 2) ||
        side < 0 || side > (family == 1 ? 2 : 1) ||
        !std::isfinite(statistic) || !std::isfinite(degrees)) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (degrees < 1 || (family == 2 && statistic < 0)) return AXIOM_NATIVE_DOMAIN;
    // Limit this optional gamma path to small and moderate tables. The
    // established shared distribution kernel handles larger degrees.
    if ((family == 2 && degrees > 1024) || (family == 1 && degrees > 0x1p64))
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    if (statistic == 0) {
        *output = family == 1 ? (side == 2 ? 1 : 0.5) : (side == 0 ? 0 : 1);
        return AXIOM_NATIVE_SUCCESS;
    }
    try {
        SavedFlags saved;
        for (slong bits = 128; bits <= 4096; bits *= 2) {
            *working_precision = static_cast<uint32_t>(bits);
            Ball result;
            if (family == 1) student(result.v, statistic, degrees, side, bits);
            else chi_squared(result.v, statistic, degrees, side, bits);
            if (!arb_is_finite(result.v)) continue;
            mpfr_t lo, hi;
            mpfr_init2(lo, bits);
            mpfr_init2(hi, bits);
            arb_get_interval_mpfr(lo, hi, result.v);
            const double lower = mpfr_get_d(lo, MPFR_RNDN);
            const double upper = mpfr_get_d(hi, MPFR_RNDN);
            mpfr_clear(lo);
            mpfr_clear(hi);
            if (lower == upper && lower >= 0 && upper <= 1) {
                *output = lower == 0 ? 0 : lower;
                return AXIOM_NATIVE_SUCCESS;
            }
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}
