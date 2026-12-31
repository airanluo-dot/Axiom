# Preserve final density scale through intermediate underflow

## Reproduced failures

The retained actual Build55 executable loses a representable positive density
when it exponentiates a small unscaled density before applying a large inverse
scale. For example, the normal distribution with mean0,standard deviation1e-300
at4e-299 returned zero; the independent value is approximately1.46327e-48.
The same error occurs through both the structured distribution operation and
the typed `normaldist(...).pdf(...)` expression. A Cauchy distribution with
scale1e-300 at1e-100 returned zero instead of approximately3.18310e-101; an
exponential distribution with rate1e300 at8e-298 similarly erased its final
approximately3.66787e-48 density.

`Evidence/DistributionDensity-Build55-Before.json` retains actual commands,
version55,executable hashes,stdout/stderr and both protocol replies. It passed
44/70 entry-point checks in each protocol. These are35 distinct fixed cases
through two entry points, not70 different mathematical cases.

## Shared numerical change

`Distribution.density` combines the normal/exponential scale with the
logarithm before the final exponential when an ordinary intermediate would
lose the final scale. The normal path retains its accurately rounded ordinary
unscaled-density division whenever that intermediate is normal. The location-scale Student density
uses a logarithmic absolute difference, preserving a finite logarithm even
when its standardized coordinate or subtraction overflows. Its positive
degree normalizer uses the gamma recurrence near zero so a representable
subnormal degree is not lost by dividing it by two before calling gamma.

The gamma density forms `log(x)-log(scale)`, avoiding an underflowed quotient
inside a logarithm. The F density uses the algebraic beta-ratio identity with
two weighted `log(1+exp(t))` terms. It avoids both an overflowing ratio and
the subtraction of separately huge terms. A weighted softplus combines the
weight in logarithmic form below the normal exponent range; the omitted
log1p correction there is smaller than the least normal binary64 value.

The existing parameter validation,support endpoints,unbounded-density errors,
CDF,survival and quantile policies remain. Zero remains valid when the final
density genuinely rounds to zero or lies outside the distribution support.
No fixture value is used by the product, and no product dependency is added.

The formulas were checked against the NIST Engineering Statistics Handbook:
[normal](https://www.itl.nist.gov/div898/handbook/eda/section3/eda3661.htm),
[Student](https://www.itl.nist.gov/div898/handbook/eda/section3/eda3664.htm),
[exponential](https://www.itl.nist.gov/div898/handbook/eda/section3/eda3667.htm),
[gamma](https://www.itl.nist.gov/div898/handbook/eda/section3/eda366b.htm) and
[F](https://www.itl.nist.gov/div898/handbook/eda/section3/eda3665.htm).

## Independent verification and limits

The35 fixed values in `ValidationCases/DistributionDensityScaling.json` were
generated independently from the closed-form densities using the already
pinned development-only mpmath1.3.0. Inputs are the exact stored binary64
values;1000 and1200 decimal-digit runs must agree on the final rounded value.
The generator does not read Axiom outputs. Existing dependency provenance and
licenses remain in `ThirdParty/development-reference-tools.lock.json`.

The new XCTest methods and existing density-tail/moment methods passed in an
18-test targeted run together with the separate small-eigen tests. Actual
CLI/MCP now each pass70/70 structured/expression checks, with no verification
issues. Existing assertions were not relaxed. Every nonzero reference requires
a positive result; the fixed relative tolerance is3e-12, with at most two
least-subnormal steps for subnormal comparisons. Exact final zeros are checked
as zero. Raw results are indexed by `Evidence/DistributionDensity-Shared-Results.json`.

```sh
python3 script/generate_distribution_density_reference.py
swift test --filter 'DistributionDensityScalingTests|DistributionTailTests|DistributionMomentScalingTests'
python3 script/test_distribution_density_reference.py --binary-dir .build/debug
```

This verifies the selected scale-loss cases, not all special-function accuracy
or complete distribution acceptance. General extreme-shape gamma/beta
conditioning,full native execution and original product acceptance remain
separate requirements. No physical Mac or UI result is inferred from Linux.

## Integrated precision regression retained

The first full Build57 attempt ran924 XCTest and58 Swift Testing, with one
original XCTest failure: `NumericalBoundaryTests.swift:47` required a centered
normal density with standard deviation1e308, multiplied by1e308, to match
0.3989422804014327 within3e-15. The all-log path returned0.39894228040141283.
The fix retains ordinary normal-density division when its intermediate remains
normal and uses the combined logarithm only across the problematic range.
The original expected value and3e-15 assertion are unchanged. Nine targeted
boundary/density tests and the70/70-per-protocol reference rerun passed before
the complete final Build57 validation. Its archive retains the original failed
full-run log, XML and the targeted recovery log.
