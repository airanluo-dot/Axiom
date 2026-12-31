#include "AxiomRationalProjection.h"
#include <gmp.h>
#include <mpfr.h>
#include <cmath>
#include <cstring>
#include <new>
#include <string>

namespace {
struct RationalInput {
    mpq_t value;
    RationalInput() { mpq_init(value); }
    ~RationalInput() { mpq_clear(value); }
};
struct Real {
    mpfr_t value;
    explicit Real(mpfr_prec_t precision) { mpfr_init2(value, precision); }
    ~Real() { mpfr_clear(value); }
};
struct SavedFlags {
    mpfr_flags_t value = mpfr_flags_save();
    ~SavedFlags() { mpfr_flags_restore(value, MPFR_FLAGS_ALL); }
};
AxiomNativeStatus validate_integer(const char *text, size_t length)
{
    if (!text || !length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    const size_t start = text[0] == '-' || text[0] == '+' ? 1 : 0;
    if (length == start) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (length - start > 100000) return AXIOM_NATIVE_RESOURCE_LIMIT;
    for (size_t i = start; i < length; ++i)
        if (text[i] < '0' || text[i] > '9') return AXIOM_NATIVE_INVALID_ARGUMENT;
    return AXIOM_NATIVE_SUCCESS;
}
}

extern "C" AxiomNativeStatus axiom_rational_project_binary64(
    const char *operation, const char *numerator, size_t numerator_length,
    const char *denominator, size_t denominator_length,
    int32_t angle_degrees, uint32_t maximum_precision,
    double *output, uint32_t *working_precision) noexcept
{
    if (output) *output = 0;
    if (working_precision) *working_precision = 0;
    if (!operation || !output || !working_precision) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (maximum_precision < 128 || maximum_precision > 1048576 || (maximum_precision & (maximum_precision - 1)))
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    const bool identity = std::strcmp(operation, "identity") == 0;
    const bool square_root = std::strcmp(operation, "sqrt") == 0;
    const bool logarithm = std::strcmp(operation, "log") == 0;
    const bool logarithm_two = std::strcmp(operation, "log2") == 0;
    const bool logarithm_ten = std::strcmp(operation, "log10") == 0;
    const bool arc_sine = std::strcmp(operation, "asin") == 0;
    const bool arc_cosine = std::strcmp(operation, "acos") == 0;
    const bool area_cosine = std::strcmp(operation, "acosh") == 0;
    const bool area_tangent = std::strcmp(operation, "atanh") == 0;
    if (!identity && !square_root && !logarithm && !logarithm_two && !logarithm_ten
        && !arc_sine && !arc_cosine && !area_cosine && !area_tangent)
        return AXIOM_NATIVE_UNSUPPORTED;
    if ((angle_degrees != 0 && angle_degrees != 1) || (angle_degrees && !arc_sine && !arc_cosine))
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    const auto n_status = validate_integer(numerator, numerator_length);
    if (n_status != AXIOM_NATIVE_SUCCESS) return n_status;
    const auto d_status = validate_integer(denominator, denominator_length);
    if (d_status != AXIOM_NATIVE_SUCCESS) return d_status;
    try {
        SavedFlags flags;
        RationalInput exact;
        auto read = [](mpz_ptr value, const char *text, size_t length) {
            const size_t skip = text[0] == '+' ? 1 : 0;
            return mpz_set_str(value, std::string(text + skip, length - skip).c_str(), 10);
        };
        if (read(mpq_numref(exact.value), numerator, numerator_length)
            || read(mpq_denref(exact.value), denominator, denominator_length))
            return AXIOM_NATIVE_INVALID_ARGUMENT;
        if (mpz_sgn(mpq_denref(exact.value)) <= 0) return AXIOM_NATIVE_DOMAIN;
        mpq_canonicalize(exact.value);
        const int sign = mpq_sgn(exact.value);
        if ((square_root && sign < 0) || ((logarithm || logarithm_two || logarithm_ten) && sign <= 0))
            return AXIOM_NATIVE_DOMAIN;
        const int below_negative_one = mpq_cmp_si(exact.value, -1, 1);
        const int above_one = mpq_cmp_ui(exact.value, 1, 1);
        if (((arc_sine || arc_cosine) && (below_negative_one < 0 || above_one > 0))
            || (area_cosine && above_one < 0)
            || (area_tangent && (below_negative_one <= 0 || above_one >= 0)))
            return AXIOM_NATIVE_DOMAIN;
        for (mpfr_prec_t precision = 128; precision <= maximum_precision; precision *= 2) {
            *working_precision = static_cast<uint32_t>(precision);
            Real lower(precision), upper(precision);
            mpfr_set_q(lower.value, exact.value, MPFR_RNDD);
            mpfr_set_q(upper.value, exact.value, MPFR_RNDU);
            if (square_root) {
                mpfr_sqrt(lower.value, lower.value, MPFR_RNDD);
                mpfr_sqrt(upper.value, upper.value, MPFR_RNDU);
            } else if (logarithm) {
                mpfr_log(lower.value, lower.value, MPFR_RNDD);
                mpfr_log(upper.value, upper.value, MPFR_RNDU);
            } else if (logarithm_two) {
                mpfr_log2(lower.value, lower.value, MPFR_RNDD);
                mpfr_log2(upper.value, upper.value, MPFR_RNDU);
            } else if (logarithm_ten) {
                mpfr_log10(lower.value, lower.value, MPFR_RNDD);
                mpfr_log10(upper.value, upper.value, MPFR_RNDU);
            } else if (arc_sine) {
                mpfr_asin(lower.value, lower.value, MPFR_RNDD);
                mpfr_asin(upper.value, upper.value, MPFR_RNDU);
            } else if (arc_cosine) {
                // acos is decreasing; reverse the input endpoints first.
                mpfr_swap(lower.value, upper.value);
                mpfr_acos(lower.value, lower.value, MPFR_RNDD);
                mpfr_acos(upper.value, upper.value, MPFR_RNDU);
            } else if (area_cosine) {
                mpfr_acosh(lower.value, lower.value, MPFR_RNDD);
                mpfr_acosh(upper.value, upper.value, MPFR_RNDU);
            } else if (area_tangent) {
                mpfr_atanh(lower.value, lower.value, MPFR_RNDD);
                mpfr_atanh(upper.value, upper.value, MPFR_RNDU);
            }
            if (angle_degrees) {
                Real pi_lower(precision), pi_upper(precision);
                mpfr_const_pi(pi_lower.value, MPFR_RNDD);
                mpfr_const_pi(pi_upper.value, MPFR_RNDU);
                mpfr_mul_ui(lower.value, lower.value, 180, MPFR_RNDD);
                mpfr_mul_ui(upper.value, upper.value, 180, MPFR_RNDU);
                mpfr_div(lower.value, lower.value, mpfr_sgn(lower.value) < 0 ? pi_lower.value : pi_upper.value, MPFR_RNDD);
                mpfr_div(upper.value, upper.value, mpfr_sgn(upper.value) < 0 ? pi_upper.value : pi_lower.value, MPFR_RNDU);
            }
            const double lo = mpfr_get_d(lower.value, MPFR_RNDN);
            const double hi = mpfr_get_d(upper.value, MPFR_RNDN);
            if (lo == hi && (lo != 0 || std::signbit(lo) == std::signbit(hi))) {
                *output = lo;
                return AXIOM_NATIVE_SUCCESS;
            }
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}
