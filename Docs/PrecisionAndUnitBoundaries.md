# Native roots, scalar projections, and unit boundaries

Build 50 continues the existing GMP/MPFR-backed evaluator. It repairs the
actual Build49 precision and unit failures retained in
`Evidence/Build49-Scope-Audit-1.json` and `Build49-Scope-Audit-2.json`.
It introduces no new runtime, subprocess, service, model or numerical library.

## Real roots and reciprocal hyperbolic functions

`root(x,n)` and `nthroot(x,n)` now accept two arguments in the arbitrary-decimal
path. For a nonzero integral degree with magnitude at most 100,000, the C ABI
calls the already linked MPFR 4.2.2 `mpfr_rootn_ui` at the outward endpoints.
Odd degrees include negative radicands; even degrees require nonnegative
ones. A negative degree takes the reciprocal after establishing the root's
domain. Degree zero and a zero radicand with negative degree remain invalid.
`cbrt(x)` uses the same degree-three implementation.

GMP 6.3.0 `mpz_rootrem` determines whether the numerator and denominator of
an exact input are perfect powers. When both remainders are zero, the result
retains rational provenance; `root(1/27,3)=1/3` can therefore be decided
exactly. A bounded root identity also preserves a subsequent integral power
that is a multiple of the degree. The original root must have been evaluated
successfully before this identity exists; it does not bypass domain errors.

Nonintegral degrees retain the existing real-power interpretation. A reciprocal
integral exponent uses exact integer power when available, including
`root(-8,1/2)=64`. Other valid positive-base cases use the existing outward
log/exp arithmetic. An uncertain degree is not rounded to an integer to make
a negative-base calculation appear valid.

`sech`, `csch`, and `coth` call their dedicated MPFR functions. Computing
`1/cosh(x)` through a huge intermediate is unnecessary and can incorrectly
reject a bounded final value. `sech` includes its interior maximum at zero;
`csch` and `coth` are decreasing on each side of their pole. An input interval
crossing zero is refined, while exact zero is rejected. `asech`, `acsch`, and
`acoth` reuse the existing inverse hyperbolic intervals and exact reciprocal
arithmetic. User overrides, explicit `builtin(...)`, lazy branches, angle
modes and eager argument domains keep their existing dispatch behavior.

These are adaptations of existing library functions, not substitute
implementations. The [MPFR 4.2.2 manual](https://www.mpfr.org/mpfr-4.2.2/mpfr.html)
documents directed rounding and the real root/hyperbolic operations. The
source and license locks remain in `ThirdParty/native-math.lock.json`.

## Converting a high-precision value to binary64

`MathEngine.highPrecisionBinary64` runs the same `DecimalEvaluator` with
adaptive working precision. Exact results use the existing native rational
rounding bridge. Other values are accepted only when both outward interval
endpoints round to the same finite, nonzero IEEE binary64 value. A proven
exact zero remains zero. Two endpoints merely rounding to zero do not prove
the expression is zero; the interval is refined or a real range/uncertainty
error is returned.

This path is used for tangent-plane normalization. Fixed fractional display
precision cannot represent every binary64 number: even 256 fractional places
would hide a valid `1e-300` normal component. The new conversion retains that
component without treating a formatted decimal string as the mathematical
value. The usual 12,000 working-place ceiling, expression work budgets and
4,096-byte native rational conversion budget remain explicit. The latter can
be reached before the working-place ceiling in extreme cases; no fabricated
zero is substituted.

## Defined unit coefficients and final-result range

The numeric conversion API interprets its input by the shortest round-trip
decimal spelling of the supplied Double, consistently with the existing
arbitrary-decimal binding convention. It does not claim to recover precision
lost before the request. Decimal unit definitions become exact rational
coefficients. Fahrenheit uses scale `5/9` and Kelvin offset `45967/180`;
kilometres per hour use `5/18`. Angular units share one rational representation
of the system's binary64 pi constant, so degrees and turns have the exact
ratio 360 while radians retain the precision of that supplied pi value.

The complete affine transformation is performed before narrowing. Thus a
representable identity such as `1e308 km -> km` or `1e308 Wh -> Wh` no longer
fails because a base-unit intermediate would overflow Double. Actual final
overflow and nonzero underflow still produce explicit errors. The original
absolute-zero domain is checked using exact coefficients, including the
canonical decimal boundaries `-273.15 C` and `-459.67 F`; no negative Kelvin
value is accepted through an absolute epsilon.

## Source round trips

The integration tests also exposed a shared serialization defect: the AST
for `(-1)^2` printed `(-1 ^ 2)`, which parsed as the negative of a square.
`MathExpression.description` now brackets the complete power base. Existing
rational-number parentheses are preserved. Independent tests compare original
and reparsed values for negative integer/real bases, unary expressions, nested
powers, rational powers and rational divisors. The parser's mathematical
precedence is unchanged.

## Reproduction and evidence

`HighPrecisionCancellation.json` now retains all 57 previous cases plus 38
new independent root/hyperbolic cases. New Decimal reference strings were
computed independently at 1,800 digits or follow stated exact identities.
The actual CLI/MCP check remains `script/test_precision_reference.py`.
`script/test_scope_boundary_reference.py` checks the saved scope failures and
serialized domain guards through both protocols; the original failed Build49
transcripts remain unchanged.

`script/test_native_math.py` invokes the real C ABI and checks exact integer
root inequalities, directed root/hyperbolic intervals and prior arithmetic
cases against Python integers/Fraction/Decimal. Its execution is a development
test; the shipped application never imports or launches Python. Unified test
counts and actual executable/CI receipts are recorded in
`DevelopmentProgress.md`, `Verification-2026-12-31.md`, and the Build50 evidence
index. Neither these portable checks nor a successful compile are physical
Mac, full feature, signing or notarization acceptance.
