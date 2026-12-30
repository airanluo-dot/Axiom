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
 * sin/cos use a global derivative bound, including interior extrema. */
AxiomNativeStatus axiom_decimal_interval(const char *operation,
                                         const char *lower, size_t lower_length,
                                         const char *upper, size_t upper_length,
                                         uint32_t places, char **output_lower,
                                         char **output_upper)
    AXIOM_NATIVE_NOEXCEPT;
#ifdef __cplusplus
}
#endif
#endif
