#ifndef AXIOM_BIG_INTEGER_H
#define AXIOM_BIG_INTEGER_H

#include "AxiomNativeStatus.h"
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Immutable after construction. An owner must destroy its handle exactly once.
 * Concurrent read-only calls are supported. There is no mutable limb exposure.
 * Every result is a fresh handle; operands remain alive and unchanged.
 * Failed calls clear output pointers. Handles are not serializable: use decimal.
 *
 * Wrapper allocations report ALLOCATION_FAILURE. GMP's own default allocator
 * can abort on allocation failure; this API does not pretend to recover it or
 * replace GMP's process-global allocator. Callers must enforce work budgets. */
typedef struct AxiomBigInteger AxiomBigInteger;

const char *axiom_bigint_backend_version(void) AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_create_i64(int64_t value, AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
/* ASCII decimal, optional leading +/-, at least one digit, no whitespace/NUL.
 * The length is explicit and does not include a terminating NUL. */
AxiomNativeStatus axiom_bigint_create_decimal(const char *bytes, size_t length,
                                             AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
void axiom_bigint_destroy(AxiomBigInteger *value) AXIOM_NATIVE_NOEXCEPT;
/* Canonical decimal; caller frees *out with axiom_native_free. */
AxiomNativeStatus axiom_bigint_copy_decimal(const AxiomBigInteger *value,
                                           char **out, size_t *length)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_compare(const AxiomBigInteger *a,
                                      const AxiomBigInteger *b, int32_t *order)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_sign(const AxiomBigInteger *value, int32_t *sign)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_decimal_digits(const AxiomBigInteger *value,
                                             size_t *digits)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_add(const AxiomBigInteger *a,
                                  const AxiomBigInteger *b, AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_subtract(const AxiomBigInteger *a,
                                       const AxiomBigInteger *b,
                                       AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_multiply(const AxiomBigInteger *a,
                                       const AxiomBigInteger *b,
                                       AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_negate(const AxiomBigInteger *value,
                                     AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_absolute(const AxiomBigInteger *value,
                                       AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
/* Quotient rounds toward zero, remainder has the dividend's sign.
 * The two output addresses must be distinct. Zero divisor returns DOMAIN. */
AxiomNativeStatus axiom_bigint_divrem(const AxiomBigInteger *dividend,
                                     const AxiomBigInteger *divisor,
                                     AxiomBigInteger **quotient,
                                     AxiomBigInteger **remainder)
    AXIOM_NATIVE_NOEXCEPT;
AxiomNativeStatus axiom_bigint_gcd(const AxiomBigInteger *a,
                                  const AxiomBigInteger *b, AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
/* Exponent 0...100000; max_decimal_digits 1...100000. Never builds an
 * unbounded power and then checks the budget. 0^0 is 1, as in existing Axiom. */
AxiomNativeStatus axiom_bigint_power(const AxiomBigInteger *base,
                                    uint32_t exponent, size_t max_decimal_digits,
                                    AxiomBigInteger **out)
    AXIOM_NATIVE_NOEXCEPT;
/* Nonnegative floor square root and exact remainder. Negative returns DOMAIN. */
AxiomNativeStatus axiom_bigint_sqrtrem(const AxiomBigInteger *value,
                                      AxiomBigInteger **root,
                                      AxiomBigInteger **remainder)
    AXIOM_NATIVE_NOEXCEPT;
/* Nonnegative floor nth root and exact remainder. degree is 1...100000;
 * negative inputs return DOMAIN. Uses GMP rootrem, not a floating estimate. */
AxiomNativeStatus axiom_bigint_rootrem(const AxiomBigInteger *value,
                                      uint32_t degree, AxiomBigInteger **root,
                                      AxiomBigInteger **remainder)
    AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
