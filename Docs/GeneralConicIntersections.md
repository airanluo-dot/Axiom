# General nondegenerate conic intersections

This work continues the original GEO-006 (conics) and GEO-009 (intersection)
requirements within the single complete 0.1.0 Beta 1 goal. It does not change
the 358-row baseline, version, release gates, existing area/perimeter code or
the coordinating native workflow.

## Fixed original gap

The isolated branch starts at strict
`17686b24054d3799d23a1d11daf8c0e919aa5bb0`. Its baseline product Sources tree is
`fa70b4463447e82d9d86b47fdab7e109c256f712`.

The first public request is:

```text
intersections(circle((0,0),1),conic(1,0,2,1/2,0,-3/2-1e-40))
```

The second curve is a nondegenerate ellipse whose center is (-1/4,0), distinct
from the circle's center. The subtraction gives
`y^2+x/2-1/2-epsilon=0`, so

```text
x = 1/4 +/- sqrt(9/16-epsilon)
y = +/- sqrt(1-x^2), epsilon=10^-40.
```

All four points are real and representable separately. For the branch near
x=1, use the exact identity
`y^2 = epsilon*(5/4+s)/(3/4+s)`, where
`s=sqrt(9/16-epsilon)`. This retains the nonzero transverse coordinate before
its final projection. A reference must not first round x to 1 and subtract its
square.

The current exact path only constructs coordinate roots from linear/quadratic
rational factors. A higher irreducible factor with positive exact Sturm count
returns nil, which sends the request to the preexisting numerical adapter.
That adapter correctly refuses to change nonrepresentable exact coefficient
ratios. The missing capability is exact higher algebraic coordinates, not a
looser coefficient or incidence tolerance.

The frozen fixture has **20 requests**: the original and reversed pair,
negative perturbation, one and two tangencies, empty intersection, ordinary
irreducible quartics, rotated cross terms, a sheared pair of two noncircular
ellipses, negative equation scales, translation, mixed rational/cubic points,
projection collision, nonzero underflow and overflow, direct stored-binary64
APIs with both tolerances, and stored-document typed intersections.

The mixed cubic reference uses the unit circle and
`conic(1,1,2,1,1,-2)`. Rational circle parameterization reduces the second
equation to `-2*t*(t^3-t-2)=0`; the cubic discriminant is negative and its
unique real root lies in [1,2]. Exact rational bisection brackets its coordinates
without a product root finder. The cardinal point (1,0) remains rational.

All expected values stay in the independent development checker. Only the
original shapes and operation arguments enter the product. The checker compares
512- and 1024-digit stable nested-root projections, verifies exact coefficient
proportionality and direct original binary64 bits, keeps 0-ULP expectations,
and proves actual underflow/overflow/collision inputs separately.

## Baseline procedure and scope

The first commit contains only the 20-case fixture, independent checker,
10 direct/shared/document XCTest methods, this record and a focused Linux
workflow. Product Sources remain unchanged. Actual baseline results are pending
at that commit and must be saved before implementation.

```sh
python3 script/test_general_conic_reference.py --self-test
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift test --parallel --filter GeneralConicIntersectionTests --xunit-output artifacts/general-conic/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_general_conic_reference.py
```

Independent failures do not block the helper or raw-evidence steps, while the
job retains its actual failed conclusion. Source SHA/fingerprint, original
XML, original request/reply transcripts, binaries/resources, dependency checks
and all diagnostic bytes are retained.

## Existing mature backend

The repository already fixes FLINT 3.6.0 and links it in the shared native
engine. The reviewed public source is tag v3.6.0 at commit
`8d5454b96761fafe4d5a9da76a369a602f500f49`.
[UpstreamSources.json](Evidence/GeneralConicIntersections/UpstreamSources.json)
records the exact source blobs/hashes for rational resultants, QQbar roots and
bounded algebraic multivariate evaluation. This read-only review is not
evidence of a new actual library call. A later native ABI run must verify that.

The planned narrow addition constructs all real algebraic coordinate roots,
substitutes their finite candidate pairs into both original equations exactly,
and projects only after identity and ordering decisions. Existing exact
reductions remain first. No formula editor, arc membership, GeometryDocument
construction, area/perimeter implementation, version, physical acceptance or
release condition is changed by this baseline.

A missing/limited result remains explicit; no partial intersection list is
accepted as complete. Native macOS, packaged helpers, UI, physical acceptance
and final acceptance of every original requirement remain separate.

## Actual original baseline and isolated fixture correction

Commit `b3d639516ac01bfeafb55cb58d39a910de2c4a2f` ran as
[53004581751](https://github.com/airanluo-dot/Axiom/actions/runs/53004581751),
[job 164118933108](https://github.com/airanluo-dot/Axiom/actions/runs/53004581751/job/164118933108).
It **failed**: 10 XCTest methods, 4 passed and 6 failed (7 original assertion
failures), with no error or skip; CLI and MCP each passed 5/20. The 15 independent
reference controls and both locked-dependency checks passed. The run actually
restored its exact native-math cache key; it executed Swift 6.2.4 on Linux x86_64.
It is not a Darwin or native-app result.

[Before/Summary.json](Evidence/GeneralConicIntersections/Before/Summary.json)
records the immutable source/fingerprint, original request/reply results,
XML, dependency logs and complete original job log. All eight present framed
members were reconstructed and their original byte counts and SHA-256 hashes
verified. Missing native ABI and prior-control receipts remain explicitly
missing; those commands were not scheduled in this baseline. The artifact API
metadata is retained separately from member verification; its ZIP was not
independently downloaded in this recovery.

The 15 unsuccessful requests include **14 mathematical/capability-contract
failures and one fixture-schema failure**. The stored-document JSON omitted
`GeometryNode.label` on both original nodes. Codable requires this field even
though the Swift initializer supplies a default. Both helpers returned the
original missing-data error before intersection evaluation. The correction adds
only `label: ""` on those two nodes plus a preflight check. The original fixture
and checker remain saved verbatim under Before. All 20 IDs, original conic bits,
reference mathematics, counts, range/collision expectations and 0-ULP bounds
remain unchanged. A corrected baseline is still required against unchanged
product Sources; this documentation does not claim that baseline has passed.

## Corrected baseline on the identical product tree

[Run 53006008764](https://github.com/airanluo-dot/Axiom/actions/runs/53006008764)
executed `2d5e7d158c812145ddd50db0b42dcae44020b473` with the same
`fa70b4463447e82d9d86b47fdab7e109c256f712` product Sources tree. It again
**failed**: 4/10 XCTest methods passed, 6 failed (7 assertions), and both actual
helpers passed 5/20. Independent controls remained 15/15. No tolerance,
mathematical expectation, source coefficient, operation or case ID changed.

The corrected stored-document request now decodes and reaches shared geometry.
It returns four points, but its positive x coordinate differs from the independent
single-rounding reference by one ULP. The other 19 pass/fail outcomes are unchanged.
This separates the initial schema error from the now-reproduced document math
failure. [BeforeSchemaCorrected/Summary.json](Evidence/GeneralConicIntersections/BeforeSchemaCorrected/Summary.json)
and its original XML/results/log preserve this distinct run. Neither baseline
claims a product fix, native macOS execution or requirement acceptance.
