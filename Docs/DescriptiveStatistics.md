# Descriptive statistics

For formula lists, exact input remains rational. Each approximate observation
enters the same arithmetic with its original binary64 bits. The result retains
its approximate provenance. For example, both coordinates in
`cov([1e400,2e400],[1e-400,2e-400])` exceed the range of at least one
binary64 operation, but the sample covariance is exactly 1/2. A mixed sum such
as `total([1e100,cos(0),-1e100])` is an approximate 1.

Sample and population covariance divide the centered cross product by n−1 and
n, respectively. Pearson correlation uses the sign of this product and the
square root of its exact squared ratio. Even when the squared ratio would
round to zero, its square root can still have a representable value. Spearman
correlation assigns each tied group its mean one-based position before applying
the same Pearson operation. A constant coordinate makes correlation undefined.
Paired inputs must have the same number of values. The exact arithmetic budget
is 100,000 decimal digits in either part of an intermediate rational.

The five entries of `stats(L)` are the minimum, lower quartile, median,
upper quartile and maximum. Quartiles use linear interpolation at zero-based
position p(n−1). Only the requested order statistics are evaluated. The
structured `statistics` summary additionally reports moments, sample sizes
and range diagnostics.

Run `python3 script/test_descriptive_reference.py` after building both
helpers. Its independent Python Fraction, Decimal and statistics calculations
include ties, translations, extreme scales, cancellation, invalid inputs and
the document's previous-result context. See the [case ledger](Evidence/Cloud-Descriptive.json)
and [actual protocol exchanges](Evidence/Cloud-Descriptive.zip).
