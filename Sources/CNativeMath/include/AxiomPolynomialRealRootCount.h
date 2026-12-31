#ifndef AXIOM_POLYNOMIAL_REAL_ROOT_COUNT_H
#define AXIOM_POLYNOMIAL_REAL_ROOT_COUNT_H
#include "AxiomNativeStatus.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Ascending integer coefficients separated by ';', degree at most four.
 * The polynomial must be nonzero and squarefree; this precondition is checked
 * using FLINT before its exact Sturm real-root count is called. Constants have
 * zero roots. Input is at most 32768 bytes, each integer at most 8192 bits and
 * aggregate coefficient size at most 32768 bits. On failure *root_count is -1.
 * This does not approximate, isolate or construct any root. */
AxiomNativeStatus axiom_polynomial_real_root_count(const char *coefficients,
    size_t length, int32_t *root_count) AXIOM_NATIVE_NOEXCEPT;
#ifdef __cplusplus
}
#endif
#endif
