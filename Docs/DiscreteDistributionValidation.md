# Discrete distribution validation

Source base: `d5449b742acfb1978ccf52115c8a36a862aa8496` (Build 64), continuing the existing main history. The first checkpoint added fixed references and a focused Linux workflow without changing product implementation. Its actual failing result is retained below.

## Existing public capability and contract

The engine already constructs `discretedist(values[, weights])`, stores the original finite binary64 lists, and routes distribution properties through the shared AxiomNumerics backend. The CLI/MCP `distribution` operation also accepts `discrete` and `discretedist`. This work preserves those routes.

[Desmos Probability Distributions](https://help.desmos.com/hc/en-us/articles/360022401451-Probability-Distributions) explicitly specifies optional custom weights, equal weights when omitted, and automatic normalization. It specifies single-bound CDF as P(X <= x) and the nearest-integer input convention for discrete PDF. [Random](https://help.desmos.com/hc/en-us/articles/25261997911181-Random) describes scalar and count-based distribution sampling. These are published mathematical contracts, not calls to a Desmos calculation service.

The existing Axiom choices are retained: repeated values contribute combined mass; zero-weight entries do not belong to positive-mass support; interval CDF includes both endpoints; inverse CDF uses the first positive-mass support point whose cumulative mass reaches the requested probability. At p=0, it returns the minimum positive-mass support point; at p=1, the maximum. The p=0 rule is an explicit finite-support endpoint extension. The cited public documentation does not separately resolve all these boundaries.

`.pdf` retains its existing input rounding convention, including on noninteger custom support; `.pmf` evaluates the actual support point. Empty/mismatched data, negative or all-zero weights, nonfinite inputs, and invalid probabilities remain errors. Axiom's reproducible seed contract is its own additional capability.

## Fixed independent references

`Docs/ValidationCases/DiscreteDistribution.json` records elementary exact probabilities and rational threshold inequalities. The checker performs final scalar rounding with Python Fraction, not Axiom's implementation, and preserves actual raw CLI/MCP transcripts, binary hashes, source fingerprint, executable version, and errors through the existing shared reference harness.

The initial probes include finite equal weights whose binary64 total overflows; cumulative sums that lose a positive final atom; a median threshold between 2^53 and 2^53+1; small masses lost during normalization; exact probabilities immediately above a jump; original PDF/PMF conventions; duplicate/zero weights; lists produced by bindings and arithmetic; and real sampling through both interfaces. A symmetric discrete distribution separately checks a finite standard deviation whose variance cannot fit binary64.

These fixed mathematical expectations are not claimed Desmos execution results. Sampling support/cardinality checks are not a statistical proof of a random distribution.

## Original failure and implementation checkpoint

The original source checkpoint `3749dfc5af6fde2a1f584f8d8adb72a0ffcc3a29` ran in
[focused Linux CI](https://github.com/airanluo-dot/Axiom/actions/runs/52918340643).
Both locked dependency checks and both actual helper builds completed. CLI and
MCP each passed 33 of the original 46 cases, with 13 mathematical/parameter
failures and no verification issues. [The complete receipt and original raw archive](Evidence/DiscreteDistribution-Build64-Before.json)
retain every failure, source fingerprint and executable hash. A separate
[read-only job](https://github.com/airanluo-dot/Axiom/actions/runs/52919684590)
verified the archive's original 28,361 bytes and SHA256 before preservation.

`DiscreteMeasure` now builds one bounded ordered table of positive weights
using the existing GMP-backed `Rational`. It keeps repeated support entries in
their stable original order, including signed-zero representations, and adds
all equal-point weights for mass queries. CDF, complementary CDF and closed
intervals sum before final MPFR projection. Quantiles compare the original
probability with exact cumulative weights; exact expression probabilities do
not first narrow to binary64. The two validation layers check that at least one
finite nonnegative weight is positive, without requiring a rounded total to fit
binary64.

The original 0c9f5cf values/weights binary64 boundary and serialized lists are preserved;
this checkpoint does not introduce arbitrary-precision support points or
weights. The exact probability entry has the existing 100000-digit limit.
The internal measure bounds its input table at the existing typed-list budget
of 100000 entries, with cancellation checks while building and querying it.
Ordinary input projection and the existing PDF rounding rules remain unchanged.

Sampling keeps `SimulationRandom.uniform()`, its midpoint-grid precision, seed
derivation and sample-count contracts. It prepares the cumulative table once
and maps those same draws with exact thresholds. It does not select zero-weight
entries or repeatedly sort the input for each draw. The four additional
structured CLI/MCP sampling cases pin the existing seed-zero stream, test
power-of-two weight scaling past a binary64 total overflow, exclude zero-weight
endpoints and exercise a zero sample count. The original 46 case objects are
retained unchanged. These fixed-stream checks establish deterministic
interoperability, not a general statistical acceptance claim.

Weighted first and second moments use exact finite data. The existing optional
moment projection is reused, so an out-of-range variance can be omitted with its
note while a finite standard deviation is still returned.

Nineteen new XCTest methods cover numerical boundaries, raw model round trips,
source lists, broadcast queries, actual structured sampling and document
save/reopen seed behavior. The first implementation run at
`0c9f5cf263127e4810678f19b0789068f7fcd2da` executed all nineteen additions
within 46 selected XCTest methods successfully. In
[that run](https://github.com/airanluo-dot/Axiom/actions/runs/52920970450),
the original 46 CLI/MCP reference cases also all passed. The workflow remained
failed: four newly added batch sampling fixtures incorrectly used
`arguments.operations` instead of the existing public `arguments.requests`
field and were rejected before sampling. The subsequent fixture correction
changes only those four request keys, retaining every mathematical expectation
and all original 46 case objects. The failed run and all four raw rejections are preserved in
[the first implementation receipt](Evidence/DiscreteDistribution-Build64-FirstImplementation.json),
with the original archive and executed XCTest XML.

## Independently executed corrected result

The corrected source `0d4bf2f6d8ddc323ff805e8cb4d8c992fdd67460` passed
[focused CI 52922179606](https://github.com/airanluo-dot/Axiom/actions/runs/52922179606).
The locked native arithmetic check and SwiftMath verification both succeeded;
the job then built the actual CLI and MCP helpers. All 46 selected XCTest
methods, including the 19 new discrete tests, executed without failure or skip.
Both helpers passed all 50 fixed references with `verificationIssues: []`.
The original 46 cases retained their exact case objects; the four additional
structured sampling requests now executed the existing public batch contract.

[The corrected receipt](Evidence/DiscreteDistribution-Build64-After.json) links
the full original archive, actual source fingerprint, executable hashes,
request/reply transcripts and XCTest case identities. A separate
[read-only verification](https://github.com/airanluo-dot/Axiom/actions/runs/52923149555)
checked the archive's 38,341 bytes and SHA256
`a2597bcaa5514d103c9d793412cbc3c929f4585407da872fc5a7bc1e6dd53c9a`
and parsed the real XCTest XML. The evidence is from Linux x86_64, not macOS.

| Actual source | CLI references | MCP references | Workflow result |
| --- | --- | --- | --- |
| `3749dfc5` | 33/46 | 33/46 | Failed: 13 original numerical/parameter cases |
| `0c9f5cf2` | 46/50 | 46/50 | Failed: 4 new malformed sampling requests |
| `0d4bf2f6` | 50/50 | 50/50 | Passed: corrected sampling requests executed |

The independently developed integration at
`74f65a51bf6b5b139c6eef54b017708114c7caad` retains these same first 50 case
objects and adds four malformed-envelope rejection controls. Preserve its
54-case fixture. Those four additional controls are outside this independent
50-case run and must use the integration's own source-matched evidence.

## Exact formula inputs

The shared finite measure now sorts the original exact or binary64 values
and retains the original index on ties. Equal coordinates occupy a contiguous
interval, so a mass query includes all their weights. The cumulative inverse
can still distinguish the first and last signed zero. An immutable tree of
exact subtree weights supports interval sums and quantiles without storing
a different long prefix denominator for each atom. It ignores zero weights
and checks cancellation and the exact intermediate budget.

A formula such as `discretedist([1,1+1e-30],[1,3]).pmf(1)` returns 1/4.
Rounding both coordinates first had returned 1. Quantile calculations now
compare the exact probability with the original normalized mass before
choosing a support point. The same measure supplies `discretecdf`,
`discretepmf` and `discretequantile`. Query arguments can broadcast.
Exact support, weights and inputs preserve rational masses and moments,
including a perfect-square standard deviation. Mixed inputs preserve
the original numerical data. See [wire compatibility](AgentAPI.md#typed-probability-and-inference-expressions).

For repeated draws, the measure converts each exact cumulative threshold
to the number of midpoint-grid variates at or below it. A binary search over
these integer counts avoids repeated divisions. The first 15 draws and
a longer run use the same open grid. A separate 32,768-sample CLI check
with the largest unsigned 64-bit seed matched an independent Python
Fraction implementation bit for bit on both earlier and integrated tools.
One observed Linux debug run took 0.433 s before and 0.093 s after, including
process startup and output. This single comparison gives no Mac speed claim.

## Validation and limits

[Commands](Evidence/Cloud-ExactDiscrete.json) and [raw evidence](Evidence/Cloud-ExactDiscrete.zip)
include the 158 exact-type checks, all 54 prior requests, original probes and
a failed malformed-input test. That test initially serialized both signed
zeros through NSNumber, which could remove both signs. Its correction passes
an unchanged typed negative zero alongside an intentionally positive preview
and requires rejection. The former real-only representation passed 3/158 on
the new exact-type suite. Many misses concern the newly required wire type.
The evidence does not count 155 distinct mathematical errors.

The numerical `distribution` operation still consumes binary64 coordinates.
Pass exact supports and weights as expressions when those bits are insufficient.
The typed entry limit is 100,000. A stored document re-evaluates its original
expressions, including the random seed. Native UI and final acceptance remain open.
