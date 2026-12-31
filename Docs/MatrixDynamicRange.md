# Matrix elimination across extreme units

In the [original four-request probe](Evidence/Cloud-MatrixRange.zip),
both helpers reported a unique solution with maximum residual 1 for
`[[2^-1022,2^1023],[2^-1022,0]] * x = [0,1]`. One inverse entry also became
zero. The correct second coordinate is −2⁻¹⁰²³. The probe used the actual
[2803121](https://github.com/airanluo-dot/Axiom/commit/280312120778bf8faffed1f6fb0e36e71fdd11a5)
helpers and the reference functions from the
[isolated diagnostic](https://github.com/airanluo-dot/Axiom/commit/e72848b22d1ea70ec298fb6df8ca12449648eec8).
The first remote diagnostic had a shallow checkout and never ran those
requests. Its log is preserved separately. The scalar sine case is tracked
independently.

Power-of-two equilibration gives first-column exponents −1022 and 1023
in this example. Dividing the smaller entry by the pivot gives 2⁻²⁰⁴⁵.
Rounding that multiplier to binary64 removes the right-hand-side correction
before it can be restored to the original units.

A nonzero quotient or product outside the normal range, or a nonfinite row,
now triggers a replay from the original binary64 bit patterns. The fallback
uses GMP rationals and the existing exact matrix work budget. It compares
each row-normalized pivot against the supplied tolerance times the original
column maximum in the same units. Inconsistent rows are identified before
projecting solution coordinates. Rank and column-space selection can succeed
even when a full reduced matrix could not be represented. Only required
coordinates are rounded with MPFR. An out-of-range nonzero output raises an
error. This does not certify the accuracy of every ill-conditioned input.

Regenerate the fixed corpus with `python3 script/generate_matrix_range_reference.py`.
The generator checks representability of each rational cofactor and solution
before emitting the fixture. After building both tools, run
`python3 script/test_matrix_range_reference.py`. The verifier independently
multiplies the reported inverse in both orders and evaluates the original
equations as fractions. It uses no tolerance in these identities.

The first object-only MCP reader misread 30 determinant responses. Their
scalar envelope is now required explicitly on these inputs, with a separate
comparison to the JSON text. The two original baseline runs in the archive
have byte-equivalent decoded responses on all 240 requests. Both readers
identified the same 16 inverse errors and 16 incorrect solutions.
