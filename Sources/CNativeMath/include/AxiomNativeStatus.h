#ifndef AXIOM_NATIVE_STATUS_H
#define AXIOM_NATIVE_STATUS_H

#include <stddef.h>

#ifdef __cplusplus
#define AXIOM_NATIVE_NOEXCEPT noexcept
extern "C" {
#else
#define AXIOM_NATIVE_NOEXCEPT
#endif

/* Stable C ABI values. Do not reorder or reuse an existing numeric value. */
typedef enum AxiomNativeStatus {
    AXIOM_NATIVE_SUCCESS = 0,
    AXIOM_NATIVE_INVALID_ARGUMENT = 1,
    AXIOM_NATIVE_DOMAIN = 2,
    AXIOM_NATIVE_RESOURCE_LIMIT = 3,
    AXIOM_NATIVE_NON_CONVERGENCE = 4,
    AXIOM_NATIVE_ALLOCATION_FAILURE = 5,
    AXIOM_NATIVE_INTERNAL_FAILURE = 6,
    AXIOM_NATIVE_UNSUPPORTED = 7,
    AXIOM_NATIVE_INDETERMINATE = 8
} AxiomNativeStatus;

/* Frees only buffers explicitly documented as owned Axiom native outputs.
 * It is safe to pass NULL. Never pass an opaque arithmetic handle here. */
void axiom_native_free(void *buffer) AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
