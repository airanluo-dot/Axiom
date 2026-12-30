#include "AxiomPolynomial.h"
#include <symengine/polys/uratpoly.h>
#include <symengine/symbol.h>
#include <symengine/symengine_config.h>
#include <cstdlib>
#include <cstring>
#include <new>
#include <string>
#include <vector>

extern "C" {
const char *axiom_polynomial_backend_version(void) noexcept { return SymEngine::get_version(); }

AxiomNativeStatus axiom_polynomial_power(const char *coefficients, size_t length,
                                         uint32_t exponent, char **output,
                                         size_t *output_length) noexcept
{
    if (output) *output = nullptr;
    if (output_length) *output_length = 0;
    if (!coefficients || !length || !output || !output_length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (length > 8000000 || exponent > 64) return AXIOM_NATIVE_RESOURCE_LIMIT;
    // Bound work before SymEngine allocates expanded coefficients. This is a
    // conservative input-work budget, not a claim about the eventual degree.
    if (exponent > 1 && length > 8000000 / exponent) return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        std::vector<SymEngine::rational_class> values;
        size_t begin = 0;
        for (size_t end = 0; end <= length; ++end) {
            if (end != length && coefficients[end] != ';') continue;
            if (begin == end) return AXIOM_NATIVE_INVALID_ARGUMENT;
            const std::string token(coefficients + begin, end - begin);
            size_t slash_count = 0;
            for (size_t index = 0; index < token.size(); ++index) {
                const char byte = token[index];
                if (byte >= '0' && byte <= '9') continue;
                if (byte == '-' && index == 0 && token.size() > 1) continue;
                if (byte == '/' && index > 0 && index + 1 < token.size() && slash_count++ == 0) continue;
                return AXIOM_NATIVE_INVALID_ARGUMENT;
            }
            SymEngine::rational_class value;
            if (mpq_set_str(value.get_mpq_t(), token.c_str(), 10) != 0) return AXIOM_NATIVE_INVALID_ARGUMENT;
            if (mpz_sgn(mpq_denref(value.get_mpq_t())) == 0) return AXIOM_NATIVE_DOMAIN;
            mpq_canonicalize(value.get_mpq_t());
            values.emplace_back(std::move(value));
            if (values.size() > 65) return AXIOM_NATIVE_RESOURCE_LIMIT;
            begin = end + 1;
        }
        while (values.size() > 1 && values.back() == 0) values.pop_back();
        if ((values.size() - 1) * exponent > 64) return AXIOM_NATIVE_RESOURCE_LIMIT;
        // SymEngine's URatPoly pow helper is not defined for exponent zero.
        // Polynomial-ring exponentiation has unit result here, including the
        // zero polynomial. User-expression 0^0 remains rejected by Axiom's
        // original domain checks before it reaches this internal operation.
        if (exponent == 0) {
            auto *buffer = static_cast<char *>(std::malloc(2));
            if (!buffer) return AXIOM_NATIVE_ALLOCATION_FAILURE;
            buffer[0] = '1'; buffer[1] = '\0';
            *output = buffer; *output_length = 1;
            return AXIOM_NATIVE_SUCCESS;
        }
        if (exponent != 0) {
            // The highest and lowest nonzero coefficients of a power are exact
            // powers of those endpoints. Their reduced numerator/denominator
            // cannot cancel against other terms. Use a bit-length lower bound
            // to reject oversized exact results before exponentiation.
            auto oversized = [exponent](const SymEngine::rational_class &coefficient) {
                const auto q = coefficient.get_mpq_t();
                const size_t nbits = mpz_sizeinbase(mpq_numref(q), 2);
                const size_t dbits = mpz_sizeinbase(mpq_denref(q), 2);
                return (nbits > 1 && nbits - 1 > 399999 / exponent)
                    || (dbits > 1 && dbits - 1 > 399999 / exponent);
            };
            for (const auto &value : values) {
                if (value != 0) {
                    if (oversized(value)) return AXIOM_NATIVE_RESOURCE_LIMIT;
                    break;
                }
            }
            if (oversized(values.back())) return AXIOM_NATIVE_RESOURCE_LIMIT;
        }
        auto polynomial = SymEngine::URatPoly::from_vec(SymEngine::symbol("x"), values);
        auto result = SymEngine::pow_upoly(*polynomial, exponent);
        const size_t count = result->size() == 0 ? 1 : static_cast<size_t>(result->size());
        std::string text;
        for (size_t index = 0; index < count; ++index) {
            if (index) text += ';';
            const auto coefficient = result->get_coeff(static_cast<unsigned int>(index));
            const size_t size = mpz_sizeinbase(mpq_numref(coefficient.get_mpq_t()), 10)
                              + mpz_sizeinbase(mpq_denref(coefficient.get_mpq_t()), 10) + 4;
            if (size > 200004 || text.size() + size > 8000000) return AXIOM_NATIVE_RESOURCE_LIMIT;
            std::vector<char> decimal(size);
            mpq_get_str(decimal.data(), 10, coefficient.get_mpq_t());
            text += decimal.data();
        }
        auto *buffer = static_cast<char *>(std::malloc(text.size() + 1));
        if (!buffer) return AXIOM_NATIVE_ALLOCATION_FAILURE;
        std::memcpy(buffer, text.c_str(), text.size() + 1);
        *output_length = text.size();
        *output = buffer;
        return AXIOM_NATIVE_SUCCESS;
    } catch (const std::bad_alloc &) {
        return AXIOM_NATIVE_ALLOCATION_FAILURE;
    } catch (...) {
        return AXIOM_NATIVE_INTERNAL_FAILURE;
    }
}
}
