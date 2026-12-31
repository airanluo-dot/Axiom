# Native complex elementary functions and branch-preserving arithmetic

## Recovered work and observed failures

This continues the existing uncommitted elementary work from the former
`codex/internal-complex-elementary` worktree at
`6c86021437c9f284e7a9325db5b89a54bce06384`. That worktree was read, not changed.
Its original [Build 54 transcript](Evidence/Build54-ComplexElementary-Before.json)
is preserved. The current unchanged Build 55 executables were independently
retested against the new 140-case fixture, with their actual version, binary
hashes and adjacent version/document resource hashes recorded in
[the Build 55 transcript](Evidence/ComplexElementary-Build55-Before.json).
The original CLI and MCP each satisfied 27/140 cases. The remaining cases
include unsupported functions, lost branch sides or explicit complex type,
intermediate overflow and tiny nonzero components; that count is not a product
completion metric.

The recovered C implementation independently passed 136/140 cases on Linux.
Four `asec`/`acsc` cut cases selected the wrong branch because generic
`1.0/z` introduced a scalar numerator's imaginary positive zero. The original
C/header files were copied to a separate temporary source tree and compiled
unchanged for the [reproduction receipt](Evidence/ComplexElementary-RecoveredNativeBefore.json).
The correction treats reciprocal inputs on the real/imaginary axes explicitly,
retaining the conjugated imaginary-zero sign and the original real-zero sign.
General non-axis division still uses the native runtime. This adapter is also
shared with the existing hyperbolic reciprocal functions.

## Actual implementation

The scalar C ABI now supplies these 17 operations to `NativeComplexElementary`:

| Functions | Native implementation |
| --- | --- |
| `sin`, `cos`, `tan` | C99 `csin`, `ccos`, `ctan`, with the established scaled `tanh` identity for large imaginary tangent arguments |
| `sec`, `csc`, `cot` | Native reciprocals; scaled `cosh`/`sinh` identities avoid forming an overflowing denominator |
| `asin`, `acos`, `atan` | C99 `casin`, `cacos`, `catan`; large `atan` shares the repaired `atanh` range reduction |
| `asec`, `acsc` | Native `acos(1/z)` and `asin(1/z)`, with the existing bounded subnormal reciprocal adapter |
| `acot` | The `pi/2-atan(z)` branch, evaluated through the reciprocal where subtraction would lose a small real component |
| `exp`, `ln`, `sqrt` | C99 `cexp`, `clog`, `csqrt` |
| `log10`, `log2` | Native complex logarithm divided by the native real logarithm of the base |

Apple documents the OS implementation in
[complex(3)](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/complex.3.html),
including [the principal square-root cut](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/csqrt.3.html)
and [the complex logarithm](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/clog.3.html).
The C ABI uses scalar doubles and output pointers; no Swift/C complex calling
convention is assumed. Linkage is the installed Darwin libSystem or Linux libm,
not a newly downloaded or redistributed dependency. The existing native math
and SwiftMath source locks remain unchanged. Python and mpmath remain only
development tools, never product runtime requirements.

Explicit complex inputs retain the complex result type, even on the real axis.
This preserves the branch distinction between ordinary `asin(2)` (the existing
real-domain error) and `asin(complex(2,0))` (a complex principal value).
Real/exact/high-precision dispatch, exact rational square roots, custom function
precedence, aliases and shared list broadcasting remain in the existing engine.
Circular functions scale both input components in degree mode; inverse circular
functions scale both output components. Hyperbolic, exponential and logarithmic
operations are angle-mode independent. The full `acot` branch extends Axiom's
existing real `atan2(1,x)` convention, whose range is `(0,pi)`.

Finite inputs with nonfinite outputs, and entirely underflowed nonzero
`exp`/`sec`/`csc`/logarithm results, report a binary64 range error. Poles report
the existing domain/division error. A component that correctly rounds to zero
is allowed while representable other components remain. Task cancellation is
checked around the bounded C call; inference, external processes and network
services are not involved.

### Arithmetic and retained branch sides

The shared binary evaluator no longer sends an explicitly complex value with
zero imaginary part through its ordinary-real shortcut, and does not erase its
complex type after arithmetic. Adding or multiplying a genuine real scalar
acts on the mathematical real coordinate without injecting another imaginary
zero. Dividing a real scalar by an axis complex value uses the correct side of
the reciprocal. This makes `sqrt(z+0)`, `sqrt(z*1)` and `sqrt(z/1)` preserve the
lower side for `z = complex(-4,-0)`; `conj(z)` deliberately flips that side.

Integral complex exponents in the existing exact-exponent work range
`-100000...100000` use bounded exponentiation by squaring. They do not pass
through `exp(n*log(z))`, which invents small imaginary residues for identities
such as `i^2` and needlessly rounds the identity `z^1`. Axis reciprocal signs,
zero-base domain rules, cancellation and nonzero underflow/range diagnostics
remain explicit. Nonintegral powers retain the previous binary64 logarithm/
exponential contract; this work does not claim exact symbolic or arbitrary
precision complex arithmetic, complete complex special functions, or a global
correct-rounding guarantee.

## Reproducible verification

The [fixed 140 cases](ValidationCases/ComplexElementary.json) use the exact
stored binary64 inputs, evaluated independently with the already pinned
mpmath 1.3.0 at both 500 and 650 decimal digits. Cut sides use an explicitly
stated one-sided limit. Nonzero expected components must remain nonzero,
with the same eight-ULP bound as the hyperbolic verifier; no absolute tolerance
can hide tiny-component loss. The generator reads no Axiom output.

```sh
python3 script/generate_complex_elementary_reference.py # developer regeneration only
python3 script/test_complex_elementary_reference.py --native-only
swift test --filter ComplexElementaryTests
python3 script/test_complex_elementary_reference.py --binary-dir .build/debug
python3 script/test_complex_hyperbolic_reference.py --binary-dir .build/debug
```

The [Linux native receipt](Evidence/ComplexElementary-LinuxNative.json) passes
140/140 reference cases and 11/11 ABI/signed-zero controls. The 98 hyperbolic
references also still pass after sharing the corrected reciprocal adapter.
New Swift tests exercise every fixed case, literals versus bound components,
aliases, degree mode, lists, custom functions, real/exact/MPFR contracts,
arithmetic branch retention, integral powers and cancellation.
The root integration build must still run those Swift tests and the actual
CLI/MCP. Apple ARM64 execution must run the same reference script in native CI;
Linux results are not native Mac or physical UI acceptance.

## Build 56 Darwin near-unit logarithm correction

The completed Build 56 ARM64 receipt (`cb6aa41dd78ba3aa6b6e76cfe67863780896952b`,
job `163741802475`, macOS 27.0.1) passed 137/140 C, CLI and MCP cases. The three
failures were `ln`, `log10` and `log2` at the exact binary64 components supplied
as `0.6+0.8i`. Their small nonzero real parts were already zero at the C ABI;
the original source simply called `clog`. The [unaltered failure rows](Evidence/ComplexLogNearUnit-Build56-Before.json)
retain the original response and source/member hashes. No internal libSystem
algorithm is inferred from that observation.

For the bounded region `0.5 <= x²+y² <= 2`, the adapter now evaluates the real
logarithm as `log1p(x²+y²-1)/2`. Native
[FMA](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/fma.3.html)
recovers the two squared-product errors; a fixed five-term TwoSum expansion
retains them through cancellation with one. Native
[log1p](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/log1p.3.html)
then consumes that small residual without rounding the norm to one first.
The original `clog` imaginary component supplies the same principal branch
and signed zero. Outside this bounded region, the platform result is retained.
For an axis component exactly one and a subnormal square of the other, scaling
before multiplication avoids double-rounding a representable real component
to zero; logarithm base conversion occurs before that final narrowing as well.

All original 140 inputs, expected values and tolerances remain unchanged.
The corrected C source passes those 140 cases and 11 ABI controls on Linux,
and the original 98 hyperbolic references/11 controls still pass. An additional
[48-case independent C check](Evidence/ComplexLogNearUnit-Linux.json) covers
coordinate permutations, reflections, conjugates, adjacent binary64 values,
both region boundaries and the final subnormal rounding boundary, with
mpmath 1.3.0 references independently agreeing at 500/650 decimal digits.
One additional Swift regression covers phase/signed-zero preservation and
the minimum-subnormal real parts of `ln`/`log2`. Its execution and the new
Darwin result belong to the root integration build and subsequent native CI;
they have not been run in this Linux subagent worktree.
