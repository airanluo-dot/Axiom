#include "AxiomDecimal.h"
#include <gmp.h>
#include <mpfr.h>
#include <cstdlib>
#include <cstring>
#include <new>
#include <string>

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
