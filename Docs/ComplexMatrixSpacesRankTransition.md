# Explicit rank capability assertion upgrade

The historical RREF source 88bc23c40908e6e3b7d797db02e2517d6140d964
completed its original 31 protocol cases and 15 new methods without changes.
Its permanent original evidence is linked from ComplexMatrixRREF.md.

The later space baseline 240b644b5df4e241af3e14e2ace2e79c1766f1a1
still has that product behavior: nonreal rank is unsupported. Its new
48-request rank/space corpus passed only 4/48 on each real helper and the
16 new API methods had 14 failures. All old 62 methods and the old RREF
31/31 passed. The original RREF fixture and test source bytes are preserved
in Docs/Evidence/ComplexMatrixSpaces-Before-240b64-OriginalRREF.json and
Docs/Evidence/ComplexMatrixSpaces-Before-240b64-OriginalRREFTests.swift.txt.

Product commit f2b63c6a7c63e99b3691281c8cbd03a8feb9e6b2 implements rank
and vector spaces by reusing the exact certified Gaussian row reduction.
The following separate assertion change makes the former missing capability
a positive mathematical requirement:

- Case ID nonreal-rank-remains-explicit is retained, as is its exact
  structured request rank(matrix([[i,1,0],[-1,i,0]])).
  Its result must now be the exact integer one. The structured envelope
  keeps exact=false because its input provenance contains complex values.
- The corresponding original method
  ComplexMatrixRREFTests.testOtherUnimplementedComplexOperationsRemainExplicit
  now requires rank(matrix([[i,1],[-1,i]])) to equal .integer(1).
  Its unchanged nonreal eigenvalue assertion still requires unsupported.

In both inputs the second row is i times the first, and the first row is
nonzero, proving rank one. The new independent 48-case checker also
derives this result using Fraction arithmetic and canonical rank identities.
No expected answer is fed into the product request.

Every other original RREF case, case ID, input, tolerance and zero-ULP
budget is unchanged. The 48 new cases and 16 new methods are frozen.
The collector compares exact raw source bytes and allows only the two
documented rank-assertion changes in the earlier corpus. A single check
never accepts both unsupported and a successful rank.
