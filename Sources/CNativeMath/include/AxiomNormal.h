#ifndef AXIOM_NORMAL_H
#define AXIOM_NORMAL_H
#include "AxiomNativeStatus.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

const char *axiom_normal_probability_backend_version(void) AXIOM_NATIVE_NOEXCEPT;
const char *axiom_normal_quantile_backend_version(void) AXIOM_NATIVE_NOEXCEPT;

/* Normal CDF or strict survival probability at the exact binary64 x, mean and
 * positive standard_deviation. upper_tail is 0 (CDF) or 1 (survival), and
 * multiplier is 1 or 2. The multiplier is applied BEFORE the final rounding;
 * the returned scaled probability is in [0,multiplier]. All inputs are finite.
 * MPFR erfc is evaluated on outward argument bounds, at 128...4096 bits. Only
 * two bounds with the same nearest-even binary64 projection produce success.
 * Genuine binary64 underflow returns positive zero. No global precision,
 * exponent range, rounding mode, or allocation policy is changed; MPFR flags
 * are restored. Failed calls clear output and report the last working bits. */
AxiomNativeStatus axiom_normal_probability_binary64(double x, double mean,
    double standard_deviation, int32_t upper_tail, uint32_t multiplier,
    double *output, uint32_t *working_precision) AXIOM_NATIVE_NOEXCEPT;

/* Normal mass between finite binary64 bounds. Reject nonfinite inputs and
 * nonpositive deviation with INVALID_ARGUMENT, reversed bounds with DOMAIN.
 * Equal bounds return positive zero with working_precision = 0. Otherwise,
 * subtract directed MPFR probability bounds BEFORE projecting to binary64,
 * using 128...4096 bits. Unresolved rounding returns INDETERMINATE. The same
 * output clearing and MPFR flag preservation as the scalar CDF apply. */
AxiomNativeStatus axiom_normal_interval_binary64(double lower, double upper,
    double mean, double standard_deviation, double *output,
    uint32_t *working_precision) AXIOM_NATIVE_NOEXCEPT;

/* Normal quantile for 0 < probability < 1 and finite mean/positive deviation.
 * Uses the existing FLINT/Arb erfcinv ball function on the small probability
 * side; no rounded CDF is inverted and no new inverse-function approximation
 * is implemented here. The mean/deviation affine map is applied to that ball
 * BEFORE binary64 projection, including cancellation and extreme scales.
 * Precision is explicitly bounded at 128...4096 bits. Two outward MPFR bounds
 * must round to the same binary64 value. Signed underflow zero or overflow
 * infinity is returned when required by IEEE rounding; the caller owns its
 * finite-range policy. At probability 1/2 the mean's signed zero is retained.
 * Endpoint probabilities return DOMAIN. Invalid/nonfinite inputs return
 * INVALID_ARGUMENT. Unresolved rounding returns INDETERMINATE. All failed
 * calls clear output and report the last working precision. */
AxiomNativeStatus axiom_normal_quantile_binary64(double probability, double mean,
    double standard_deviation, double *output, uint32_t *working_precision)
    AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
