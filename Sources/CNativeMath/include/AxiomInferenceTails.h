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
#ifdef __cplusplus
}
#endif
#endif
