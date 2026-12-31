#include "AxiomPolynomialRealRootCount.h"
#include <flint/fmpz.h>
#include <flint/fmpz_poly.h>
#include <new>
#include <stdexcept>
#include <string>

namespace {
struct IntegerPolynomial {
    fmpz_poly_t value;
    IntegerPolynomial() { fmpz_poly_init(value); }
    ~IntegerPolynomial() { fmpz_poly_clear(value); }
    IntegerPolynomial(const IntegerPolynomial &) = delete;
    IntegerPolynomial &operator=(const IntegerPolynomial &) = delete;
};
struct IntegerCoefficient {
    fmpz_t value;
    IntegerCoefficient() { fmpz_init(value); }
    ~IntegerCoefficient() { fmpz_clear(value); }
    IntegerCoefficient(const IntegerCoefficient &) = delete;
    IntegerCoefficient &operator=(const IntegerCoefficient &) = delete;
};
}

extern "C" AxiomNativeStatus axiom_polynomial_real_root_count(
    const char *coefficients, size_t length, int32_t *root_count) noexcept
{
    if (root_count) *root_count = -1;
    if (!coefficients || !length || !root_count) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (length > 32768) return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        IntegerPolynomial polynomial;
        IntegerCoefficient coefficient;
        size_t begin = 0, count = 0, total_bits = 0;
        for (size_t end = 0; end <= length; ++end) {
            if (end != length && coefficients[end] != ';') continue;
            if (begin == end) return AXIOM_NATIVE_INVALID_ARGUMENT;
            if (count >= 5) return AXIOM_NATIVE_RESOURCE_LIMIT;
            const std::string token(coefficients + begin, end - begin);
            for (size_t i = 0; i < token.size(); ++i) {
                if (token[i] >= '0' && token[i] <= '9') continue;
                if (token[i] == '-' && i == 0 && token.size() > 1) continue;
                return AXIOM_NATIVE_INVALID_ARGUMENT;
            }
            if (fmpz_set_str(coefficient.value, token.c_str(), 10) != 0)
                return AXIOM_NATIVE_INVALID_ARGUMENT;
            const auto bits = fmpz_bits(coefficient.value);
            total_bits += bits;
            if (bits > 8192 || total_bits > 32768) return AXIOM_NATIVE_RESOURCE_LIMIT;
            fmpz_poly_set_coeff_fmpz(polynomial.value, static_cast<slong>(count++), coefficient.value);
            begin = end + 1;
        }
        const slong degree = fmpz_poly_degree(polynomial.value);
        if (degree < 0) return AXIOM_NATIVE_DOMAIN;
        if (degree == 0) { *root_count = 0; return AXIOM_NATIVE_SUCCESS; }
        // The upstream API requires squarefree input. A public C ABI caller
        // cannot be assumed to have used the verified factorization bridge.
        if (!fmpz_poly_is_squarefree(polynomial.value)) return AXIOM_NATIVE_DOMAIN;
        const slong roots = fmpz_poly_num_real_roots_sturm(polynomial.value);
        if (roots < 0 || roots > degree) return AXIOM_NATIVE_INTERNAL_FAILURE;
        *root_count = static_cast<int32_t>(roots);
        return AXIOM_NATIVE_SUCCESS;
    } catch (const std::bad_alloc &) {
        return AXIOM_NATIVE_ALLOCATION_FAILURE;
    } catch (const std::length_error &) {
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    } catch (...) {
        return AXIOM_NATIVE_INTERNAL_FAILURE;
    }
}
