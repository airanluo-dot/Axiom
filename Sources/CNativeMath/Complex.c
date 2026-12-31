#include "AxiomComplex.h"
#include <complex.h>
#include <float.h>
#include <math.h>
#include <string.h>

/* C specifies the representation/order as two consecutive real components.
 * Constructing x + I*y would lose some signed zeros on branch cuts. */
static double complex make_complex(double real, double imaginary)
{
    const double components[2] = {real, imaginary};
    double complex value;
    _Static_assert(sizeof(value) == sizeof(components), "C complex representation");
    memcpy(&value, components, sizeof(value));
    return value;
}

static int finite_complex(double complex value)
{
    return isfinite(creal(value)) && isfinite(cimag(value));
}

static int zero_complex(double complex value)
{
    return creal(value) == 0 && cimag(value) == 0;
}

/* Some platform ctanh implementations return a zero imaginary component
 * once the real part rounds to +/-1, although the imaginary part can remain
 * representable for hundreds of further binary exponents. For |x| > 20 use
 * the exact exponentially scaled identity, with d = exp(-|x|):
 *   Re = sign(x) (1-d^4)/(1+d^4+2*d^2*cos(2*y))
 *   Im = 4*d^2*sin(y)*cos(y)/(1+d^4+2*d^2*cos(2*y)).
 * Separate sin/cos calls avoid overflowing 2*y; multiplying by d twice avoids
 * underflowing d^2 before the numerator's factor of up to two is applied.
 * All real transcendental operations still use the platform math runtime.
 * The ordinary range, branch poles and signed zero at the origin use ctanh.
 */
static double complex scaled_tanh(double complex value)
{
    const double x = creal(value), y = cimag(value);
    if (fabs(x) <= 20) return ctanh(value);
    const double sine = sin(y), cosine = cos(y), decay = exp(-fabs(x));
    const double squared_decay = decay * decay;
    const double fourth_decay = squared_decay * squared_decay;
    const double denominator = 1.0 + fourth_decay
        + (2.0 * squared_decay) * (cosine * cosine - sine * sine);
    const double real = copysign((1.0 - fourth_decay) / denominator, x);
    const double imaginary = ((4.0 * sine * cosine * decay) * decay) / denominator;
    return make_complex(real, imaginary);
}

/* Reduce a large finite argument before entering the platform inverse:
 *   atanh(z) = atanh(1/z) + sign(Im z) * i*pi/2, |z| > 1.
 * This is an exact principal-branch identity, not an asymptotic truncation.
 * It prevents the large-argument catanh path from discarding Re(1/z), and
 * keeps the small-argument, log1p-style path in the mature native runtime.
 * Signed imaginary zero chooses the correct side of the real-axis cut.
 */
static double complex scaled_atanh(double complex value)
{
    if (fmax(fabs(creal(value)), fabs(cimag(value))) < 0x1p28)
        return catanh(value);
    const double half_pi = 0x1.921fb54442d18p+0;
    const double complex reduced = catanh(1.0 / value);
    return make_complex(creal(reduced),
                        cimag(reduced) + copysign(half_pi, cimag(value)));
}

/* The standard library has no sech/csch entry points. Use its cosh/sinh and
 * complex division in the ordinary range. Beyond |Re z| > 20 factor out the
 * growing exponential, so even subnormal representable reciprocals survive.
 * With w = exp(-i*y), 2*exp(-x)*w/(1 +/- exp(-2*x)*w*w) is the exact identity.
 * Split the final real exponential into halves: exp(-x) itself may round to
 * zero while 2*exp(-x)*w still has representable components. No angle doubling
 * occurs, so finite very large imaginary arguments stay finite as inputs to
 * the mature runtime's argument reduction. */
static double complex reciprocal_hyperbolic(double complex value, int sine)
{
    const double original_real = creal(value);
    if (fabs(original_real) <= 20)
        return 1.0 / (sine ? csinh(value) : ccosh(value));

    const double sign = signbit(original_real) ? -1.0 : 1.0;
    const double x = fabs(original_real), y = sign * cimag(value);
    const double complex phase = cexp(make_complex(0, -y));
    const double decay = exp(-x), half_decay = exp(-0.5 * x);
    const double complex correction = (decay * decay) * (phase * phase);
    const double complex denominator = sine ? 1.0 - correction : 1.0 + correction;
    const double complex ratio = phase / denominator;
    const double multiplier = sine ? sign : 1.0;
    return make_complex(multiplier * ((2.0 * creal(ratio) * half_decay) * half_decay),
                        multiplier * ((2.0 * cimag(ratio) * half_decay) * half_decay));
}

/* Only entered when 1/z overflows for a nonzero subnormal z. In this region
 * the relative corrections to log(2/z) for acosh and the corresponding asinh
 * branch are O(|z|^2) < 2^-2040, far below binary64 rounding. The runtime clog
 * computes log magnitude without narrowing the unrepresentable reciprocal.
 * acoth uses the exact branch identity atanh(1/z) = atanh(z) +/- i*pi/2.
 * Ordinary inputs, including all nearby finite branch endpoints, use the
 * platform inverse function directly instead of an algebraic replacement. */
static double complex inverse_overflowing_reciprocal(AxiomComplexFunction operation,
                                                    double complex value)
{
    const double log_two = 0x1.62e42fefa39efp-1;
    const double half_pi = 0x1.921fb54442d18p+0;
    const double complex logarithm = clog(value);
    if (operation == AXIOM_COMPLEX_ASECH)
        return make_complex(log_two - creal(logarithm), -cimag(logarithm));
    if (operation == AXIOM_COMPLEX_ACSCH) {
        const double sign = signbit(creal(value)) ? -1.0 : 1.0;
        const double angle = carg(make_complex(sign * creal(value), sign * cimag(value)));
        return make_complex(sign * (log_two - creal(logarithm)), -sign * angle);
    }
    const double complex small = catanh(value);
    return make_complex(creal(small), cimag(small) - copysign(half_pi, cimag(value)));
}

const char *axiom_complex_backend(void)
{
#if defined(__APPLE__)
    return "Darwin libSystem C99 complex";
#elif defined(__GLIBC__)
    return "glibc libm C99 complex";
#else
    return "platform C99 complex";
#endif
}

AxiomNativeStatus axiom_complex_hyperbolic(AxiomComplexFunction operation,
    double real, double imaginary, double *out_real, double *out_imaginary)
{
    if (out_real) *out_real = 0;
    if (out_imaginary) *out_imaginary = 0;
    if (!out_real || !out_imaginary || out_real == out_imaginary)
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (!isfinite(real) || !isfinite(imaginary)) return AXIOM_NATIVE_DOMAIN;
    const double complex value = make_complex(real, imaginary);
    double complex result;
    switch (operation) {
    case AXIOM_COMPLEX_SINH: result = csinh(value); break;
    case AXIOM_COMPLEX_COSH: result = ccosh(value); break;
    case AXIOM_COMPLEX_TANH: result = scaled_tanh(value); break;
    case AXIOM_COMPLEX_SECH: result = reciprocal_hyperbolic(value, 0); break;
    case AXIOM_COMPLEX_CSCH:
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        result = reciprocal_hyperbolic(value, 1); break;
    case AXIOM_COMPLEX_COTH:
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        result = 1.0 / scaled_tanh(value); break;
    case AXIOM_COMPLEX_ASINH: result = casinh(value); break;
    case AXIOM_COMPLEX_ACOSH: result = cacosh(value); break;
    case AXIOM_COMPLEX_ATANH:
        if (fabs(real) == 1 && imaginary == 0) return AXIOM_NATIVE_DOMAIN;
        result = scaled_atanh(value); break;
    case AXIOM_COMPLEX_ASECH:
    case AXIOM_COMPLEX_ACSCH:
    case AXIOM_COMPLEX_ACOTH: {
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        if (operation == AXIOM_COMPLEX_ACOTH && fabs(real) == 1 && imaginary == 0)
            return AXIOM_NATIVE_DOMAIN;
        const double complex reciprocal = 1.0 / value;
        if (!finite_complex(reciprocal)) {
            if (fmax(fabs(real), fabs(imaginary)) >= DBL_MIN)
                return AXIOM_NATIVE_RESOURCE_LIMIT;
            result = inverse_overflowing_reciprocal(operation, value);
        } else {
            result = operation == AXIOM_COMPLEX_ASECH ? cacosh(reciprocal)
                   : operation == AXIOM_COMPLEX_ACSCH ? casinh(reciprocal)
                   : scaled_atanh(reciprocal);
        }
        break;
    }
    default: return AXIOM_NATIVE_UNSUPPORTED;
    }
    if (!finite_complex(result)) return AXIOM_NATIVE_RESOURCE_LIMIT;
    if ((operation == AXIOM_COMPLEX_SECH || operation == AXIOM_COMPLEX_CSCH)
        && zero_complex(result)) return AXIOM_NATIVE_RESOURCE_LIMIT;
    *out_real = creal(result);
    *out_imaginary = cimag(result);
    return AXIOM_NATIVE_SUCCESS;
}
