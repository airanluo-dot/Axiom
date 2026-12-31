# Discrete distribution validation

Source base: `d5449b742acfb1978ccf52115c8a36a862aa8496` (Build 64), continuing the existing main history. The first checkpoint adds fixed references and a focused Linux workflow; it does not change product implementation or claim that any reference has passed.

## Existing public capability and contract

The engine already constructs `discretedist(values[, weights])`, stores the original finite binary64 lists, and routes distribution properties through the shared AxiomNumerics backend. The CLI/MCP `distribution` operation also accepts `discrete` and `discretedist`. This work preserves those routes.

[Desmos Probability Distributions](https://help.desmos.com/hc/en-us/articles/360022401451-Probability-Distributions) explicitly specifies optional custom weights, equal weights when omitted, and automatic normalization. It specifies single-bound CDF as P(X <= x) and the nearest-integer input convention for discrete PDF. [Random](https://help.desmos.com/hc/en-us/articles/25261997911181-Random) describes scalar and count-based distribution sampling. These are published mathematical contracts, not calls to a Desmos calculation service.

The existing Axiom choices are retained: repeated values contribute combined mass; zero-weight entries do not belong to positive-mass support; interval CDF includes both endpoints; inverse CDF uses the first positive-mass support point whose cumulative mass reaches the requested probability. At p=0, it returns the minimum positive-mass support point; at p=1, the maximum. The p=0 rule is an explicit finite-support endpoint extension. The cited public documentation does not separately resolve all these boundaries.

`.pdf` retains its existing input rounding convention, including on noninteger custom support; `.pmf` evaluates the actual support point. Empty/mismatched data, negative or all-zero weights, nonfinite inputs, and invalid probabilities remain errors. Axiom's reproducible seed contract is its own additional capability.

## Fixed independent references

`Docs/ValidationCases/DiscreteDistribution.json` records elementary exact probabilities and rational threshold inequalities. The checker performs final scalar rounding with Python Fraction, not Axiom's implementation, and preserves actual raw CLI/MCP transcripts, binary hashes, source fingerprint, executable version, and errors through the existing shared reference harness.

The initial probes include finite equal weights whose binary64 total overflows; cumulative sums that lose a positive final atom; a median threshold between 2^53 and 2^53+1; small masses lost during normalization; exact probabilities immediately above a jump; original PDF/PMF conventions; duplicate/zero weights; lists produced by bindings and arithmetic; and real sampling through both interfaces. A symmetric discrete distribution separately checks a finite standard deviation whose variance cannot fit binary64.

These fixed mathematical expectations are not claimed Desmos execution results. Sampling support/cardinality checks are not a statistical proof of a random distribution.

## Execution and acceptance status

The root environment is offline. No local command, native build, new Swift test, or helper execution was run before this source checkpoint. The dedicated push workflow uses the repository's existing pinned checkout/cache/artifact actions, Swift 6.2 Ubuntu container, locked arithmetic check, and SwiftMath verification. It builds the real helpers before executing the fixed references. A baseline mismatch must make that workflow fail while retaining its receipt; it must not be relabeled as a passing product test.

All original 358 requirement identities and final acceptance remain pending. DIST-008 remains subject to real validation; this checkpoint changes no coverage or release status.
