#include "AxiomDecimal.h"
#include <gmp.h>
#include <mpfr.h>
#include <cstdlib>
#include <cstring>
#include <new>
#include <string>
#include <algorithm>
#include <cmath>

namespace {
struct Integer {
    mpz_t value;
    Integer() { mpz_init(value); }
    ~Integer() { mpz_clear(value); }
};
struct Real {
    mpfr_t value;
    explicit Real(mpfr_prec_t precision) { mpfr_init2(value, precision); }
    ~Real() { mpfr_clear(value); }
};
struct Fraction {
    mpq_t value;
    Fraction() { mpq_init(value); }
    ~Fraction() { mpq_clear(value); }
};
struct SavedFlags {
    mpfr_flags_t value = mpfr_flags_save();
    ~SavedFlags() { mpfr_flags_restore(value, MPFR_FLAGS_ALL); }
};
}

extern "C" {
const char *axiom_decimal_backend_version(void) noexcept { return mpfr_get_version(); }
int32_t axiom_decimal_backend_thread_safe(void) noexcept { return mpfr_buildopt_tls_p(); }

AxiomNativeStatus axiom_decimal_elementary(const char *operation,
                                            const char *input, size_t input_length,
                                            uint32_t places, char **output,
                                            size_t *output_length) noexcept
{
    if (output) *output = nullptr;
    if (output_length) *output_length = 0;
    if (!operation || !input || !output || !output_length || input_length == 0)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (places < 1 || places > 12000 || input_length > 100000)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    const size_t start = input[0] == '-' || input[0] == '+' ? 1 : 0;
    if (start == input_length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    for (size_t i = start; i < input_length; ++i)
        if (input[i] < '0' || input[i] > '9') return AXIOM_NATIVE_INVALID_ARGUMENT;
    try {
        // Four bits per decimal digit exceed log2(10). Include both the entire
        // input integer and target scale, plus guard bits. The Swift evaluator
        // independently recomputes at greater precision before publishing.
        const mpfr_prec_t precision = static_cast<mpfr_prec_t>(4 * (input_length + places + 48));
        Integer integer, scale, rounded;
        const size_t skip = input[0] == '+' ? 1 : 0;
        const std::string text(input + skip, input_length - skip);
        if (mpz_set_str(integer.value, text.c_str(), 10) != 0) return AXIOM_NATIVE_INVALID_ARGUMENT;
        mpz_ui_pow_ui(scale.value, 10, places);
        Real value(precision), result(precision);
        mpfr_set_z(value.value, integer.value, MPFR_RNDN);
        mpfr_div_z(value.value, value.value, scale.value, MPFR_RNDN);
        if (std::strcmp(operation, "pi") == 0) mpfr_const_pi(result.value, MPFR_RNDN);
        else if (std::strcmp(operation, "sqrt") == 0) {
            if (mpz_sgn(integer.value) < 0) return AXIOM_NATIVE_DOMAIN;
            mpfr_sqrt(result.value, value.value, MPFR_RNDN);
        } else if (std::strcmp(operation, "exp") == 0) mpfr_exp(result.value, value.value, MPFR_RNDN);
        else if (std::strcmp(operation, "log") == 0) {
            if (mpz_sgn(integer.value) <= 0) return AXIOM_NATIVE_DOMAIN;
            mpfr_log(result.value, value.value, MPFR_RNDN);
        } else if (std::strcmp(operation, "atan") == 0) mpfr_atan(result.value, value.value, MPFR_RNDN);
        else if (std::strcmp(operation, "sin") == 0) mpfr_sin(result.value, value.value, MPFR_RNDN);
        else if (std::strcmp(operation, "cos") == 0) mpfr_cos(result.value, value.value, MPFR_RNDN);
        else return AXIOM_NATIVE_UNSUPPORTED;
        if (!mpfr_number_p(result.value)) return AXIOM_NATIVE_DOMAIN;
        // Refuse a result exceeding the evaluator's 10000 integer-digit limit
        // before allocating its decimal serialization.
        if (!mpfr_zero_p(result.value) && mpfr_get_exp(result.value) > 33220) return AXIOM_NATIVE_RESOURCE_LIMIT;
        mpfr_mul_z(result.value, result.value, scale.value, MPFR_RNDN);
        mpfr_round(result.value, result.value);
        mpfr_get_z(rounded.value, result.value, MPFR_RNDZ);
        const size_t capacity = mpz_sizeinbase(rounded.value, 10) + 2;
        auto *buffer = static_cast<char *>(std::malloc(capacity));
        if (!buffer) return AXIOM_NATIVE_ALLOCATION_FAILURE;
        mpz_get_str(buffer, 10, rounded.value);
        *output_length = std::strlen(buffer);
        *output = buffer;
        return AXIOM_NATIVE_SUCCESS;
    } catch (const std::bad_alloc &) {
        return AXIOM_NATIVE_ALLOCATION_FAILURE;
    } catch (...) {
        return AXIOM_NATIVE_INTERNAL_FAILURE;
    }
}
}

static AxiomNativeStatus decimal_interval(
    const char *operation, const char *lower, size_t lower_length,
    const char *upper, size_t upper_length, uint32_t places,
    char **output_lower, char **output_upper, uint32_t root_degree = 0) noexcept
{
    if (output_lower) *output_lower = nullptr;
    if (output_upper) *output_upper = nullptr;
    if (!operation || !lower || !upper || !output_lower || !output_upper || output_lower == output_upper)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (places < 1 || places > 12000 || lower_length > 100000 || upper_length > 100000)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    auto valid_integer = [](const char *value, size_t length) {
        if (!length) return false;
        const size_t start = value[0] == '-' || value[0] == '+' ? 1 : 0;
        if (start == length) return false;
        for (size_t i = start; i < length; ++i) if (value[i] < '0' || value[i] > '9') return false;
        return true;
    };
    if (!valid_integer(lower, lower_length) || !valid_integer(upper, upper_length)) return AXIOM_NATIVE_INVALID_ARGUMENT;
    try {
        SavedFlags flags;
        const mpfr_prec_t precision = static_cast<mpfr_prec_t>(4 * (std::max(lower_length, upper_length) + places + 48));
        Integer low_integer, high_integer, scale, low_result, high_result;
        auto set_integer = [](mpz_ptr result, const char *input, size_t length) {
            const size_t skip = input[0] == '+' ? 1 : 0;
            return mpz_set_str(result, std::string(input + skip, length - skip).c_str(), 10);
        };
        if (set_integer(low_integer.value, lower, lower_length) || set_integer(high_integer.value, upper, upper_length)
            || mpz_cmp(low_integer.value, high_integer.value) > 0) return AXIOM_NATIVE_INVALID_ARGUMENT;
        mpz_ui_pow_ui(scale.value, 10, places);
        Real lo(precision), hi(precision), result_lo(precision), result_hi(precision);
        mpfr_set_z(lo.value, low_integer.value, MPFR_RNDD);
        mpfr_div_z(lo.value, lo.value, scale.value, MPFR_RNDD);
        mpfr_set_z(hi.value, high_integer.value, MPFR_RNDU);
        mpfr_div_z(hi.value, hi.value, scale.value, MPFR_RNDU);
        if (std::strcmp(operation, "pi") == 0) {
            mpfr_const_pi(result_lo.value, MPFR_RNDD); mpfr_const_pi(result_hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "sqrt") == 0) {
            if (mpfr_sgn(hi.value) < 0) return AXIOM_NATIVE_DOMAIN;
            if (mpfr_sgn(lo.value) < 0) return AXIOM_NATIVE_INDETERMINATE;
            mpfr_sqrt(result_lo.value, lo.value, MPFR_RNDD); mpfr_sqrt(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "root") == 0) {
            if (root_degree == 0) return AXIOM_NATIVE_DOMAIN;
            if (root_degree > 100000) return AXIOM_NATIVE_RESOURCE_LIMIT;
            if (root_degree % 2 == 0) {
                if (mpfr_sgn(hi.value) < 0) return AXIOM_NATIVE_DOMAIN;
                if (mpfr_sgn(lo.value) < 0) return AXIOM_NATIVE_INDETERMINATE;
            }
            mpfr_rootn_ui(result_lo.value, lo.value, root_degree, MPFR_RNDD);
            mpfr_rootn_ui(result_hi.value, hi.value, root_degree, MPFR_RNDU);
        } else if (std::strcmp(operation, "log") == 0) {
            if (mpfr_sgn(hi.value) <= 0) return AXIOM_NATIVE_DOMAIN;
            if (mpfr_sgn(lo.value) <= 0) return AXIOM_NATIVE_INDETERMINATE;
            mpfr_log(result_lo.value, lo.value, MPFR_RNDD); mpfr_log(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "exp") == 0) {
            mpfr_exp(result_lo.value, lo.value, MPFR_RNDD); mpfr_exp(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "atan") == 0) {
            mpfr_atan(result_lo.value, lo.value, MPFR_RNDD); mpfr_atan(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "asinh") == 0) {
            mpfr_asinh(result_lo.value, lo.value, MPFR_RNDD); mpfr_asinh(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "acosh") == 0) {
            if (mpfr_cmp_ui(hi.value, 1) < 0) return AXIOM_NATIVE_DOMAIN;
            if (mpfr_cmp_ui(lo.value, 1) < 0) return AXIOM_NATIVE_INDETERMINATE;
            mpfr_acosh(result_lo.value, lo.value, MPFR_RNDD); mpfr_acosh(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "atanh") == 0) {
            if (mpfr_cmp_si(hi.value, -1) <= 0 || mpfr_cmp_ui(lo.value, 1) >= 0) return AXIOM_NATIVE_DOMAIN;
            if (mpfr_cmp_si(lo.value, -1) <= 0 || mpfr_cmp_ui(hi.value, 1) >= 0) return AXIOM_NATIVE_INDETERMINATE;
            mpfr_atanh(result_lo.value, lo.value, MPFR_RNDD); mpfr_atanh(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "asin") == 0 || std::strcmp(operation, "acos") == 0) {
            if (mpfr_cmp_si(hi.value, -1) < 0 || mpfr_cmp_ui(lo.value, 1) > 0) return AXIOM_NATIVE_DOMAIN;
            if (mpfr_cmp_si(lo.value, -1) < 0 || mpfr_cmp_ui(hi.value, 1) > 0) return AXIOM_NATIVE_INDETERMINATE;
            if (std::strcmp(operation, "asin") == 0) {
                mpfr_asin(result_lo.value, lo.value, MPFR_RNDD); mpfr_asin(result_hi.value, hi.value, MPFR_RNDU);
            } else {
                mpfr_acos(result_lo.value, hi.value, MPFR_RNDD); mpfr_acos(result_hi.value, lo.value, MPFR_RNDU);
            }
        } else if (std::strcmp(operation, "sinh") == 0) {
            mpfr_sinh(result_lo.value, lo.value, MPFR_RNDD); mpfr_sinh(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "tanh") == 0) {
            mpfr_tanh(result_lo.value, lo.value, MPFR_RNDD); mpfr_tanh(result_hi.value, hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "csch") == 0 || std::strcmp(operation, "coth") == 0) {
            if (mpfr_zero_p(lo.value) && mpfr_zero_p(hi.value)) return AXIOM_NATIVE_DOMAIN;
            if (mpfr_sgn(lo.value) <= 0 && mpfr_sgn(hi.value) >= 0) return AXIOM_NATIVE_INDETERMINATE;
            // Both functions decrease on each side of their pole. Evaluate
            // the dedicated MPFR function so a large sinh/cosh intermediary
            // cannot hide a representable reciprocal or bounded coth result.
            if (std::strcmp(operation, "csch") == 0) {
                mpfr_csch(result_lo.value, hi.value, MPFR_RNDD); mpfr_csch(result_hi.value, lo.value, MPFR_RNDU);
            } else {
                mpfr_coth(result_lo.value, hi.value, MPFR_RNDD); mpfr_coth(result_hi.value, lo.value, MPFR_RNDU);
            }
        } else if (std::strcmp(operation, "sech") == 0) {
            Real left_lo(precision), left_hi(precision), right_lo(precision), right_hi(precision);
            mpfr_sech(left_lo.value, lo.value, MPFR_RNDD); mpfr_sech(left_hi.value, lo.value, MPFR_RNDU);
            mpfr_sech(right_lo.value, hi.value, MPFR_RNDD); mpfr_sech(right_hi.value, hi.value, MPFR_RNDU);
            mpfr_min(result_lo.value, left_lo.value, right_lo.value, MPFR_RNDD);
            if (mpfr_sgn(lo.value) <= 0 && mpfr_sgn(hi.value) >= 0) mpfr_set_ui(result_hi.value, 1, MPFR_RNDU);
            else mpfr_max(result_hi.value, left_hi.value, right_hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "cosh") == 0) {
            Real left_lo(precision), left_hi(precision), right_lo(precision), right_hi(precision);
            mpfr_cosh(left_lo.value, lo.value, MPFR_RNDD); mpfr_cosh(left_hi.value, lo.value, MPFR_RNDU);
            mpfr_cosh(right_lo.value, hi.value, MPFR_RNDD); mpfr_cosh(right_hi.value, hi.value, MPFR_RNDU);
            if (mpfr_sgn(lo.value) <= 0 && mpfr_sgn(hi.value) >= 0) mpfr_set_ui(result_lo.value, 1, MPFR_RNDD);
            else mpfr_min(result_lo.value, left_lo.value, right_lo.value, MPFR_RNDD);
            mpfr_max(result_hi.value, left_hi.value, right_hi.value, MPFR_RNDU);
        } else if (std::strcmp(operation, "sin") == 0 || std::strcmp(operation, "cos") == 0) {
            Real center(precision), left_distance(precision), right_distance(precision), radius(precision);
            mpfr_add(center.value, lo.value, hi.value, MPFR_RNDN);
            mpfr_div_ui(center.value, center.value, 2, MPFR_RNDN);
            mpfr_sub(left_distance.value, center.value, lo.value, MPFR_RNDU);
            mpfr_sub(right_distance.value, hi.value, center.value, MPFR_RNDU);
            mpfr_max(radius.value, left_distance.value, right_distance.value, MPFR_RNDU);
            if (std::strcmp(operation, "sin") == 0) {
                mpfr_sin(result_lo.value, center.value, MPFR_RNDD); mpfr_sin(result_hi.value, center.value, MPFR_RNDU);
            } else {
                mpfr_cos(result_lo.value, center.value, MPFR_RNDD); mpfr_cos(result_hi.value, center.value, MPFR_RNDU);
            }
            // |sin(a)-sin(b)| and |cos(a)-cos(b)| <= |a-b| globally.
            // This encloses internal extrema as well as endpoint values.
            mpfr_sub(result_lo.value, result_lo.value, radius.value, MPFR_RNDD);
            mpfr_add(result_hi.value, result_hi.value, radius.value, MPFR_RNDU);
            if (mpfr_cmp_si(result_lo.value, -1) < 0) mpfr_set_si(result_lo.value, -1, MPFR_RNDD);
            if (mpfr_cmp_ui(result_hi.value, 1) > 0) mpfr_set_ui(result_hi.value, 1, MPFR_RNDU);
        } else return AXIOM_NATIVE_UNSUPPORTED;
        if (!mpfr_number_p(result_lo.value) || !mpfr_number_p(result_hi.value)) return AXIOM_NATIVE_RESOURCE_LIMIT;
        if ((!mpfr_zero_p(result_lo.value) && mpfr_get_exp(result_lo.value) > 33220)
            || (!mpfr_zero_p(result_hi.value) && mpfr_get_exp(result_hi.value) > 33220)) return AXIOM_NATIVE_RESOURCE_LIMIT;
        mpfr_mul_z(result_lo.value, result_lo.value, scale.value, MPFR_RNDD);
        mpfr_mul_z(result_hi.value, result_hi.value, scale.value, MPFR_RNDU);
        mpfr_get_z(low_result.value, result_lo.value, MPFR_RNDD);
        mpfr_get_z(high_result.value, result_hi.value, MPFR_RNDU);
        auto *low_buffer = static_cast<char *>(std::malloc(mpz_sizeinbase(low_result.value, 10) + 2));
        auto *high_buffer = static_cast<char *>(std::malloc(mpz_sizeinbase(high_result.value, 10) + 2));
        if (!low_buffer || !high_buffer) { std::free(low_buffer); std::free(high_buffer); return AXIOM_NATIVE_ALLOCATION_FAILURE; }
        mpz_get_str(low_buffer, 10, low_result.value); mpz_get_str(high_buffer, 10, high_result.value);
        *output_lower = low_buffer; *output_upper = high_buffer;
        return AXIOM_NATIVE_SUCCESS;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}

extern "C" AxiomNativeStatus axiom_decimal_interval(
    const char *operation, const char *lower, size_t lower_length,
    const char *upper, size_t upper_length, uint32_t places,
    char **output_lower, char **output_upper) noexcept
{
    return decimal_interval(operation, lower, lower_length, upper, upper_length,
                            places, output_lower, output_upper);
}

extern "C" AxiomNativeStatus axiom_decimal_root_interval(
    uint32_t degree, const char *lower, size_t lower_length,
    const char *upper, size_t upper_length, uint32_t places,
    char **output_lower, char **output_upper) noexcept
{
    return decimal_interval("root", lower, lower_length, upper, upper_length,
                            places, output_lower, output_upper, degree);
}

extern "C" AxiomNativeStatus axiom_rational_binary64(
    const char *numerator, size_t numerator_length,
    const char *denominator, size_t denominator_length,
    int32_t square_root, double *output) noexcept
{
    if (output) *output = 0;
    if (!numerator || !denominator || !output || (square_root != 0 && square_root != 1))
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    // This adapter serves bounded closed-form moments of binary64 inputs.
    // It is deliberately not an unbounded arbitrary-size conversion endpoint.
    if (numerator_length > 4096 || denominator_length > 4096)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    auto valid_integer = [](const char *value, size_t length) {
        if (!length) return false;
        const size_t start = value[0] == '-' || value[0] == '+' ? 1 : 0;
        if (start == length) return false;
        for (size_t i = start; i < length; ++i)
            if (value[i] < '0' || value[i] > '9') return false;
        return true;
    };
    if (!valid_integer(numerator, numerator_length) || !valid_integer(denominator, denominator_length))
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    try {
        SavedFlags flags;
        Fraction exact;
        auto set_integer = [](mpz_ptr result, const char *input, size_t length) {
            const size_t skip = input[0] == '+' ? 1 : 0;
            return mpz_set_str(result, std::string(input + skip, length - skip).c_str(), 10);
        };
        if (set_integer(mpq_numref(exact.value), numerator, numerator_length)
            || set_integer(mpq_denref(exact.value), denominator, denominator_length))
            return AXIOM_NATIVE_INVALID_ARGUMENT;
        if (mpz_sgn(mpq_denref(exact.value)) <= 0) return AXIOM_NATIVE_DOMAIN;
        if (square_root && mpq_sgn(exact.value) < 0) return AXIOM_NATIVE_DOMAIN;
        mpq_canonicalize(exact.value);
        // The two outward values may each round again when converted to a
        // subnormal double. Agreement of both rounded bounds certifies the
        // final IEEE nearest-even result and prevents double-rounding errors.
        // No exponent range, default precision, or process rounding mode is
        // changed; the caller's thread-local MPFR flags are also restored.
        for (mpfr_prec_t precision = 128; precision <= 32768; precision *= 2) {
            Real lower(precision), upper(precision);
            mpfr_set_q(lower.value, exact.value, MPFR_RNDD);
            mpfr_set_q(upper.value, exact.value, MPFR_RNDU);
            if (square_root) {
                mpfr_sqrt(lower.value, lower.value, MPFR_RNDD);
                mpfr_sqrt(upper.value, upper.value, MPFR_RNDU);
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
