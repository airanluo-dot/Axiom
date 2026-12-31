# Exact ordering and remaining scientific scope

## Confirmed Build 51 incorrect results

The bounded audit used the actual Build 51 CLI at main commit
`0f16e659933d2e6166da05b06938b9e87391134c`, binary SHA256
`d14a3080d9ed4cb67ffa92fbaade7fec34fec7ee454d0d98c1bfeb6913ff7753`.
It captured 24 requests: 17 reference matches, 3 wrong results from two causes,
and 4 explicit errors for missing capabilities. The original local receipt is
`artifacts/build51-scope/scientific.json`, SHA256
`c2bc5bc525bf31ed248f4295cf7e2d5ce342caa75cb6e8de296470f6e6a86ce7`.
These counts are individual shared-engine observations, not full feature or
native UI acceptance.

| Request | Build 51 output | Correct result |
| --- | --- | --- |
| `sort([9007199254740993,9007199254740992])` | Same descending list, `exact:true` | `[9007199254740992,9007199254740993]` |
| `sort([10,20],[9007199254740993,9007199254740992])` | `[10,20]`, `exact:true` | `[20,10]` |
| `[9007199254740993=a,9007199254740993>a]`, real binding `a=9007199254740992` | `[true,false]` | `[false,true]` |

`BuiltinFunctions.sort` narrowed every key to Double. Mixed exact/real
comparisons in `MathEngine.arithmetic` also narrowed the exact operand. Distinct
integers `2^53` and `2^53+1` therefore became the same binary64 value.

## Focused correction

Sorting now uses the existing `ListStatistics.exactValues` conversion: exact
rationals remain exact, and finite real keys become the rationals represented
by their stored IEEE binary64 bits. Equal keys retain source order. Sorting
reorders original values without changing their value types or exactness.
The component planner already dispatches its key ordering to this same builtin.

When at least one scalar comparison operand is exact and both operands are
real-valued, all six relations use those exact values. A complex number with
zero imaginary component remains real-valued for this purpose. Complex
equality with a nonzero imaginary component, Boolean equality, typed-value
dispatch and list broadcasting retain their existing rules. There is no
epsilon equality or conversion through printed decimal strings. The existing
exact-input budget and cancellation errors propagate; sorting also checks
cancellation while comparing keys.

For example, a stored binary64 `0.1` is
`3602879701896397/36028797018963968`, which is greater than exact `1/10`.
This does not promote the original approximation to an exact measurement of
an intended decimal quantity. It compares the values actually supplied.

`Tests/AxiomMathTests/ExactComparisonAndSortTests.swift` covers both recorded
sort errors, all relation directions, stable mixed-type ties, exact fractions,
subnormal and out-of-range exact operands, nested list shape, complex and
Boolean rules, dynamic component sorting, invalid inputs, resource limits and
cancellation. Build52 passed 826 XCTest and 58 Swift Testing cases, including these tests.
The 21 independent geometry/ordering cases also passed through actual CLI/MCP;
`Evidence/Build52-ReferenceResults.json` records the exact source, binaries and
original results. These shared checks do not establish native UI acceptance.

Focused validation command after the locked native math build is available:

```sh
swift test --jobs 2 --filter ExactComparisonAndSortTests
```

## Earlier unsupported scope and current continuation

The following Build 51 failures are separate from the incorrect-result fix.
The original failures below are retained. Subsequent verification is recorded
separately; none is full native or product acceptance.

| Capability / coverage IDs | Actual input and result | Current verified continuation |
| --- | --- | --- |
| List Boolean composition, `LIST-025`, `LIST-026` | `[1,2,3][([1,2,3]>1) and ([1,2,3]<3)]` and `[true,false] or [false,true]` both return `domain_error`: a Boolean condition is required. Simple comparison filtering works. | Build55 implements per-position lazy Boolean/conditional evaluation.32 independent CLI/MCP cases passed; graph rank limits remain in `ListConditionalEvaluation.md`. |
| Conditional user function with a list argument, `SCI-012`, `SCI-014` | With `f(t)={t<0:-t,t}`, `f([-2,0,3])` returns the same `domain_error`. Explicit `f(t) for t=[-2,0,3]` returns `[2,0,3]`. | Build55 verifies conditional user functions, eager arguments and complete-list reducers without function-wide scalarization; source/component tests and real protocols passed. |
| Complex hyperbolic extension, `SCI-006`, `FN-014` | `cosh(i*pi)` returns `non_real_result`; `ln(-1)` and `exp(i*pi)` work. | Build53 native C99 integration passed77 native references/11 ABI controls and74 cases per CLI/MCP. `ComplexHyperbolic.md` retains branch/range limits; ordinary real domains remain. |

The same audit verified small exact sequences, empty-iteration identities,
factorial recursion, mutual recursion, global overrides and caller/callee
scope isolation. Those successful examples do not close all sequence or
recursion coverage requirements.

## Shared spatial projection

A separate actual Build51 counterexample found the typed line/line shortcut
bypassing the installed geometry backend, and its fallback narrowing an exact
large fraction via only leading decimal digits. The original
`(1234567890123456789*10^400+1)/10^418` input rounded three ULP too low.
The independently rounded binary64 value is `1.2345678901234567`, bits
`0x3ff3c0ca428c59fb`. Installed line pairs now use the same elementary backend;
standalone lines retain their implementation. Shared spatial final projection
uses the existing GMP/MPFR rational conversion, including point arithmetic.
The exact Fraction midpoint proof, original two CLI failures and both corrected
entry-point tests are retained in the Build52 evidence archive. Original finite
range, nonzero underflow, cancellation and resource errors remain explicit.
