#include "AxiomPolynomialFactorCandidate.h"
#include <gmp.h>
#include <flint/fmpq.h>
#include <flint/fmpq_poly.h>
#include <flint/fmpz.h>
#include <flint/fmpz_poly.h>
#include <flint/fmpz_poly_factor.h>
#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <new>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
struct RationalValue {
    mpq_t value;
    RationalValue() { mpq_init(value); }
    ~RationalValue() { mpq_clear(value); }
    RationalValue(const RationalValue &) = delete;
    RationalValue &operator=(const RationalValue &) = delete;
};
struct FlintRational {
    fmpq_t value;
    FlintRational() { fmpq_init(value); }
    ~FlintRational() { fmpq_clear(value); }
    FlintRational(const FlintRational &) = delete;
    FlintRational &operator=(const FlintRational &) = delete;
};
struct IntegerValue {
    fmpz_t value;
    IntegerValue() { fmpz_init(value); }
    ~IntegerValue() { fmpz_clear(value); }
    IntegerValue(const IntegerValue &) = delete;
    IntegerValue &operator=(const IntegerValue &) = delete;
};
struct RationalPolynomial {
    fmpq_poly_t value;
    RationalPolynomial() { fmpq_poly_init(value); }
    ~RationalPolynomial() { fmpq_poly_clear(value); }
    RationalPolynomial(const RationalPolynomial &) = delete;
    RationalPolynomial &operator=(const RationalPolynomial &) = delete;
};
struct IntegerPolynomial {
    fmpz_poly_t value;
    IntegerPolynomial() { fmpz_poly_init(value); }
    ~IntegerPolynomial() { fmpz_poly_clear(value); }
    IntegerPolynomial(const IntegerPolynomial &) = delete;
    IntegerPolynomial &operator=(const IntegerPolynomial &) = delete;
};
struct PolynomialFactors {
    fmpz_poly_factor_t value;
    PolynomialFactors() { fmpz_poly_factor_init(value); }
    ~PolynomialFactors() { fmpz_poly_factor_clear(value); }
    PolynomialFactors(const PolynomialFactors &) = delete;
    PolynomialFactors &operator=(const PolynomialFactors &) = delete;
};

std::string rational_text(const mpq_t value)
{
    const size_t length = mpz_sizeinbase(mpq_numref(value), 10)
                        + mpz_sizeinbase(mpq_denref(value), 10) + 4;
    std::vector<char> buffer(length);
    mpq_get_str(buffer.data(), 10, value);
    return std::string(buffer.data());
}

std::string integer_text(const fmpz_t value)
{
    const size_t length = fmpz_sizeinbase(value, 10) + 3;
    std::vector<char> buffer(length);
    fmpz_get_str(buffer.data(), 10, value);
    return std::string(buffer.data());
}

AxiomNativeStatus store(const std::string &text, char **output, size_t *length)
{
    if (text.size() > 262144) return AXIOM_NATIVE_RESOURCE_LIMIT;
    auto *buffer = static_cast<char *>(std::malloc(text.size() + 1));
    if (!buffer) return AXIOM_NATIVE_ALLOCATION_FAILURE;
    std::memcpy(buffer, text.c_str(), text.size() + 1);
    *output = buffer;
    *length = text.size();
    return AXIOM_NATIVE_SUCCESS;
}
} // namespace

extern "C" {
const char *axiom_polynomial_factor_backend_version(void) noexcept { return flint_version; }

AxiomNativeStatus axiom_polynomial_factor(const char *coefficients, size_t length,
                                         char **output, size_t *output_length) noexcept
{
    if (output) *output = nullptr;
    if (output_length) *output_length = 0;
    if (!coefficients || !length || !output || !output_length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (length > 262144) return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        RationalPolynomial polynomial;
        RationalValue coefficient;
        FlintRational flint_coefficient;
        size_t begin = 0, count = 0, input_bits = 0;
        for (size_t end = 0; end <= length; ++end) {
            if (end != length && coefficients[end] != ';') continue;
            if (begin == end) return AXIOM_NATIVE_INVALID_ARGUMENT;
            if (count >= 65) return AXIOM_NATIVE_RESOURCE_LIMIT;
            const std::string token(coefficients + begin, end - begin);
            size_t slashes = 0;
            for (size_t index = 0; index < token.size(); ++index) {
                const char byte = token[index];
                if (byte >= '0' && byte <= '9') continue;
                if (byte == '-' && index == 0 && token.size() > 1) continue;
                if (byte == '/' && index > 0 && index + 1 < token.size() && slashes++ == 0) continue;
                return AXIOM_NATIVE_INVALID_ARGUMENT;
            }
            if (mpq_set_str(coefficient.value, token.c_str(), 10) != 0) return AXIOM_NATIVE_INVALID_ARGUMENT;
            if (mpz_sgn(mpq_denref(coefficient.value)) == 0) return AXIOM_NATIVE_DOMAIN;
            mpq_canonicalize(coefficient.value);
            const auto numerator_bits = mpz_sizeinbase(mpq_numref(coefficient.value), 2);
            const auto denominator_bits = mpz_sizeinbase(mpq_denref(coefficient.value), 2);
            input_bits += numerator_bits + denominator_bits;
            if (numerator_bits > 4096 || denominator_bits > 4096 || input_bits > 65536)
                return AXIOM_NATIVE_RESOURCE_LIMIT;
            fmpq_set_mpq(flint_coefficient.value, coefficient.value);
            fmpq_poly_set_coeff_fmpq(polynomial.value, static_cast<slong>(count++), flint_coefficient.value);
            begin = end + 1;
        }
        const slong degree = fmpq_poly_degree(polynomial.value);
        if (degree <= 0) {
            fmpq_poly_get_coeff_fmpq(flint_coefficient.value, polynomial.value, 0);
            fmpq_get_mpq(coefficient.value, flint_coefficient.value);
            return store(rational_text(coefficient.value), output, output_length);
        }

        // Canonical QQ[x] storage supplies a common positive denominator. Its
        // integral numerator has exactly the same nonconstant rational factors.
        IntegerPolynomial numerator, reconstructed, factor, power;
        IntegerValue denominator, content, scalar;
        fmpq_poly_get_numerator(numerator.value, polynomial.value);
        fmpq_poly_get_denominator(denominator.value, polynomial.value);
        flint_bitcnt_t maximum_bits = 0;
        for (slong index = 0; index <= degree; ++index) {
            fmpz_poly_get_coeff_fmpz(scalar.value, numerator.value, index);
            maximum_bits = std::max(maximum_bits, fmpz_bits(scalar.value));
        }
        if (maximum_bits > 8192 || static_cast<size_t>(degree) * maximum_bits > 131072)
            return AXIOM_NATIVE_RESOURCE_LIMIT;

        // This is the established library's ordinary polynomial-factor API.
        // Axiom does not implement, alter or expose its internal algorithms.
        PolynomialFactors factors;
        fmpz_poly_factor(factors.value, numerator.value);
        fmpz_poly_factor_get_fmpz(content.value, factors.value);
        fmpz_poly_set_fmpz(reconstructed.value, content.value);
        fmpq_set_fmpz_frac(flint_coefficient.value, content.value, denominator.value);
        fmpq_get_mpq(coefficient.value, flint_coefficient.value);
        std::string result = rational_text(coefficient.value);
        if (factors.value->num < 1 || factors.value->num > degree) return AXIOM_NATIVE_INTERNAL_FAILURE;
        slong reconstructed_degree = 0;
        for (slong index = 0; index < factors.value->num; ++index) {
            fmpz_poly_factor_get_fmpz_poly(factor.value, factors.value, index);
            const slong factor_degree = fmpz_poly_degree(factor.value);
            const slong multiplicity = factors.value->exp[index];
            if (factor_degree <= 0 || multiplicity <= 0 || multiplicity > degree
                || factor_degree > degree / multiplicity) return AXIOM_NATIVE_INTERNAL_FAILURE;
            reconstructed_degree += factor_degree * multiplicity;
            if (reconstructed_degree > degree) return AXIOM_NATIVE_INTERNAL_FAILURE;
            fmpz_poly_get_coeff_fmpz(scalar.value, factor.value, factor_degree);
            if (fmpz_sgn(scalar.value) <= 0) return AXIOM_NATIVE_INTERNAL_FAILURE;
            fmpz_poly_pow(power.value, factor.value, static_cast<ulong>(multiplicity));
            fmpz_poly_mul(reconstructed.value, reconstructed.value, power.value);
            result += '\n' + std::to_string(multiplicity) + '|';
            for (slong exponent = 0; exponent <= factor_degree; ++exponent) {
                if (exponent) result += ';';
                fmpz_poly_get_coeff_fmpz(scalar.value, factor.value, exponent);
                result += integer_text(scalar.value);
            }
            if (result.size() > 262144) return AXIOM_NATIVE_RESOURCE_LIMIT;
        }
        // Full exact multiplication validates the returned content, all factors
        // and multiplicities; sampled equality cannot establish this invariant.
        if (reconstructed_degree != degree || !fmpz_poly_equal(reconstructed.value, numerator.value))
            return AXIOM_NATIVE_INTERNAL_FAILURE;
        return store(result, output, output_length);
    } catch (const std::bad_alloc &) {
        return AXIOM_NATIVE_ALLOCATION_FAILURE;
    } catch (const std::length_error &) {
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    } catch (...) {
        return AXIOM_NATIVE_INTERNAL_FAILURE;
    }
}
}
