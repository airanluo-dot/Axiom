# Normal interval probabilities

The single-bound CDF and inverse-CDF corrections in
[NormalTailAccuracy.md](NormalTailAccuracy.md) leave a separate rounding problem
in the probability of an interval. This change covers finite normal intervals
in `Distribution.probability(from:through:)`, the structured `distribution`
operation with `op: "probability"`, and two-argument `normaldist().cdf(a,b)`.
It informs DIST-001 and DIST-010. Full statistical and Mac acceptance remain open.

## Reproduced failure on the existing Build 60

The [original receipt](Evidence/NormalInterval-Build60-Before.json.gz) preserves
both real process transcripts, all 35 request and reference pairs, and the
executable and resource hashes. The clean executable source inspected in that
receipt was `437573a67b0f74ffc5447e9f47a624e85883eb3b`, fingerprint
`ee2411cc2437a2fbdc9421588ad637ae8e7ee1e28c79a1efed4686cbc0c61364`.
The checker ran in a separate worktree based on `cdae074`. The unchanged
Build 60 CLI and MCP each passed **15/35**, with no harness issues.
The uncompressed receipt SHA256 is
`29c77e822e74b539b82888ce83e76197bb6c125a2c4ca56dae52ff321cda2399`.

Let u be the least positive binary64 value, 2⁻¹⁰⁷⁴. For a standard normal
distribution, independently computed upper tails at 38.46, 38.48 and 38.49
are approximately 1.32981486429u, 0.615771421898u and 0.418956181009u.
Rounding them separately gives u, u and 0. Subtracting those rounded values
changes which intervals appear to contain representable mass.

| Interval | Old CLI and MCP | Independent binary64 reference |
|---|---:|---:|
| [38.46, 38.48] | 0 | 5e-324 |
| [38.48, 38.49] | 5e-324 | 0 |
| [−38.48, −38.46] | 0 | 5e-324 |
| [−38.49, −38.48] | 5e-324 | 0 |
| [0, 4u] with standard deviation 3 | 0 | 5e-324 |
| [8, nextUp(8)] | 8.974636293744871e-30 | 8.974636293744809e-30 |
| [8, 9] | 6.219831985865866e-16 | 6.21983198586583e-16 |

The old short-interval quadrature could lose a result when normalizing its
width before accounting for density. At ordinary scales both quadrature and
the difference of separately rounded probabilities could miss the requested
binary64 rounding. An additional formula issue occurred before the distribution
received its bounds. `normaldist().cdf(0.9999999999999999,1)` returned zero
when separate approximations of a rational's numerator and denominator
converted the lower bound to 1.

## Implementation and limits

The new finite-interval C ABI in `Sources/CNativeMath/Normal.cpp` reuses the
existing MPFR 4.2.2 directed `erfc` enclosures. For an interval wholly to the
right of the mean, use survival at the lower endpoint minus survival at the
upper endpoint. Otherwise use CDF at the upper endpoint minus CDF at the
lower endpoint. For enclosures [a,b] and [c,d], the directed difference is
[a−d,b−c]. Intersecting it with [0,1] also normalizes a possible directed
negative zero. Both endpoints must project to the same nearest-even binary64
value. Working precision doubles from 128 through 4096 bits. Lack of agreement
raises a convergence error. MPFR flags are restored.

The public distribution still validates parameters and bound order, returns
zero for equal bounds, and delegates infinite endpoints to its existing scalar
CDF or survival operation. The narrow C interface accepts only finite operands.
The single-bound normal CDF, inverse CDF and other distribution algorithms keep
their existing code paths. The finite interval path trades the lower cost of
ordinary scalar arithmetic for one checked final rounding, including on narrow
and extreme intervals. No new runtime dependency is required.

The formula layer compares the original bounds before projection and passes the
typed values to the shared backend. Exact bounds use the existing GMP/MPFR
`Rational.binary64()`, using the general exact-source projection budget. Long
valid ratios retain exact domain and ordering checks before projection. If distinct original bounds collapse to a single
binary64 value, the backend reports `unsupported_operation`. A reversed interval
remains a domain error. This is a binary64 distribution contract. It does not
certify a result at unrounded exact endpoints or arbitrary-precision distribution
parameters.

## Independent references and checks

[NormalIntervalAccuracy.json](ValidationCases/NormalIntervalAccuracy.json) was
generated with mpmath 1.3.0 at 400 decimal digits. Each finite distribution
case was also checked at 550 decimal digits. The generator uses `erf` for
short central intervals and `erfc` for tail differences. It rounds subnormals
directly to integer multiples of u. The fixed references require the same
binary64 value through both real interfaces. Expected values stay out of the
product requests. The fixture SHA256 is
`6343d92ba8ba9a49ee192233956c5152cebeb2fe4feb8901c0a2d86360c995f8`.
The existing normal-tail fixture and its tolerances are unchanged.

[Direct native validation](Evidence/NormalInterval-Native-Validation.zip)
records Linux x86_64 execution on the isolated working tree at base
`cdae0740e0176ab8c3aa327830d89449126054b7` plus the changes in the receipt,
fingerprint `42fd08467c3b644e249d162c1a057309a00074c9a4a613411fc044788219dbf3`.
The actual normal C++ source SHA256 was
`a5d5a55ff3c2cd158e19b52fb90cc06d9404b4e15c12725a5c5d720476158ffb`.
The installed-library verifier checked hashes, loaded symbol locations and
versions with `GIT_TEST_ASSUME_DIFFERENT_OWNER=1`. The 26 interval results,
15 interval boundary and environment checks, and 26 concurrent interval calls
passed. The original 37 probabilities, 23 quantiles, 25 boundary and environment
checks and 60 concurrent calls also passed. A separate deterministic grid
compared 536 finite intervals against mpmath and found no differences in the
projected bits. Its script, inputs, results and library hash are in the archive.
This isolated validation did not run Swift, product helpers or macOS.

After the locked native dependency and SwiftMath checks, run the following
from the integrated source. The generator is needed only for independent fixture
regeneration. CI reads the fixed JSON and uses the Python standard library.

```sh
python3 script/generate_normal_interval_reference.py
python3 script/test_normal_tail_native.py
swift test --filter 'NormalInterval|NormalTail|DistributionTail|StatisticalValueBridge'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_normal_interval_reference.py
python3 script/test_normal_tail_reference.py
```

On the authorized Mac, run the same filter through
`python3 script/native_swift_test.py` with the prepared native environment.
The integrated test and CI records belong to their specific sources in
[DevelopmentProgress.md](DevelopmentProgress.md).
