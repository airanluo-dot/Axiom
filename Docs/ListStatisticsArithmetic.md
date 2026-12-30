# Shared list statistics and binary64 range

This change addresses the actual Build 49 failures recorded in
[`Evidence/Build49-Scope-Audit-3.json`](Evidence/Build49-Scope-Audit-3.json):
`stdevp([1e-200,3e-200])` returned zero, the `1e200` version failed even
though its standard deviation is representable, summary variance silently
became zero, and expression quantile disagreed with the numerical operation
at `[-1e308,1e308]`.

## One arithmetic implementation

`AxiomMath.ListStatistics` implements real-list means, centered moments,
mean absolute deviation and Hyndman–Fan type 7 quantiles. Expression reducers
and `AxiomNumerics.Statistics` call this implementation. It uses the already
linked GMP-backed `Rational`, including the original rational observations.
Stored binary64 values are lifted with `Rational(exactBinary64:)`, preserving
their actual bits rather than substituting a short decimal spelling.

For an origin `o` and offsets `d_i = x_i-o`, the centered sum of squares is
`sum(d_i²) - sum(d_i)²/n`. These operations are exact, so the subtraction
cannot lose a small spread near a large translation. Population and sample
variance divide this quantity by `n` and `n-1`, respectively. A sample
variance or standard deviation still requires at least two observations.

For a non-square variance, standard deviation is rounded directly from the
original rational variance by `Rational.roundedBinary64(squareRoot: true)`.
This uses the existing MPFR bounded rounding operation. It never first
rounds the variance to binary64. An exact rational square root uses GMP's
existing integer square-root-and-remainder operation on the numerator and
denominator, only when the source observations were exact.

Quantiles use `h=(n-1)p` and exact convex interpolation between the adjacent
order statistics. They do not form an overflowing binary64 difference of
large opposite endpoints. Median retains the same type 7 result at `p=1/2`;
an odd-sized expression median continues to return its selected observation.

## Result representation

Expression `variance`, `var`, `varp`, `mean`, `mad`, `quantile`, and `quartile`
can return exact rational results for entirely exact inputs. This extends
the exact result already used by mean and median; it is a deliberate
representation change from the previous always-approximate variance and
quantile results. `stdev` and `stdevp` return an exact result when their
exact source variance is a rational square. Otherwise they return the
native rounded real value. Approximate source observations remain
approximate even if their lifted rational variance happens to be a square.

`StatisticalSummary.populationVariance` is now optional, as
`sampleVariance` already was. Population and sample standard deviations are
independent stored optional values and are encoded in JSON. `notes` explains
missing values. A nonzero variance below the smallest nonzero binary64
magnitude or above the largest finite magnitude is omitted, while a
representable standard deviation remains available. Exact zero variance
continues to encode zero. A singleton's missing sample moments are explained
as insufficient observations, not as a range error.

`StatisticalRounding` is shared with the existing distribution-summary
projection. Its range policy and distribution note wording are unchanged:
it checks the mathematical magnitude before rounding, distinguishing
nonzero out-of-range values from zero. Scalar expression operations that
cannot return an exact result report an explicit representation error
instead of returning a false zero or infinity.

Old variance-only JSON summaries still decode. Their deviations are
reconstructed using the previous square-root behavior when none of the new
fields are present. The original observations are unavailable in such an
old summary, so decoding cannot repair a historical variance that was
already recorded as zero. New summaries never use this compatibility
fallback to fill an intentionally omitted deviation.

Other summary fields retain their existing required binary64 types. A sum,
mean or quartile outside that representation still causes an explicit error
for the summary, rather than fabricating a field value. The table UI consumes
mean, median, extrema and optional sample standard deviation; it had no
nonoptional variance dependency. Machine outputs have no separate fixed
summary schema that assumes nonoptional variance.

## Limits and verification

Exact intermediates retain the engine's 100,000-decimal-digit budget. A
native approximate conversion additionally retains its existing 4,096-byte
integer and 32,768-bit MPFR budget. Cancellation is checked between
observations and before/after native conversions. This module does not
replace regression, covariance, weighted-distribution accumulation, or
inference algorithms.

Focused regressions are in `ListStatisticsScalingTests` and
`ListSummaryScalingTests`. They cover exact tiny/huge moments, sample and
population deviations, preserved approximate identity, adjacent exact
integers above binary64's integer precision, subnormal observations, the
largest finite symmetric endpoints, true zero, insufficient sample size,
type 7 interpolation, legacy JSON decoding, and cancellation. The numerical
constants for two-point deviations were independently obtained with Python
`decimal` at 1,400 digits using both exact decimal inputs and
`Decimal.from_float` for stored binary64 inputs. The two-point identities
also provide analytic references: population SD is `|b-a|/2`, sample SD is
`|b-a|/sqrt(2)`.

The parent development process runs the unified Swift suite and actual
CLI/MCP checks. This document describes the implementation and reference
design, not a claim that a new native or physical acceptance run has passed.
