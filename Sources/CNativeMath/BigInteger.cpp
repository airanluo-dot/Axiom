#include "AxiomBigInteger.h"
#include <gmp.h>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <memory>
#include <new>
#include <stdexcept>
#include <string>

struct AxiomBigInteger {
    mpz_t value;
    AxiomBigInteger() { mpz_init(value); }
    ~AxiomBigInteger() { mpz_clear(value); }
    AxiomBigInteger(const AxiomBigInteger &) = delete;
    AxiomBigInteger &operator=(const AxiomBigInteger &) = delete;
};

namespace {
template <class Body> AxiomNativeStatus guarded(Body &&body) noexcept
{
    try {
        return body();
    } catch (const std::bad_alloc &) {
        return AXIOM_NATIVE_ALLOCATION_FAILURE;
    } catch (const std::length_error &) {
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    } catch (...) {
        return AXIOM_NATIVE_INTERNAL_FAILURE;
    }
}

template <class Body>
AxiomNativeStatus unary(const AxiomBigInteger *value, AxiomBigInteger **out,
                         Body &&body) noexcept
{
    if (out) *out = nullptr;
    if (!value || !out) return AXIOM_NATIVE_INVALID_ARGUMENT;
    return guarded([&]() {
        auto result = std::make_unique<AxiomBigInteger>();
        body(result->value, value->value);
        *out = result.release();
        return AXIOM_NATIVE_SUCCESS;
    });
}

template <class Body>
AxiomNativeStatus binary(const AxiomBigInteger *a, const AxiomBigInteger *b,
                          AxiomBigInteger **out, Body &&body) noexcept
{
    if (out) *out = nullptr;
    if (!a || !b || !out) return AXIOM_NATIVE_INVALID_ARGUMENT;
    return guarded([&]() {
        auto result = std::make_unique<AxiomBigInteger>();
        body(result->value, a->value, b->value);
        *out = result.release();
        return AXIOM_NATIVE_SUCCESS;
    });
}
} // namespace

extern "C" {
const char *axiom_bigint_backend_version(void) noexcept { return gmp_version; }

AxiomNativeStatus axiom_bigint_create_i64(int64_t value,
                                         AxiomBigInteger **out) noexcept
{
    if (out) *out = nullptr;
    if (!out) return AXIOM_NATIVE_INVALID_ARGUMENT;
    return guarded([&]() {
        auto result = std::make_unique<AxiomBigInteger>();
        // Do not negate INT64_MIN or assume the platform's long is 64 bits.
        const uint64_t magnitude = value < 0
            ? static_cast<uint64_t>(-(value + 1)) + uint64_t(1)
            : static_cast<uint64_t>(value);
        mpz_import(result->value, 1, 1, sizeof(magnitude), 0, 0, &magnitude);
        if (value < 0) mpz_neg(result->value, result->value);
        *out = result.release();
        return AXIOM_NATIVE_SUCCESS;
    });
}

AxiomNativeStatus axiom_bigint_create_decimal(const char *bytes, size_t length,
                                             AxiomBigInteger **out) noexcept
{
    if (out) *out = nullptr;
    if (!bytes || !out || length == 0) return AXIOM_NATIVE_INVALID_ARGUMENT;
    size_t start = (bytes[0] == '+' || bytes[0] == '-') ? 1 : 0;
    if (start == length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    for (size_t i = start; i < length; ++i) {
        if (bytes[i] < '0' || bytes[i] > '9') return AXIOM_NATIVE_INVALID_ARGUMENT;
    }
    return guarded([&]() {
        auto result = std::make_unique<AxiomBigInteger>();
        const size_t skip = bytes[0] == '+' ? 1 : 0;
        const std::string decimal(bytes + skip, length - skip);
        if (mpz_set_str(result->value, decimal.c_str(), 10) != 0)
            return AXIOM_NATIVE_INVALID_ARGUMENT;
        *out = result.release();
        return AXIOM_NATIVE_SUCCESS;
    });
}

void axiom_bigint_destroy(AxiomBigInteger *value) noexcept { delete value; }

AxiomNativeStatus axiom_bigint_copy_decimal(const AxiomBigInteger *value,
                                           char **out, size_t *length) noexcept
{
    if (out) *out = nullptr;
    if (length) *length = 0;
    if (!value || !out || !length) return AXIOM_NATIVE_INVALID_ARGUMENT;
    return guarded([&]() {
        const size_t estimate = mpz_sizeinbase(value->value, 10);
        if (estimate > std::numeric_limits<size_t>::max() - 2)
            return AXIOM_NATIVE_RESOURCE_LIMIT;
        // GMP's base-10 estimate can be one digit too large. The sign and NUL
        // need at most two additional bytes; we supply our own paired buffer.
        auto *buffer = static_cast<char *>(std::malloc(estimate + 2));
        if (!buffer) return AXIOM_NATIVE_ALLOCATION_FAILURE;
        mpz_get_str(buffer, 10, value->value);
        *length = std::strlen(buffer);
        *out = buffer;
        return AXIOM_NATIVE_SUCCESS;
    });
}

AxiomNativeStatus axiom_bigint_compare(const AxiomBigInteger *a,
                                      const AxiomBigInteger *b,
                                      int32_t *order) noexcept
{
    if (order) *order = 0;
    if (!a || !b || !order) return AXIOM_NATIVE_INVALID_ARGUMENT;
    const int value = mpz_cmp(a->value, b->value);
    *order = value < 0 ? -1 : value > 0 ? 1 : 0;
    return AXIOM_NATIVE_SUCCESS;
}

AxiomNativeStatus axiom_bigint_sign(const AxiomBigInteger *value,
                                   int32_t *sign) noexcept
{
    if (sign) *sign = 0;
    if (!value || !sign) return AXIOM_NATIVE_INVALID_ARGUMENT;
    *sign = mpz_sgn(value->value);
    return AXIOM_NATIVE_SUCCESS;
}

AxiomNativeStatus axiom_bigint_decimal_digits(const AxiomBigInteger *value,
                                             size_t *digits) noexcept
{
    if (digits) *digits = 0;
    if (!value || !digits) return AXIOM_NATIVE_INVALID_ARGUMENT;
    char *decimal = nullptr;
    size_t length = 0;
    const auto status = axiom_bigint_copy_decimal(value, &decimal, &length);
    if (status != AXIOM_NATIVE_SUCCESS) return status;
    *digits = length - (decimal[0] == '-' ? 1 : 0);
    axiom_native_free(decimal);
    return AXIOM_NATIVE_SUCCESS;
}

AxiomNativeStatus axiom_bigint_add(const AxiomBigInteger *a,
                                  const AxiomBigInteger *b,
                                  AxiomBigInteger **out) noexcept
{
    return binary(a, b, out, mpz_add);
}

AxiomNativeStatus axiom_bigint_subtract(const AxiomBigInteger *a,
                                       const AxiomBigInteger *b,
                                       AxiomBigInteger **out) noexcept
{
    return binary(a, b, out, mpz_sub);
}

AxiomNativeStatus axiom_bigint_multiply(const AxiomBigInteger *a,
                                       const AxiomBigInteger *b,
                                       AxiomBigInteger **out) noexcept
{
    return binary(a, b, out, mpz_mul);
}

AxiomNativeStatus axiom_bigint_negate(const AxiomBigInteger *value,
                                     AxiomBigInteger **out) noexcept
{
    return unary(value, out, mpz_neg);
}

AxiomNativeStatus axiom_bigint_absolute(const AxiomBigInteger *value,
                                       AxiomBigInteger **out) noexcept
{
    return unary(value, out, mpz_abs);
}

AxiomNativeStatus axiom_bigint_divrem(const AxiomBigInteger *dividend,
                                     const AxiomBigInteger *divisor,
                                     AxiomBigInteger **quotient,
                                     AxiomBigInteger **remainder) noexcept
{
    if (quotient) *quotient = nullptr;
    if (remainder) *remainder = nullptr;
    if (!dividend || !divisor || !quotient || !remainder || quotient == remainder)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (mpz_sgn(divisor->value) == 0) return AXIOM_NATIVE_DOMAIN;
    return guarded([&]() {
        auto q = std::make_unique<AxiomBigInteger>();
        auto r = std::make_unique<AxiomBigInteger>();
        mpz_tdiv_qr(q->value, r->value, dividend->value, divisor->value);
        *quotient = q.release();
        *remainder = r.release();
        return AXIOM_NATIVE_SUCCESS;
    });
}

AxiomNativeStatus axiom_bigint_gcd(const AxiomBigInteger *a,
                                  const AxiomBigInteger *b,
                                  AxiomBigInteger **out) noexcept
{
    return binary(a, b, out, mpz_gcd);
}

AxiomNativeStatus axiom_bigint_power(const AxiomBigInteger *base,
                                    uint32_t exponent, size_t max_decimal_digits,
                                    AxiomBigInteger **out) noexcept
{
    if (out) *out = nullptr;
    if (!base || !out) return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (exponent > 100000 || max_decimal_digits == 0 || max_decimal_digits > 100000)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    // For |b|>=2, b^e has at least (bit_length(b)-1)*e+1 bits.
    // 10^D < 2^(4D). This integer-only lower bound rejects huge work first;
    // the exact decimal check below handles the remaining narrow interval.
    const size_t bits = mpz_sizeinbase(base->value, 2);
    if (exponent != 0 && bits > 1 &&
        bits - 1 > (4 * max_decimal_digits - 1) / exponent)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    return guarded([&]() {
        auto result = std::make_unique<AxiomBigInteger>();
        mpz_pow_ui(result->value, base->value, static_cast<unsigned long>(exponent));
        if (mpz_sizeinbase(result->value, 10) > max_decimal_digits) {
            size_t actual = 0;
            const auto status = axiom_bigint_decimal_digits(result.get(), &actual);
            if (status != AXIOM_NATIVE_SUCCESS) return status;
            if (actual > max_decimal_digits) return AXIOM_NATIVE_RESOURCE_LIMIT;
        }
        *out = result.release();
        return AXIOM_NATIVE_SUCCESS;
    });
}

AxiomNativeStatus axiom_bigint_sqrtrem(const AxiomBigInteger *value,
                                      AxiomBigInteger **root,
                                      AxiomBigInteger **remainder) noexcept
{
    if (root) *root = nullptr;
    if (remainder) *remainder = nullptr;
    if (!value || !root || !remainder || root == remainder)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (mpz_sgn(value->value) < 0) return AXIOM_NATIVE_DOMAIN;
    return guarded([&]() {
        auto r = std::make_unique<AxiomBigInteger>();
        auto rem = std::make_unique<AxiomBigInteger>();
        mpz_sqrtrem(r->value, rem->value, value->value);
        *root = r.release();
        *remainder = rem.release();
        return AXIOM_NATIVE_SUCCESS;
    });
}
AxiomNativeStatus axiom_bigint_rootrem(const AxiomBigInteger *value,
                                      uint32_t degree, AxiomBigInteger **root,
                                      AxiomBigInteger **remainder) noexcept
{
    if (root) *root = nullptr;
    if (remainder) *remainder = nullptr;
    if (!value || !root || !remainder || root == remainder)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (degree == 0 || mpz_sgn(value->value) < 0) return AXIOM_NATIVE_DOMAIN;
    if (degree > 100000 || mpz_sizeinbase(value->value, 10) > 100001)
        return AXIOM_NATIVE_RESOURCE_LIMIT;
    return guarded([&]() {
        auto r = std::make_unique<AxiomBigInteger>();
        auto rem = std::make_unique<AxiomBigInteger>();
        mpz_rootrem(r->value, rem->value, value->value, degree);
        *root = r.release();
        *remainder = rem.release();
        return AXIOM_NATIVE_SUCCESS;
    });
}
} // extern "C"
