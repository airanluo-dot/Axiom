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

void student_two(arb_t result, const arb_t score, double degrees, slong bits) {
    if (arb_is_zero(score)) { arb_one(result); return; }
    // Two-sided probability I_z(nu/2,1/2), z=nu/(nu+t^2). Compute both
    // arguments independently, preserving tiny t^2 and huge t^2.
    Ball nu, a, half, square, total, z, w;
    arb_set_d(nu.v, degrees);
    arb_mul_2exp_si(a.v, nu.v, -1);
    arb_set_d(half.v, 0.5);
    arb_mul(square.v, score, score, bits);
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
}

void student(arb_t result, double score, double degrees, int32_t side, slong bits) {
    Ball x;
    arb_set_d(x.v, score);
    student_two(result, x.v, degrees, bits);
    if (side == 2) return;
    arb_mul_2exp_si(result, result, -1);
    if ((side == 0 && score > 0) || (side == 1 && score < 0)) {
        arb_sub_ui(result, result, 1, bits);
        arb_neg(result, result);
    }
}

void chi_squared(arb_t result, const arb_t score, double degrees, int32_t side, slong bits) {
    if (arb_is_zero(score)) { arb_set_ui(result, side == 0 ? 0 : 1); return; }
    // Markov inequality with the chi-square moment generating function at
    // 1/4 bounds the survival probability by exp(-score/4) * 2^(df/2).
    Ball cut;
    arb_set_d(cut.v, 4 * (1075 + degrees));
    if (arb_ge(score, cut.v)) {
        arb_set_ui(result, side == 0 ? 1 : 0);
        return;
    }
    Ball a, argument;
    arb_set_d(a.v, degrees);
    arb_mul_2exp_si(a.v, a.v, -1);
    arb_mul_2exp_si(argument.v, score, -1);
    // The direct lower-gamma expansion can require expensive cancellation
    // near large shape parameters. At x >= 1 use the upper function and
    // complement the ball before projection, refining precision as needed.
    arb_one(cut.v);
    if (side == 0 && arb_lt(argument.v, cut.v)) {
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
            else {
                Ball score;
                arb_set_d(score.v, statistic);
                chi_squared(result.v, score.v, degrees, side, bits);
            }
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

namespace {
AxiomNativeStatus quantile_domain(int32_t family, double p, double df, double location, double scale) {
    if ((family != 1 && family != 2) || !std::isfinite(p) || !std::isfinite(df) ||
        !std::isfinite(location) || !std::isfinite(scale) ||
        (family == 2 && (location != 0 || scale != 1))) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (p <= 0 || p >= 1 || df <= 0 || scale <= 0) return AXIOM_NATIVE_DOMAIN;
    if ((family == 1 && df > 0x1p64) || (family == 2 && df > 1024))
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    return AXIOM_NATIVE_SUCCESS;
}

void closed_quantile(arb_t out, int32_t family, double p, double df, double location, double scale, slong bits) {
    Ball argument, other, temporary;
    arb_set_d(argument.v, p);
    if (family == 1) {
        if (df == 1) {
            // Cauchy: -cot(pi p). Quarter turns are exact unit slopes;
            // retain exactness if the subsequent affine map cancels.
            if (p == 0.25 || p == 0.75) arb_set_si(out, p < 0.5 ? -1 : 1);
            else {
                arb_cot_pi(out, argument.v, bits);
                arb_neg(out, out);
            }
        } else {
            // Student t with two degrees: (2p-1)/sqrt(2p(1-p)).
            arb_mul_2exp_si(temporary.v, argument.v, 1);
            arb_sub_ui(out, temporary.v, 1, bits);
            arb_sub_ui(other.v, argument.v, 1, bits);
            arb_neg(other.v, other.v);
            arb_mul(other.v, other.v, temporary.v, bits);
            arb_sqrt(other.v, other.v, bits);
            arb_div(out, out, other.v, bits);
        }
        arb_set_d(temporary.v, scale);
        arb_mul(out, out, temporary.v, bits);
        arb_set_d(temporary.v, location);
        arb_add(out, out, temporary.v, bits);
    } else if (df == 1) {
        // A squared standard normal variable.
        arb_hypgeom_erfinv(temporary.v, argument.v, bits);
        arb_mul(out, temporary.v, temporary.v, bits);
        arb_mul_2exp_si(out, out, 1);
    } else {
        arb_neg(argument.v, argument.v);
        arb_log1p(out, argument.v, bits);
        arb_mul_2exp_si(out, out, 1);
        arb_neg(out, out);
    }
}
}

extern "C" AxiomNativeStatus axiom_inference_special_quantile(
    int32_t family, double probability, double degrees, double location, double scale,
    double *output, uint32_t *working_precision) noexcept
{
    if (output) *output = 0;
    if (working_precision) *working_precision = 0;
    if (!output || !working_precision) return AXIOM_NATIVE_INVALID_ARGUMENT;
    const auto status = quantile_domain(family, probability, degrees, location, scale);
    if (status != AXIOM_NATIVE_SUCCESS) return status;
    if (degrees != 1 && degrees != 2) return AXIOM_NATIVE_UNSUPPORTED;
    if (family == 1 && probability == 0.5) { *output = location; return AXIOM_NATIVE_SUCCESS; }
    try {
        SavedFlags saved;
        for (slong bits = 128; bits <= 4096; bits *= 2) {
            *working_precision = static_cast<uint32_t>(bits);
            Ball result;
            closed_quantile(result.v, family, probability, degrees, location, scale, bits);
            if (!arb_is_finite(result.v)) continue;
            if (arb_is_zero(result.v)) return AXIOM_NATIVE_SUCCESS;
            mpfr_t lo, hi;
            mpfr_init2(lo, bits);
            mpfr_init2(hi, bits);
            arb_get_interval_mpfr(lo, hi, result.v);
            const double a = mpfr_get_d(lo, MPFR_RNDN), b = mpfr_get_d(hi, MPFR_RNDN);
            mpfr_clear(lo);
            mpfr_clear(hi);
            if (a == b && (a != 0 || std::signbit(a) == std::signbit(b))) {
                *output = a;
                return AXIOM_NATIVE_SUCCESS;
            }
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}

extern "C" AxiomNativeStatus axiom_inference_quantile_order(
    int32_t family, double probability, double degrees, double location, double scale,
    double first, double second, int32_t *order, uint32_t *working_precision) noexcept
{
    if (order) *order = 0;
    if (working_precision) *working_precision = 0;
    if (!order || !working_precision || !std::isfinite(first) || !std::isfinite(second) || first > second)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    const auto status = quantile_domain(family, probability, degrees, location, scale);
    if (status != AXIOM_NATIVE_SUCCESS) return status;
    if (family == 2 && first < 0) return AXIOM_NATIVE_DOMAIN;
    try {
        SavedFlags saved;
        const bool right = probability > 0.5;
        Ball target, offset, stretch;
        // 1-p is exact in binary64 on the upper half.
        arb_set_d(target.v, right ? 1 - probability : probability);
        if (family == 1) arb_mul_2exp_si(target.v, target.v, 1);
        arb_set_d(offset.v, location);
        arb_set_d(stretch.v, scale);
        for (slong bits = 128; bits <= 4096; bits *= 2) {
            *working_precision = static_cast<uint32_t>(bits);
            Ball x, second_endpoint, mass;
            arb_set_d(x.v, first);
            arb_set_d(second_endpoint.v, second);
            arb_add(x.v, x.v, second_endpoint.v, bits);
            arb_mul_2exp_si(x.v, x.v, -1);
            if (family == 1) {
                arb_sub(x.v, x.v, offset.v, bits);
                if (arb_is_zero(x.v)) {
                    *order = probability == 0.5 ? 0 : right ? -1 : 1;
                    return AXIOM_NATIVE_SUCCESS;
                }
                if (arb_contains_zero(x.v)) continue;
                if (arb_is_positive(x.v) != right) {
                    *order = right ? -1 : 1;
                    return AXIOM_NATIVE_SUCCESS;
                }
                arb_div(x.v, x.v, stretch.v, bits);
                student_two(mass.v, x.v, degrees, bits);
            } else {
                chi_squared(mass.v, x.v, degrees, right ? 1 : 0, bits);
            }
            if (arb_lt(mass.v, target.v)) *order = right ? 1 : -1;
            else if (arb_gt(mass.v, target.v)) *order = right ? -1 : 1;
            else if (!arb_eq(mass.v, target.v)) continue;
            return AXIOM_NATIVE_SUCCESS;
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}

namespace {
// Unlike student_two(), this helper returns an unprojected probability ball.
// A tiny tail can affect the rounding of a difference, so it is never replaced
// by exact zero. Its beta-integral upper bound is an enclosure only.
void student_interval_half(arb_t result, const arb_t magnitude, double degrees,
                           bool central, bool allow_tiny_bound, bool &used_bound,
                           slong bits) {
    if (arb_is_zero(magnitude)) {
        if (central) arb_zero(result);
        else arb_set_d(result, 0.5);
        return;
    }
    Ball nu, a, half, square, total, z, w;
    arb_set_d(nu.v, degrees);
    arb_mul_2exp_si(a.v, nu.v, -1);
    arb_set_d(half.v, 0.5);
    arb_sqr(square.v, magnitude, bits);
    arb_add(total.v, nu.v, square.v, bits);
    arb_div(z.v, nu.v, total.v, bits);
    arb_div(w.v, square.v, total.v, bits);

    if (allow_tiny_bound) {
        // I_z(a,1/2) <= z^a / sqrt(1-z), since a B(a,1/2) >= 1.
        // This bound applies to the complete two-sided tail, not to the
        // requested interval. Preserve its radius until final projection.
        Ball bound, scaled, root;
        arb_pow(bound.v, z.v, a.v, bits);
        arb_sqrt(root.v, w.v, bits);
        arb_div(bound.v, bound.v, root.v, bits);
        arb_mul_2exp_si(scaled.v, bound.v, 1075);
        arb_one(root.v);
        if (arb_lt(scaled.v, root.v)) {
            arb_zero(result);
            arb_add_error(result, bound.v);
            if (central) {
                arb_sub_ui(result, result, 1, bits);
                arb_neg(result, result);
            }
            arb_mul_2exp_si(result, result, -1);
            used_bound = true;
            return;
        }
    }

    const bool direct_tail = arb_le(z.v, half.v);
    if (direct_tail)
        arb_hypgeom_beta_lower(result, a.v, half.v, z.v, 1, bits);
    else
        arb_hypgeom_beta_lower(result, half.v, a.v, w.v, 1, bits);
    if (central == direct_tail) {
        arb_sub_ui(result, result, 1, bits);
        arb_neg(result, result);
    }
    arb_mul_2exp_si(result, result, -1);
}

void student_interval(arb_t result, double lower, double upper, double degrees,
                      double location, double scale, bool allow_tiny_bound,
                      bool &used_bound, slong bits) {
    Ball a, b, offset, stretch, first, last;
    arb_set_d(a.v, lower);
    arb_set_d(b.v, upper);
    arb_set_d(offset.v, location);
    arb_set_d(stretch.v, scale);
    // Original binary64 coordinates are exact inputs. Do not round the affine
    // map or its potentially overflowing intermediate before computing mass.
    arb_sub(a.v, a.v, offset.v, bits);
    arb_sub(b.v, b.v, offset.v, bits);
    arb_div(a.v, a.v, stretch.v, bits);
    arb_div(b.v, b.v, stretch.v, bits);
    if (lower < location && upper > location) {
        arb_neg(a.v, a.v);
        student_interval_half(first.v, a.v, degrees, true, allow_tiny_bound, used_bound, bits);
        student_interval_half(last.v, b.v, degrees, true, allow_tiny_bound, used_bound, bits);
        arb_add(result, first.v, last.v, bits);
        return;
    }
    if (upper <= location) {
        arb_swap(a.v, b.v);
        arb_neg(a.v, a.v);
        arb_neg(b.v, b.v);
    }
    // Use central masses near zero and direct tails away from zero.
    // Both expressions are the same exact law and remain balls throughout.
    Ball square, nu;
    arb_sqr(square.v, b.v, bits);
    arb_set_d(nu.v, degrees);
    const bool central = arb_le(square.v, nu.v);
    student_interval_half(first.v, a.v, degrees, central, allow_tiny_bound, used_bound, bits);
    student_interval_half(last.v, b.v, degrees, central, allow_tiny_bound, used_bound, bits);
    if (central) arb_sub(result, last.v, first.v, bits);
    else arb_sub(result, first.v, last.v, bits);
}

bool project_interval(double *output, const arb_t result, slong bits) {
    if (!arb_is_finite(result)) return false;
    mpfr_t lo, hi;
    mpfr_init2(lo, bits);
    mpfr_init2(hi, bits);
    arb_get_interval_mpfr(lo, hi, result);
    const double lower = mpfr_get_d(lo, MPFR_RNDN);
    const double upper = mpfr_get_d(hi, MPFR_RNDN);
    mpfr_clear(lo);
    mpfr_clear(hi);
    if (lower != upper || lower < 0 || upper > 1) return false;
    // Probabilities have no negative zero; equal projected +/-0 bounds prove
    // that every nonnegative member of the enclosure rounds to positive zero.
    *output = lower == 0 ? 0 : lower;
    return true;
}
}

extern "C" AxiomNativeStatus axiom_student_interval_binary64(
    double lower, double upper, double degrees, double location, double scale,
    double *output, uint32_t *working_precision) noexcept
{
    if (output) *output = 0;
    if (working_precision) *working_precision = 0;
    if (!output || !working_precision || !std::isfinite(lower) || !std::isfinite(upper) ||
        !std::isfinite(degrees) || !std::isfinite(location) || !std::isfinite(scale))
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (lower > upper || degrees <= 0 || scale <= 0) return AXIOM_NATIVE_DOMAIN;
    if (lower == upper) return AXIOM_NATIVE_SUCCESS;
    try {
        SavedFlags saved;
        for (slong bits = 128; bits <= 4096; bits *= 2) {
            *working_precision = static_cast<uint32_t>(bits);
            Ball result;
            bool used_bound = false;
            student_interval(result.v, lower, upper, degrees, location, scale, true, used_bound, bits);
            if (project_interval(output, result.v, bits)) return AXIOM_NATIVE_SUCCESS;
            if (used_bound) {
                // A one-sided upper enclosure may be too wide near a rounding
                // boundary. Refine actual beta balls instead of rounding a tail.
                student_interval(result.v, lower, upper, degrees, location, scale, false, used_bound, bits);
                if (project_interval(output, result.v, bits)) return AXIOM_NATIVE_SUCCESS;
            }
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}
