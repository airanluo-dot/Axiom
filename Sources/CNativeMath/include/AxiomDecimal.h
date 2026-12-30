#ifndef AXIOM_DECIMAL_H
#define AXIOM_DECIMAL_H
#include "AxiomNativeStatus.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
const char *axiom_decimal_backend_version(void) AXIOM_NATIVE_NOEXCEPT;
int32_t axiom_decimal_backend_thread_safe(void) AXIOM_NATIVE_NOEXCEPT;
/* Evaluate an elementary function of input / 10^places using MPFR. The result
 * is an owned decimal integer rounded to the same fixed-point scale, with
 * midpoint ties away from zero to preserve Axiom's decimal convention.
 * Operations: sqrt, exp, log, atan, sin, cos and pi (input ignored for pi).
 * All MPFR values have explicit per-call precision; no process-global default
 * precision, exponent range or allocation callback is changed.
 * places is 1...12000, input length is at most 100000 bytes. Output is freed
 * with axiom_native_free; all unsuccessful calls clear the output fields. */
AxiomNativeStatus axiom_decimal_elementary(const char *operation,
                                            const char *input, size_t input_length,
                                            uint32_t places, char **output,
                                            size_t *output_length)
    AXIOM_NATIVE_NOEXCEPT;
/* Outward-rounded enclosure for a real input interval. Endpoints and outputs
 * use the same decimal fixed-point scale. An interval straddling a domain
 * boundary returns INDETERMINATE; an entirely invalid interval returns DOMAIN.
 * Operations: sqrt, exp, log, atan, asin, acos, sin, cos, sinh, cosh, tanh,
 * sech, csch, coth, asinh, acosh, atanh and pi. acosh includes 1; atanh
 * excludes both -1 and 1. csch/coth exclude zero; sech includes its maximum.
 * sin/cos use a global derivative bound, including interior extrema. */
AxiomNativeStatus axiom_decimal_interval(const char *operation,
                                         const char *lower, size_t lower_length,
                                         const char *upper, size_t upper_length,
                                         uint32_t places, char **output_lower,
                                         char **output_upper)
    AXIOM_NATIVE_NOEXCEPT;
/* Outward-rounded real nth root, using MPFR rootn_ui. degree is 1...100000.
 * Odd roots include negative arguments; even roots require nonnegative ones.
 * Endpoints, resource limits, ownership and boundary statuses match interval. */
AxiomNativeStatus axiom_decimal_root_interval(uint32_t degree,
                                              const char *lower, size_t lower_length,
                                              const char *upper, size_t upper_length,
                                              uint32_t places, char **output_lower,
                                              char **output_upper)
    AXIOM_NATIVE_NOEXCEPT;
/* Convert an exact rational, or its nonnegative square root, to IEEE binary64
 * round-to-nearest-even. Agreement of two outward MPFR bounds certifies the
 * result, including subnormals, signed underflow zero and overflow infinity.
 * The caller decides whether a nonzero value outside the finite/nonzero range
 * can be represented by its application contract. The denominator is positive.
 * Each input has at most 4096 bytes; precision is bounded by 32768 bits.
 * Unresolved rounding returns INDETERMINATE. Failed calls clear *output.
 * Per-call precision only; MPFR flags are restored and exponent bounds unchanged. */
AxiomNativeStatus axiom_rational_binary64(const char *numerator, size_t numerator_length,
                                         const char *denominator, size_t denominator_length,
                                         int32_t square_root, double *output)
    AXIOM_NATIVE_NOEXCEPT;
#ifdef __cplusplus
}
#endif
#endif
