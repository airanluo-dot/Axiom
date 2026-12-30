#ifndef AXIOM_POLYNOMIAL_H
#define AXIOM_POLYNOMIAL_H
#include "AxiomNativeStatus.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
const char *axiom_polynomial_backend_version(void) AXIOM_NATIVE_NOEXCEPT;
/* Ascending scalar rational coefficients, separated by ';', e.g. '1/2;0;-3'.
 * This is a typed polynomial operation, not an alternate user-expression
 * parser. Exponent and result degree are at most 64. Returned coefficients
 * have the same encoding and are freed with axiom_native_free. */
AxiomNativeStatus axiom_polynomial_power(const char *coefficients, size_t length,
                                         uint32_t exponent, char **output,
                                         size_t *output_length)
    AXIOM_NATIVE_NOEXCEPT;
#ifdef __cplusplus
}
#endif
#endif
