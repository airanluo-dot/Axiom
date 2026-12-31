#ifndef AXIOM_SCIENTIFIC_H
#define AXIOM_SCIENTIFIC_H
#include "AxiomNativeStatus.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

/* Real functions of rational inputs. ASCII -?[0-9]+(/[0-9]+)? with a positive
 * denominator, at most 200002 bytes each. The parameter is a logarithm base
 * for log, a nonzero integer degree of magnitude <= 100000 for root, and
 * a required rational multiple q for pi:sin, pi:cos, pi:tan, pi:sec, pi:csc,
 * pi:cot with argument q*pi + input in radians; ellipse_perimeter takes
 * the positive squared-axis sum as input and their positive product as parameter.
 * Other operations require an absent parameter.
 * degrees selects degrees for unprefixed circular functions only.
 * Internal geometric pi_sqrt evaluates pi*sqrt(input) for nonnegative input
 * as one ball; no intermediate square root or pi is rounded to binary64.
 * ellipse_perimeter evaluates 8*RG(0,smallSquaredAxis,largeSquaredAxis) as
 * one FLINT/Arb enclosure, with the exact discriminant proving real positive axes.
 *
 * FLINT/Arb balls are projected through two directed MPFR bounds. A result
 * is returned only on one finite nearest-even projection, at 128..32768 bits.
 * True zeros are distinguished from nonzero values underflowing to zero.
 * Failures clear the output and return the last attempted working precision.
 * The ordinary complex and arbitrary-decimal contracts remain separate. */
AxiomNativeStatus axiom_scientific_binary64(const char *operation,
    const char *input, size_t input_length, const char *parameter, size_t parameter_length,
    int32_t degrees, double *output, uint32_t *working_precision) AXIOM_NATIVE_NOEXCEPT;

#ifdef __cplusplus
}
#endif
#endif
