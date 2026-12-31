#ifndef AXIOM_INFERENCE_TAILS_H
#define AXIOM_INFERENCE_TAILS_H
#include "AxiomNativeStatus.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* family 1: Student t, 2: chi-square. side 0: left, 1: right,
 * 2: two-sided Student t. The combined two-sided probability is evaluated
 * before binary64 rounding. Degrees must be finite and >= 1; chi-square
 * degrees are bounded to 1024, Student t to 2^64. Finite statistic, nonnegative for chi-square.
 * FLINT/Arb balls and outward MPFR bounds use 128..4096 bits. A proved
 * underflow is +0. Invalid inputs and unresolved bounds clear the output. */
AxiomNativeStatus axiom_inference_probability_binary64(int32_t family, double statistic,
    double degrees, int32_t side, double *output, uint32_t *working_precision)
    AXIOM_NATIVE_NOEXCEPT;

/* Direct quantiles of Student t and chi-square with one or two degrees.
 * The location and positive scale are applied to Student t before projection.
 * Chi-square uses location=0 and scale=1. Accepts only interior probabilities.
 * IEEE underflow and overflow are returned for the caller's range policy. */
AxiomNativeStatus axiom_inference_special_quantile(int32_t family, double probability,
    double degrees, double location, double scale, double *output, uint32_t *working_precision)
    AXIOM_NATIVE_NOEXCEPT;

/* Compare an exact midpoint (first+second)/2 against a real quantile without
 * rounding either the CDF or the midpoint. Returns -1,0,+1 in order; a zero
 * order on success requires exact equality. The caller controls bisection,
 * cancellation and nearest-even selection. Student df <= 2^64, chi df <= 1024. */
AxiomNativeStatus axiom_inference_quantile_order(int32_t family, double probability,
    double degrees, double location, double scale, double first, double second,
    int32_t *order, uint32_t *working_precision) AXIOM_NATIVE_NOEXCEPT;


/* Student t finite interval probability with location and positive scale.
 * Every finite positive degree is accepted. Original binary64 endpoints,
 * location and scale are carried through Arb before one final projection;
 * neither endpoint probability is rounded first. Infinities belong to the
 * caller's existing endpoint policy. Empty intervals return +0 after validation.
 * At most six precision stages (128..4096 bits), using the installed FLINT/Arb
 * regularized beta function. Only identical nearest binary64 bounds succeed;
 * an unresolved enclosure reports INDETERMINATE, with the last working precision.
 * All failures clear output; no process-wide MPFR settings are changed. */
AxiomNativeStatus axiom_student_interval_binary64(double lower, double upper,
    double degrees, double location, double scale,
    double *output, uint32_t *working_precision) AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
