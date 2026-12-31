#ifndef AXIOM_RATIONAL_PROJECTION_H
#define AXIOM_RATIONAL_PROJECTION_H
#include "AxiomNativeStatus.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* Evaluate identity, sqrt, log, log2, log10, asin, acos, acosh or atanh and round
 * the entire result to nearest-even binary64. sqrt requires n/d>=0; logs
 * require n/d>0; inverse functions retain their real domains. angle_degrees is
 * 0 or 1 and is only permitted for asin/acos; the degree conversion precedes
 * final projection. The denominator must be positive. Each integer permits
 * 100000 decimal digits plus an optional leading sign, retaining the ordinary
 * evaluator's magnitude budget. maximum_precision is a power of two in
 * 128...1048576; MPFR outward bounds double up to that explicit budget;
 * only matching final projections return success. Underflow signed zero and
 * overflow infinity are IEEE outputs; the Swift consumer owns its range policy.
 * No global precision/exponent/rounding state changes; flags are restored.
 * Failure clears *output and reports the last attempted working precision.
 * The separate 4096-byte axiom_rational_binary64 ABI is unchanged. */
AxiomNativeStatus axiom_rational_project_binary64(const char *operation,
    const char *numerator, size_t numerator_length,
    const char *denominator, size_t denominator_length,
    int32_t angle_degrees, uint32_t maximum_precision,
    double *output, uint32_t *working_precision) AXIOM_NATIVE_NOEXCEPT;
#ifdef __cplusplus
}
#endif
#endif
