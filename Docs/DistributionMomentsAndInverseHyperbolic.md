# Distribution moments and inverse hyperbolic precision

## Preserved failures and implementation scope

These changes continue the implemented Build 46 source
`8d4852983365914b7a448392412654f7dea841c8`. They are a development checkpoint,
not a release or a claim that every distribution and arbitrary-precision
function has passed full product acceptance.

`Evidence/Build46-NativeMathExtensions-before.json` contains actual responses
from the preserved Build 46 CLI. Its executable hash matches the earlier
`Build46-ReferenceResults.json` receipt. The observed failures include:

- Beta(1e308, 1e308) returns mean 0 instead of 1/2 and omits finite variance.
- Beta(1e200, 1e200) omits variance even though it is within binary64 range.
- Normal standard deviations 1e200 and 1e-200 disappear or become zero because
  the implementation first squares the deviation in binary64.
- Exponential rates 1e200 and 1e-200 similarly lose a representable deviation.
- F(1e200, 1e200) omits a finite variance.
- `asinh(1)` with 80 fractional decimal places returns `unsupported_operation`.

The scope is the existing closed-form distribution summaries and three inverse
hyperbolic functions plus their existing aliases. Discrete weighted accumulation,
CDF, survival, quantile, and sampling algorithms are not replaced by this work.

## Exact closed forms, independent output ranges

`Distribution.summary()` now evaluates its existing non-discrete closed forms
using GMP-backed `Rational(exactBinary64:)` inputs. This preserves the exact
values that callers supplied; it does not treat a binary64 parameter as a more
accurate source measurement. No new probability formula or distribution is
introduced.

The mean and variance are narrowed only after exact arithmetic. The standard
deviation is obtained directly from the original rational variance through
MPFR square root. In particular, the intermediate Double variance is never the
source of the standard deviation. For example, variance can be smaller than
the minimum nonzero Double while its square root remains representable.

Each output has a separate range check:

- An exact zero remains zero, including genuine zero-variance distributions.
- A mathematically undefined or infinite Student t/F moment remains absent with
  its distribution-specific explanation.
- A finite nonzero moment below the smallest nonzero binary64 magnitude is
  omitted with an explicit range note. It is not presented as a degenerate zero.
- A finite moment above the largest finite binary64 magnitude is likewise
  omitted with a range note.
- Standard-deviation checks compare the original variance to the squares of
  those bounds. A missing variance therefore does not imply a missing deviation.

The existing median operation is attempted separately. Its unsupported or
nonconvergent numerical cases can still leave the median absent. Cancellation
propagates through the summary instead of being swallowed as an unavailable
median. This work does not establish extreme-parameter CDF/quantile correctness.

## Native conversion and binary64 double rounding

The new `Rational.roundedBinary64(squareRoot:)` method delegates to
`axiom_rational_binary64`. It does not change the semantics of the existing
approximate `Rational.doubleValue` API.

The bridge parses a bounded exact GMP rational and uses `mpfr_set_q` with
downward and upward rounding. For a square root, it applies `mpfr_sqrt` in the
same directions before conversion. Both resulting bounds are independently
converted with `mpfr_get_d(..., MPFR_RNDN)`. A result is returned only when both
IEEE values agree, including the sign of zero. This prevents a rounded MPFR
approximation from choosing the wrong side of a binary64 or subnormal midpoint.

Precision increases from 128 to at most 32768 bits if agreement has not been
established. Each integer serialization is limited to 4096 bytes. Unresolved
rounding remains `INDETERMINATE`; invalid square-root domains and resource
limits remain explicit errors. Swift checks cancellation before and after the
native call. This bounded bridge serves the small existing moment formulas;
it is not an unlimited arbitrary-expression endpoint.

The bridge uses explicit precision for every MPFR value. It does not modify
default precision, exponent limits, or process floating-point rounding modes.
An RAII guard restores the caller's thread-local MPFR flags on all exits.

The fixed MPFR 4.2.2 manual documents the selected rounding modes for
`mpfr_set_q`, `mpfr_sqrt`, and `mpfr_get_d`. The checked upstream source is
`.native-math/src/mpfr-4.2.2/doc/mpfr.texi`; the public edition is available at
<https://www.mpfr.org/mpfr-4.2.2/mpfr.html>.

## Inverse hyperbolic functions in the interval interpreter

The high-precision evaluator adds these existing public function names:

| Names | Actual native operation | Real domain |
| --- | --- | --- |
| `asinh`, `arcsinh` | `mpfr_asinh` | all real inputs |
| `acosh`, `arccosh` | `mpfr_acosh` | x >= 1 |
| `atanh`, `arctanh` | `mpfr_atanh` | -1 < x < 1 |

All three functions are monotone on their real domains, so outward-rounded
endpoint evaluation encloses the entire input interval. An entirely invalid
interval produces a domain error. An interval crossing a domain boundary
produces `INDETERMINATE` and triggers the existing precision escalation; it
does not select a valid boundary point merely because an approximation rounded
there. Exact rational domain checks and the exact values asinh(0), acosh(1),
and atanh(0) are retained in the Swift interval layer.

Alias canonicalization occurs after the existing user-function lookup. User
overrides continue to run, while `builtin(name, ...)` explicitly selects the
library function. Hyperbolic inverse values are not angle-unit conversions;
radian/degree mode does not change them. Existing final enclosure agreement,
cancellation, intermediate-size budgets, and the maximum working precision
continue to apply. Reciprocal hyperbolic functions and other unsupported
high-precision special functions are not implied by this addition.

## Verification evidence

Actual portable C ABI verification is preserved in
`Evidence/NativeMathExtensions-ABI.json`, including the bridge SHA256 and hashes
of the C/C++ inputs and test script. The command is:

```sh
python3 script/test_native_math.py
```

The run passed 629 integer references, 15 original elementary references,
6 polynomial checks, 21 interval boundary/reference checks, and 34 rational
binary64 conversion checks. References use Python integers/Fraction and
Decimal logarithm/square-root formulas at 300, 600, or 2500 significant digits;
these are test tools, not application runtime dependencies.

New native checks include values on both sides of subnormal half-ULP points,
square-root midpoints, maximum/minimum binary64 values squared before taking
the root, domain/status output cleanup, inverse-function interval boundaries,
and MPFR flag preservation from clear, partially set, and fully set states.

Fifteen new XCTest methods cover those Swift contracts, aliases, user overrides,
angle mode, small-value amplification, uncertain domains, genuine zero and
undefined moments, range notes, cancellation, and resource limits. All passed
in Build 47's coordinated Linux run of 74 targeted XCTest, then 717 full-suite
XCTest and 49 Swift Testing cases. The first build exposed the new AxiomNumerics
dependency on AxiomMath missing from `Package.swift`; that dependency is now
explicit, including the transitive native C module. Failed build logs are kept
separately from the corrected test results. The C ABI and portable results do
not establish a macOS build or UI acceptance. Actual CLI/MCP references and the
remaining native checks are recorded in `Verification-2026-12-31.md`.
