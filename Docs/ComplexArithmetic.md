# Complex product and quotient range/cancellation repair

## Actual original failures

The unchanged Build 55 CLI returned a range error for
`complex(1.7e308,8.5e307)*complex(1.1,0.2)`, although both correctly rounded
components are finite: `1.7000000000000001e308` and `1.275e308`. One intermediate
real product overflows before its subtraction.

It also returned a zero real component for
`complex(1.0000000000000002,1)*complex(0.9999999999999998,1)`, whose exact
binary64-input result has real component `-4.930380657631324e-32`, and lost the
imaginary `2.4651903288156624e-32` in
`complex(1.0000000000000002,1)/complex(1,0.9999999999999998)`.
The existing quotient scaling prevented overflow in several verified cases,
but could not repair cancellation between already-rounded normalized terms.

[The preserved CLI/MCP before record](Evidence/ComplexArithmetic-Build55-Before.json)
contains all fixed requests, responses, real executable hashes and adjacent
version/document resource hashes. Its version is the actual Build 55 binary,
not the later worktree version. The independent expected values come from
Python's standard-library `Fraction` on each exact stored binary64 input.

## Reuse of the verified native arithmetic engine

`NativeComplexArithmetic` retains the ordinary binary64 product and the existing
scaled quotient. It detects intermediate overflow, subnormal rounding, erased
nonzero products or significant cancellation before trusting that result.
Affected operations lift the four input components through the existing IEEE
bit-to-rational conversion, evaluate the elementary product/quotient identities
with the existing GMP-backed `Rational`, then call the already validated
MPFR outward-bounds `roundedBinary64()` conversion for each final component.
No new bignum implementation, external dependency or product Python process
has been introduced. The number and size of operands are bounded by the four
binary64 inputs; the existing native conversion's precision/resource limits
remain in force.

The ordinary arithmetic paths remain to avoid doing arbitrary-precision work
on every complex operation. The exact fallback is selected by numerical
conditioning, not particular fixture values. A component whose correct rounding
is zero may be zero; a mathematically nonzero result whose entire complex value
underflows, or whose components overflow, produces an explicit range error.
When an algebraically exact zero has a valid existing IEEE zero sign, that sign
is retained. Cancellation after a nonfinite intermediate produces positive zero.
The separate axis/real-scalar branch rules remain in `ComplexElementary.md`.

The shared evaluator calls the throwing `multiplied(by:)` and `divided(by:)`
methods so cancellation and range errors propagate. Integral powers use the
same methods. The public nonthrowing multiplication operator follows the
existing nonthrowing complex primitive convention: it returns a nonfinite
value for an invalid/unrepresentable operation. This is binary64 output
calculation, not an arbitrary-precision complex value format or a new claim
that every operation in the complex domain is fully accepted.

## Independent verification

[ComplexArithmetic.json](ValidationCases/ComplexArithmetic.json) retains 36
fixed product, quotient and integral-power cases. All selected finite cases
require exact equality to the independently rounded binary64 components:
zero ULP tolerance, including every nonzero subnormal. Cases include ordinary
controls, the three actual failures above, subnormal accumulation, preserved
large scaled quotients, reciprocal ranges, zero/pole distinction and true
overflow or complete nonzero underflow. Four real-scalar transport cases keep
that same range policy when an operand uses the genuine real path; preserving
its signed-zero behavior does not bypass range validation.

```sh
python3 script/generate_complex_arithmetic_reference.py # explicit developer regeneration
swift test --filter ComplexArithmeticTests
python3 script/test_complex_arithmetic_reference.py --binary-dir .build/debug
```

The references are fixed data derived without reading Axiom output. The Swift
tests also compare the public primitive methods with shared engine dispatch
and exercise finite-input validation and cancellation. The actual CLI/MCP
verifier records raw requests/responses, executable hashes and source identity.
The root integration build and native Mac CI must execute these commands;
source presence or independent reference generation is not a passed runtime test.

## Shared checkpoint result

The actual Linux integration at source `0fda457986a04382cf83370c49207adb9ecb592b` passed two targeted XCTest methods and CLI/MCP36/36 each. The unchanged elementary140/140 and hyperbolic94/94 machine references also passed, together with native C140/140 and98/98 plus11 ABI controls each. Raw logs and responses are indexed by `Evidence/ComplexArithmetic-Shared-Results.json`. Its actual helper version remains Build56 at this module checkpoint; the next integrated build and its full/native validation have not yet run. The concurrently running Build56 Mac CI tests parent `cb6aa41`, not this repair.
