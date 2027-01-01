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

/* Only the leaf transcendental provider varies. Axiom's domain checks,
 * overflow reductions, inverse branches and scalar C ABI remain shared.
 * UCRT loses components and cut signs in several complex functions even
 * before Swift sees the values. MPC uses exact binary64 inputs and a wide
 * exponent range. Narrow the components independently, including signed
 * zeros and subnormals, without going through display strings. */
#if defined(AXIOM_USE_MPC)
#include <mpc.h>
typedef int (*MPCUnary)(mpc_ptr, mpc_srcptr, mpc_rnd_t);

static double complex mpc_component_result(MPCUnary operation, double complex value)
{
    mpc_t input, output;
    mpc_init2(input, DBL_MANT_DIG);
    mpc_init2(output, 160);
    mpc_set_d_d(input, creal(value), cimag(value), MPC_RNDNN);
    if (operation) operation(output, input, MPC_RNDNN);
    else mpc_ui_div(output, 1, input, MPC_RNDNN);
    const double real = mpfr_get_d(mpc_realref(output), MPFR_RNDN);
    const double imaginary = mpfr_get_d(mpc_imagref(output), MPFR_RNDN);
    mpc_clear(output);
    mpc_clear(input);
    return make_complex(real, imaginary);
}
#define AXIOM_UNARY(name, value) mpc_component_result(mpc_##name, (value))
#else
#define AXIOM_UNARY(name, value) c##name(value)
#endif

static int finite_complex(double complex value)
{
    return isfinite(creal(value)) && isfinite(cimag(value));
}

static int zero_complex(double complex value)
{
    return creal(value) == 0 && cimag(value) == 0;
}

/* The scalar numerator's implicit +0 imaginary component can change the sign
 * of an axis zero in generic C complex division. On the axes, the exact
 * reciprocal has Re = sign(Re z)*0 and Im = -sign(Im z)*0 as applicable.
 * Preserve those limits explicitly before using the general native quotient. */
static double complex reciprocal_complex(double complex value)
{
    if (cimag(value) == 0)
        return make_complex(1.0 / creal(value), -cimag(value));
    if (creal(value) == 0)
        return make_complex(creal(value), -1.0 / cimag(value));
#if defined(AXIOM_USE_MPC)
    return mpc_component_result(NULL, value);
#else
    return 1.0 / value;
#endif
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
    if (fabs(x) <= 20) return AXIOM_UNARY(tanh, value);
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
        return AXIOM_UNARY(atanh, value);
    const double half_pi = 0x1.921fb54442d18p+0;
    const double complex reduced = AXIOM_UNARY(atanh, reciprocal_complex(value));
    return make_complex(creal(reduced),
                        cimag(reduced) + copysign(half_pi, cimag(value)));
}

/* Error-free TwoSum (under the ordinary IEEE round-to-nearest contract).
 * It retains the rounding error of a+b without requiring a wider C type. */
static void two_sum(double a, double b, double *sum, double *error)
{
    *sum = a + b;
    const double virtual_b = *sum - a;
    *error = (a - (*sum - virtual_b)) + (b - virtual_b);
}

/* log(hypot(x,y)) can lose the entire small real part when the rounded norm
 * is one. In the bounded near-unit region, use 1/2*log1p(x*x+y*y-1).
 * FMA recovers each squared-product error; a fixed five-term expansion keeps
 * those errors through cancellation with one. This is the same logarithmic
 * identity for all inputs in the region, not an expected-value correction.
 * The platform clog imaginary part retains its principal branch/signed zero.
 */
static double complex near_unit_logarithm(double complex value, double divisor)
{
    const double complex logarithm = AXIOM_UNARY(log, value);
    const double complex ordinary = make_complex(creal(logarithm) / divisor,
                                                 cimag(logarithm) / divisor);
    const double x = fabs(creal(value)), y = fabs(cimag(value));
    const double largest = fmax(x, y), smallest = fmin(x, y);
    if (largest < 0.5 || largest > 2.0) return ordinary;
    const double xx = x * x, yy = y * y, sum = xx + yy;
    if (sum < 0.5 || sum > 2.0) return ordinary;

    /* If an axis component is exactly one and the other square is subnormal,
     * forming the square and then halving can round a nonzero result twice
     * into zero. Here log1p(b*b)/2 rounds as b*b/2: higher terms are below
     * binary64 range. Scale b first, before the one rounded multiplication. */
    if (largest == 1.0 && smallest < 0x1p-511)
        return make_complex(((0.5 / divisor) * smallest) * smallest,
                            cimag(ordinary));

    const double terms[5] = {fma(x, x, -xx), xx, fma(y, y, -yy), yy, -1.0};
    double expansion[5] = {0};
    int length = 0;
    for (int term = 0; term < 5; ++term) {
        double accumulator = terms[term];
        int next = 0;
        for (int index = 0; index < length; ++index) {
            double high, low;
            two_sum(accumulator, expansion[index], &high, &low);
            if (low != 0) expansion[next++] = low;
            accumulator = high;
        }
        expansion[next++] = accumulator;
        length = next;
    }
    double residual = 0;
    for (int index = 0; index < length; ++index) residual += expansion[index];
    return make_complex((0.5 * log1p(residual)) / divisor, cimag(ordinary));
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
        return reciprocal_complex(sine ? AXIOM_UNARY(sinh, value) : AXIOM_UNARY(cosh, value));

    const double sign = signbit(original_real) ? -1.0 : 1.0;
    const double x = fabs(original_real), y = sign * cimag(value);
    const double complex phase = AXIOM_UNARY(exp, make_complex(0, -y));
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
    const double complex logarithm = AXIOM_UNARY(log, value);
    if (operation == AXIOM_COMPLEX_ASECH)
        return make_complex(log_two - creal(logarithm), -cimag(logarithm));
    if (operation == AXIOM_COMPLEX_ACSCH) {
        const double sign = signbit(creal(value)) ? -1.0 : 1.0;
        const double angle = carg(make_complex(sign * creal(value), sign * cimag(value)));
        return make_complex(sign * (log_two - creal(logarithm)), -sign * angle);
    }
    const double complex small = AXIOM_UNARY(atanh, value);
    return make_complex(creal(small), cimag(small) - copysign(half_pi, cimag(value)));
}

const char *axiom_complex_backend(void)
{
#if defined(AXIOM_USE_MPC)
    return "GNU MPC " MPC_VERSION_STRING " with MPFR, C99 complex representation";
#elif defined(__APPLE__)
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
    case AXIOM_COMPLEX_SINH: result = AXIOM_UNARY(sinh, value); break;
    case AXIOM_COMPLEX_COSH: result = AXIOM_UNARY(cosh, value); break;
    case AXIOM_COMPLEX_TANH: result = scaled_tanh(value); break;
    case AXIOM_COMPLEX_SECH: result = reciprocal_hyperbolic(value, 0); break;
    case AXIOM_COMPLEX_CSCH:
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        result = reciprocal_hyperbolic(value, 1); break;
    case AXIOM_COMPLEX_COTH:
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        result = reciprocal_complex(scaled_tanh(value)); break;
    case AXIOM_COMPLEX_ASINH: result = AXIOM_UNARY(asinh, value); break;
    case AXIOM_COMPLEX_ACOSH: result = AXIOM_UNARY(acosh, value); break;
    case AXIOM_COMPLEX_ATANH:
        if (fabs(real) == 1 && imaginary == 0) return AXIOM_NATIVE_DOMAIN;
        result = scaled_atanh(value); break;
    case AXIOM_COMPLEX_ASECH:
    case AXIOM_COMPLEX_ACSCH:
    case AXIOM_COMPLEX_ACOTH: {
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        if (operation == AXIOM_COMPLEX_ACOTH && fabs(real) == 1 && imaginary == 0)
            return AXIOM_NATIVE_DOMAIN;
        const double complex reciprocal = reciprocal_complex(value);
        if (!finite_complex(reciprocal)) {
            if (fmax(fabs(real), fabs(imaginary)) >= DBL_MIN)
                return AXIOM_NATIVE_RESOURCE_LIMIT;
            result = inverse_overflowing_reciprocal(operation, value);
        } else {
            result = operation == AXIOM_COMPLEX_ASECH ? AXIOM_UNARY(acosh, reciprocal)
                   : operation == AXIOM_COMPLEX_ACSCH ? AXIOM_UNARY(asinh, reciprocal)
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

/* The reciprocal inverse functions have no C99 entry points. Their ordinary
 * range uses the platform inverse directly. Reuse the already bounded
 * subnormal reciprocal adapter only when forming 1/z would overflow. */
static double complex inverse_circular_reciprocal(AxiomComplexElementaryFunction operation,
                                                 double complex value)
{
    const double complex reciprocal = reciprocal_complex(value);
    if (finite_complex(reciprocal))
        return operation == AXIOM_COMPLEX_ELEMENTARY_ASEC ? AXIOM_UNARY(acos, reciprocal)
                                                        : AXIOM_UNARY(asin, reciprocal);
    if (fmax(fabs(creal(value)), fabs(cimag(value))) >= DBL_MIN)
        return make_complex(NAN, NAN);
    if (operation == AXIOM_COMPLEX_ELEMENTARY_ASEC) {
        const double complex result = inverse_overflowing_reciprocal(AXIOM_COMPLEX_ASECH, value);
        /* acos(w) = +/- i acosh(w), selected by the original side of 1/z. */
        return signbit(cimag(value)) ? make_complex(cimag(result), -creal(result))
                                    : make_complex(-cimag(result), creal(result));
    }
    /* asin(1/z) = -i asinh(i/z) = -i acsch(-i*z). */
    const double complex rotated = make_complex(cimag(value), -creal(value));
    const double complex result = inverse_overflowing_reciprocal(AXIOM_COMPLEX_ACSCH, rotated);
    return make_complex(cimag(result), -creal(result));
}

static double complex scaled_tan(double complex value)
{
    if (fabs(cimag(value)) <= 20) return AXIOM_UNARY(tan, value);
    /* tan(z) = -i*tanh(i*z), using the same range repair as the hyperbolic path. */
    const double complex rotated = scaled_tanh(make_complex(-cimag(value), creal(value)));
    return make_complex(cimag(rotated), -creal(rotated));
}

static double complex scaled_atan(double complex value)
{
    if (fmax(fabs(creal(value)), fabs(cimag(value))) < 0x1p28) return AXIOM_UNARY(atan, value);
    /* atan(z) = -i*atanh(i*z); signed real zero selects the cut's side. */
    const double complex rotated = scaled_atanh(make_complex(-cimag(value), creal(value)));
    return make_complex(cimag(rotated), -creal(rotated));
}

static double complex inverse_cotangent(double complex value)
{
    const double pi = 0x1.921fb54442d18p+1, half_pi = 0x1.921fb54442d18p+0;
    if (zero_complex(value)) return make_complex(half_pi, -cimag(value));
    const double complex reciprocal = reciprocal_complex(value);
    if (!finite_complex(reciprocal)) {
        if (fmax(fabs(creal(value)), fabs(cimag(value))) >= DBL_MIN)
            return make_complex(NAN, NAN);
        const double complex small = scaled_atan(value);
        return make_complex(half_pi - creal(small), -cimag(small));
    }
    const double complex result = scaled_atan(reciprocal);
    /* Subtracting atan(z) from pi/2 would erase representable 1/z at large
     * |z|. This is the same analytic branch, with a pi offset on the left. */
    return make_complex(signbit(creal(value)) ? pi + creal(result) : creal(result),
                        cimag(result));
}

AxiomNativeStatus axiom_complex_elementary(AxiomComplexElementaryFunction operation,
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
    case AXIOM_COMPLEX_ELEMENTARY_SIN: result = AXIOM_UNARY(sin, value); break;
    case AXIOM_COMPLEX_ELEMENTARY_COS: result = AXIOM_UNARY(cos, value); break;
    case AXIOM_COMPLEX_ELEMENTARY_TAN: result = scaled_tan(value); break;
    case AXIOM_COMPLEX_ELEMENTARY_SEC:
        result = reciprocal_hyperbolic(make_complex(-imaginary, real), 0); break;
    case AXIOM_COMPLEX_ELEMENTARY_CSC: {
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        const double complex rotated = reciprocal_hyperbolic(make_complex(-imaginary, real), 1);
        result = make_complex(-cimag(rotated), creal(rotated)); break;
    }
    case AXIOM_COMPLEX_ELEMENTARY_COT:
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        result = reciprocal_complex(scaled_tan(value)); break;
    case AXIOM_COMPLEX_ELEMENTARY_ASIN: result = AXIOM_UNARY(asin, value); break;
    case AXIOM_COMPLEX_ELEMENTARY_ACOS: result = AXIOM_UNARY(acos, value); break;
    case AXIOM_COMPLEX_ELEMENTARY_ATAN:
        if (real == 0 && fabs(imaginary) == 1) return AXIOM_NATIVE_DOMAIN;
        result = scaled_atan(value); break;
    case AXIOM_COMPLEX_ELEMENTARY_ASEC:
    case AXIOM_COMPLEX_ELEMENTARY_ACSC:
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        result = inverse_circular_reciprocal(operation, value); break;
    case AXIOM_COMPLEX_ELEMENTARY_ACOT:
        if (real == 0 && fabs(imaginary) == 1) return AXIOM_NATIVE_DOMAIN;
        result = inverse_cotangent(value); break;
    case AXIOM_COMPLEX_ELEMENTARY_EXP: result = AXIOM_UNARY(exp, value); break;
    case AXIOM_COMPLEX_ELEMENTARY_LOG:
    case AXIOM_COMPLEX_ELEMENTARY_LOG10:
    case AXIOM_COMPLEX_ELEMENTARY_LOG2: {
        if (zero_complex(value)) return AXIOM_NATIVE_DOMAIN;
        const double divisor = operation == AXIOM_COMPLEX_ELEMENTARY_LOG ? 1.0
                             : operation == AXIOM_COMPLEX_ELEMENTARY_LOG10 ? log(10.0) : log(2.0);
        result = near_unit_logarithm(value, divisor);
        break;
    }
    case AXIOM_COMPLEX_ELEMENTARY_SQRT: result = AXIOM_UNARY(sqrt, value); break;
    default: return AXIOM_NATIVE_UNSUPPORTED;
    }
    if (!finite_complex(result)) return AXIOM_NATIVE_RESOURCE_LIMIT;
    if (zero_complex(result)) {
        if (operation == AXIOM_COMPLEX_ELEMENTARY_EXP || operation == AXIOM_COMPLEX_ELEMENTARY_SEC
            || operation == AXIOM_COMPLEX_ELEMENTARY_CSC) return AXIOM_NATIVE_RESOURCE_LIMIT;
        if ((operation == AXIOM_COMPLEX_ELEMENTARY_LOG || operation == AXIOM_COMPLEX_ELEMENTARY_LOG10
            || operation == AXIOM_COMPLEX_ELEMENTARY_LOG2) && !(real == 1 && imaginary == 0))
            return AXIOM_NATIVE_RESOURCE_LIMIT;
    }
    *out_real = creal(result);
    *out_imaginary = cimag(result);
    return AXIOM_NATIVE_SUCCESS;
}
