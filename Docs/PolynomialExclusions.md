# Original equation exclusions

This change addresses CAS-001, CAS-006, CAS-007, CAS-014, CAS-016 and CAS-017.
It also keeps distinct removable inputs when the graph analyzer uses the shared
equation solver. The product and its complete original requirements remain
pending acceptance.

## Evidence before changing the solver

[Build 61 baseline](Evidence/PolynomialExclusions-Build61-Before.zip) retains the
original 24 probes, the 39-case fixed suite, the unchanged 17-case equation suite,
the capture scripts, hashes, actual requests, CLI/MCP replies and process logs.
The archive SHA256 is
`a736fbaea5d066e968248b621a6c55ecef0d329c5a3d8926580f9fe2930bb741`.

The source checkout at copy time was clean at
`e2b3112fe6181ff2296c256c200a914ddcd1ee17`, fingerprint
`4d31694119203cd88b317bdf07d5ffa5441779433339f458e9d6874ad6b3fedf`.
The adjacent product resource and the actual executable version response
identify `0.1.0-beta.1`, build 61. The checkout observation alone does not
attest the original compilation. These Linux x86_64 binary identities distinguish
this run from other executables with the same version.

| File | SHA256 |
|---|---|
| axiom | `dbe579388f2fa55cd0f1763d4044ac53a6da325009e43fd62eef74c51be35f61` |
| axiom-mcp | `35f408fd9e15d330f5f352b0897093200aa107deb484b460bd938b712469e952` |

The capture verified that the executables, adjacent version and schema resources,
and the three shared native math libraries were unchanged during copying. The
copy's dynamic library resolution was checked with `ldd`. Their hashes stayed
unchanged throughout the original probes. The original 17 fixed equation cases
passed through both helpers. The new fixed suite passed **1/39** through each
old helper. That comparison includes two new structured fields. Independently,
27 cases identified an incorrect count, a coordinate projection disagreement
or a coordinate outside its numerical reference bound. Both runs had empty
verification issue lists.

| Equation or expression | Search interval | Original excludedPoints | Independent exclusions |
|---|---|---|---|
| `((x-1)*(x-1.000000001))^0=1` | [0, 2] | [1] | 1 and 1000000001/1000000000 |
| `((x-0.1)*(x^2+1))^0=1` | [0.1, 1] | [0.1] | Empty. The first binary64 endpoint is strictly greater than 1/10. |
| `((x^2-2)*(x^2-2.000000001))^0=1` | [−2, 2] | [] | Both signs of √2 and √2.000000001 |
| `((x-1)^2-2e-40)^0=1` | [0.5, 1.5] | [1] | 1 ± √(2×10⁻⁴⁰), two different values |
| `if(true,x,1/(x-1))=1` | [0, 2] | [1] | The inactive reciprocal contributes no unconditional exclusion. |

## Shared result and bounds

`solve` and `explain.solve` use one calculation. For an equation with an
enumerable list of original restrictions, `excludedPoints` contains display
coordinates and `exactExcludedPoints` contains the available exact subset as
expressions. The arrays can have different lengths. A coordinate may occur
twice when different mathematical values share one representation. Repeated
powers of the same factor exclude its input once. An allowed root and a
different, excluded value can also display at the same coordinate.

`exclusionsAreComplete` describes the enumeration of rational-domain
restrictions in the requested interval. `isComplete` continues to describe the
solution set. For example a nonzero constant numerator proves that there are no
solutions even if the higher-degree poles have only numerical locations. An
identity whose original exclusions remain unresolved keeps `status: "identity"`
on its original domain and leaves solution completeness false. Older encoded
results decode with the new fields absent. An empty original domain need not
have a finite excluded-point list.

The solver inspects the original eager operands, including denominators and
nonpositive powers. It does not lift restrictions from unselected branches or
the local bodies of bound-variable operations into the enclosing variable.
Opaque or conditional domains retain the original evaluator's checks. Only
unconditional restrictions are listed, with incomplete enumeration made explicit.

For higher-degree conditions the existing FLINT factor bridge verifies the
complete rational-polynomial product. Linear and quadratic factors use exact
rational arithmetic before projection. Normalizing an irreducible quadratic to
monic form gives a unique polynomial over the rationals. Its two radical signs
distinguish its conjugate roots. Both endpoints are compared as exact dyadic
rationals before any display rounding. Rational coordinates use the complete
GMP/MPFR projection. Irrational quadratic exclusions use the existing
outward high-precision calculation and a qualified `builtin(sqrt,…)` to preserve
user-function bindings.

An available zero FLINT Sturm count rules out real exclusions from the supported
squarefree factors of degree three or four. For unresolved higher factors,
approximate derivative locations partition the search. Exact rational signs at
the supplied binary64 coordinates must bracket a root before reporting a
numerical estimate. Neither these estimates nor an empty estimated list proves
the full exclusion set. The existing exact polynomial GCD and original-source
validation remain authoritative for accepted roots. The graph analyzer consumes
one exact rational location per matching display coordinate so one projected
hole cannot erase nearby algebraic holes.

## Reproduction

The [39 fixed cases](ValidationCases/PolynomialExclusions.json) have SHA256
`1fb6e2960b8dde1f86e084c1d3d0c2ccebd94aab523825779e71422341d17e08`.
Python Fraction checks exact rational and quadratic identities. Decimal at
140 digits provides independent display coordinates. Exact exclusions require
nearest binary64 agreement. The irreducible cubic's numerical exclusion has an
absolute bound of 1e-12 and numerical solution estimates retain the 1e-8 bound.
Only the original mathematical request enters the helpers.

After the shared dependency and SwiftMath checks, run the following commands
on the integrated source.

```sh
swift test --filter 'PolynomialExclusion|RationalGraph|Solver|NativePolynomialSolve|LearningPolynomial'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_native_polynomial_solve_reference.py
python3 script/test_polynomial_exclusions_reference.py
```

On the authorized Mac use `python3 script/native_swift_test.py` with the same
filter and the standard prepared native environment. The isolated baseline does
not establish post-change Swift or Darwin execution. See
[DevelopmentProgress.md](DevelopmentProgress.md) for source-specific integration
and CI evidence.
