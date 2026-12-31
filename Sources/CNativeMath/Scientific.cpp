#include "AxiomScientific.h"
#include <mpfr.h>
#include <flint/arb.h>
#include <flint/acb.h>
#include <flint/acb_elliptic.h>
#include <flint/fmpq.h>
#include <cmath>
#include <new>
#include <string>
#include <string_view>

namespace {
struct Fraction {
    fmpq_t value;
    Fraction() { fmpq_init(value); }
    ~Fraction() { fmpq_clear(value); }
    Fraction(const Fraction &) = delete;
    Fraction &operator=(const Fraction &) = delete;

    bool read(const char *text, size_t size) {
        if (!text || !size) return false;
        size_t i = text[0] == '-' ? 1 : 0;
        const size_t start = i;
        while (i < size && text[i] >= '0' && text[i] <= '9') ++i;
        if (i == start) return false;
        if (i < size) {
            if (text[i++] != '/' || i == size) return false;
            for (; i < size; ++i)
                if (text[i] < '0' || text[i] > '9') return false;
        }
        if (fmpq_set_str(value, std::string(text, size).c_str(), 10) ||
            fmpz_sgn(fmpq_denref(value)) <= 0) return false;
        fmpq_canonicalise(value);
        return true;
    }
};

struct Ball {
    arb_t value;
    Ball() { arb_init(value); }
    ~Ball() { arb_clear(value); }
    Ball(const Ball &) = delete;
    Ball &operator=(const Ball &) = delete;
};

struct ComplexBall {
    acb_t value;
    ComplexBall() { acb_init(value); }
    ~ComplexBall() { acb_clear(value); }
    ComplexBall(const ComplexBall &) = delete;
    ComplexBall &operator=(const ComplexBall &) = delete;
};

struct SavedFlags {
    mpfr_flags_t value = mpfr_flags_save();
    ~SavedFlags() { mpfr_flags_restore(value, MPFR_FLAGS_ALL); }
};

// Form x - 1 in QQ before any narrowing. For example, both logs in a
// change-of-base ratio may underflow individually while their ratio is finite.
void logarithm(arb_t out, const fmpq_t x, slong bits) {
    Fraction difference;
    fmpq_sub_ui(difference.value, x, 1);
    Ball argument;
    // Keep |difference| below 1/2 on this path. For a tiny x, first
    // converting x-1 to a ball can otherwise discard its distance from -1.
    if (fmpz_bits(fmpq_numref(difference.value)) + 1 < fmpz_bits(fmpq_denref(difference.value))) {
        arb_set_fmpq(argument.value, difference.value, bits);
        arb_log1p(out, argument.value, bits);
    } else {
        arb_set_fmpq(argument.value, x, bits);
        arb_log(out, argument.value, bits);
    }
}

AxiomNativeStatus evaluate(arb_t out, std::string_view op, const fmpq_t x,
                           const fmpq_t parameter, bool degrees, bool piShift, slong bits) {
    const int sign = fmpq_sgn(x);
    Ball a, b, c;
    if (op == "ellipse_perimeter") {
        if (sign <= 0 || fmpq_sgn(parameter) <= 0) return AXIOM_NATIVE_DOMAIN;
        Fraction discriminant, four_product;
        fmpq_mul(discriminant.value, x, x);
        fmpq_add(four_product.value, parameter, parameter);
        fmpq_add(four_product.value, four_product.value, four_product.value);
        fmpq_sub(discriminant.value, discriminant.value, four_product.value);
        if (fmpq_sgn(discriminant.value) < 0) return AXIOM_NATIVE_DOMAIN;

        // Squared axes L >= S > 0. L=(T+sqrt(T²-4P))/2 has no cancellation;
        // S=P/L keeps a very small positive axis instead of subtracting roots.
        arb_set_fmpq(a.value, x, bits);
        arb_set_fmpq(b.value, discriminant.value, bits);
        arb_sqrt(b.value, b.value, bits);
        arb_add(a.value, a.value, b.value, bits);
        arb_mul_2exp_si(a.value, a.value, -1);
        arb_set_fmpq(b.value, parameter, bits);
        arb_div(b.value, b.value, a.value, bits);

        ComplexBall zero, minor, major, perimeter;
        acb_zero(zero.value);
        acb_set_arb(minor.value, b.value);
        acb_set_arb(major.value, a.value);
        // E(m)=2 RG(0,1-m,1). Homogeneity gives perimeter=8 RG(0,S,L),
        // so no binary64 m rounded to 1, axis, or scale is formed.
        acb_elliptic_rg(perimeter.value, zero.value, minor.value, major.value, 0, bits);
        if (!arb_contains_zero(acb_imagref(perimeter.value))) arb_indeterminate(out);
        else arb_mul_2exp_si(out, acb_realref(perimeter.value), 3);
        return AXIOM_NATIVE_SUCCESS;
    }
    if (op == "log") {
        if (sign <= 0 || fmpq_sgn(parameter) <= 0 || fmpq_is_one(parameter))
            return AXIOM_NATIVE_DOMAIN;
        logarithm(a.value, x, bits);
        logarithm(b.value, parameter, bits);
        arb_div(out, a.value, b.value, bits);
        return AXIOM_NATIVE_SUCCESS;
    }
    if (op == "sin" || op == "cos" || op == "tan" || op == "csc" || op == "sec" || op == "cot") {
        if (degrees) {
            // Exact rational octant reduction retains the distance from an
            // axis even when the unreduced angle exceeds binary64 range.
            Fraction half_turns;
            fmpq_set_si(half_turns.value, 180, 1);
            fmpq_div(half_turns.value, x, half_turns.value);
            arb_sin_cos_pi_fmpq(a.value, b.value, half_turns.value, bits);
        } else if (piShift) {
            // The user supplied q*pi + r. Reduce q exactly, including poles.
            // Evaluating the small displacement separately retains it even
            // when the projected angle would equal a nearby axis.
            arb_sin_cos_pi_fmpq(a.value, b.value, parameter, bits);
            if (!fmpq_is_zero(x)) {
                Ball s, t, original;
                arb_set_fmpq(c.value, x, bits);
                arb_sin_cos(s.value, t.value, c.value, bits);
                arb_set(original.value, a.value);
                arb_mul(a.value, a.value, t.value, bits);
                arb_addmul(a.value, b.value, s.value, bits);
                arb_mul(b.value, b.value, t.value, bits);
                arb_submul(b.value, original.value, s.value, bits);
            }
        } else {
            arb_set_fmpq(c.value, x, bits);
            arb_sin_cos(a.value, b.value, c.value, bits);
        }
        if (((op == "csc" || op == "cot") && arb_is_zero(a.value)) ||
            ((op == "sec" || op == "tan") && arb_is_zero(b.value))) return AXIOM_NATIVE_DOMAIN;
        if (op == "sin") arb_set(out, a.value);
        else if (op == "cos") arb_set(out, b.value);
        else if (op == "tan") arb_div(out, a.value, b.value, bits);
        else if (op == "sec") arb_inv(out, b.value, bits);
        else if (op == "csc") arb_inv(out, a.value, bits);
        else arb_div(out, b.value, a.value, bits);
        return AXIOM_NATIVE_SUCCESS;
    }

    arb_set_fmpq(a.value, x, bits);
    if (op == "pi_sqrt") {
        if (sign < 0) return AXIOM_NATIVE_DOMAIN;
        arb_sqrt(a.value, a.value, bits);
        arb_const_pi(b.value, bits);
        arb_mul(out, a.value, b.value, bits);
    } else if (op == "root") {
        if (!fmpz_is_one(fmpq_denref(parameter)) || fmpq_is_zero(parameter)) return AXIOM_NATIVE_DOMAIN;
        if (fmpq_cmp_si(parameter, -100000) < 0 || fmpq_cmp_si(parameter, 100000) > 0)
            return AXIOM_NATIVE_RESOURCE_LIMIT;
        const slong degree = fmpz_get_si(fmpq_numref(parameter));
        if ((!sign && degree < 0) || (sign < 0 && degree % 2 == 0)) return AXIOM_NATIVE_DOMAIN;
        if (!sign) { arb_zero(out); return AXIOM_NATIVE_SUCCESS; }
        arb_abs(a.value, a.value);
        arb_root_ui(out, a.value, static_cast<ulong>(std::abs(degree)), bits);
        if (degree < 0) arb_inv(out, out, bits);
        if (sign < 0) arb_neg(out, out);
    } else if (op == "atan" || op == "acot") {
        if (op == "atan") arb_atan(out, a.value, bits);
        else {
            arb_one(b.value);
            arb_atan2(out, b.value, a.value, bits);
        }
        if (degrees) {
            arb_const_pi(b.value, bits);
            arb_mul_ui(out, out, 180, bits);
            arb_div(out, out, b.value, bits);
        }
    } else if (op == "asinh") {
        arb_asinh(out, a.value, bits);
    } else if (op == "gamma") {
        if (sign <= 0 && fmpz_is_one(fmpq_denref(x))) return AXIOM_NATIVE_DOMAIN;
        if (fmpq_cmp_si(x, -10000) < 0 || fmpq_cmp_si(x, 10000) > 0)
            return AXIOM_NATIVE_RESOURCE_LIMIT;
        arb_gamma(out, a.value, bits);
    } else if (op == "degrees" || op == "radians") {
        arb_const_pi(b.value, bits);
        if (op == "degrees") {
            arb_mul_ui(out, a.value, 180, bits);
            arb_div(out, out, b.value, bits);
        } else {
            arb_mul(out, a.value, b.value, bits);
            arb_div_ui(out, out, 180, bits);
        }
    } else {
        if ((op == "csch" || op == "coth") && !sign) return AXIOM_NATIVE_DOMAIN;
        if (op == "exp") arb_exp(out, a.value, bits);
        else if (op == "sinh") arb_sinh(out, a.value, bits);
        else if (op == "cosh") arb_cosh(out, a.value, bits);
        else if (op == "tanh") arb_tanh(out, a.value, bits);
        else if (op == "sech") arb_sech(out, a.value, bits);
        else if (op == "csch") arb_csch(out, a.value, bits);
        else if (op == "coth") arb_coth(out, a.value, bits);
        else return AXIOM_NATIVE_UNSUPPORTED;
    }
    return AXIOM_NATIVE_SUCCESS;
}
}

extern "C" AxiomNativeStatus axiom_scientific_binary64(
    const char *operation, const char *input, size_t input_length,
    const char *parameter, size_t parameter_length, int32_t degrees,
    double *output, uint32_t *working_precision) noexcept
{
    if (output) *output = 0;
    if (working_precision) *working_precision = 0;
    if (!operation || !output || !working_precision || (degrees != 0 && degrees != 1))
        return AXIOM_NATIVE_INVALID_ARGUMENT;
    if (input_length > 200002 || parameter_length > 200002) return AXIOM_NATIVE_RESOURCE_LIMIT;
    try {
        SavedFlags flags;
        Fraction x, y;
        std::string_view op(operation);
        const bool piShift = op.substr(0, 3) == "pi:";
        if (piShift) {
            op.remove_prefix(3);
            if (degrees || (op != "sin" && op != "cos" && op != "tan" &&
                            op != "sec" && op != "csc" && op != "cot"))
                return AXIOM_NATIVE_INVALID_ARGUMENT;
        }
        if (!x.read(input, input_length)) return AXIOM_NATIVE_INVALID_ARGUMENT;
        if (op == "log" || op == "root" || op == "ellipse_perimeter" || piShift) {
            if (!y.read(parameter, parameter_length)) return AXIOM_NATIVE_INVALID_ARGUMENT;
        } else if (parameter_length) return AXIOM_NATIVE_INVALID_ARGUMENT;
        for (slong bits = 128; bits <= 32768; bits *= 2) {
            *working_precision = static_cast<uint32_t>(bits);
            Ball result;
            const auto status = evaluate(result.value, op, x.value, y.value, degrees != 0, piShift, bits);
            if (status != AXIOM_NATIVE_SUCCESS) return status;
            if (!arb_is_finite(result.value)) continue;
            if (arb_is_zero(result.value)) return AXIOM_NATIVE_SUCCESS;
            mpfr_t lower, upper;
            mpfr_init2(lower, bits);
            mpfr_init2(upper, bits);
            arb_get_interval_mpfr(lower, upper, result.value);
            const double lo = mpfr_get_d(lower, MPFR_RNDN);
            const double hi = mpfr_get_d(upper, MPFR_RNDN);
            mpfr_clear(lower);
            mpfr_clear(upper);
            if (lo != hi || (lo == 0 && arb_contains_zero(result.value))) continue;
            if (!std::isfinite(lo) || lo == 0) return AXIOM_NATIVE_RESOURCE_LIMIT;
            *output = lo;
            return AXIOM_NATIVE_SUCCESS;
        }
        return AXIOM_NATIVE_INDETERMINATE;
    } catch (const std::bad_alloc &) { return AXIOM_NATIVE_ALLOCATION_FAILURE; }
    catch (...) { return AXIOM_NATIVE_INTERNAL_FAILURE; }
}
