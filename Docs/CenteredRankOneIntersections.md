# Circles and centered rank-one conics

This change concerns GEO-005, GEO-006, GEO-009 and GEO-013. It extends the
shared exact intersection path for a pair of parallel lines centered on a
circle or the supporting circle of an arc. The original general-conic and
closed-arc requirements remain in force.

## Observations on Build 62

The original CLI and MCP both returned two points for

```text
intersections(circle((0,0),1),conic(1,2,1,0,0,-2e-20))
```

Here (x+y)² = 2×10⁻²⁰. The two distinct lines each cut the circle twice.
All four points remain distinguishable after binary64 projection. The
earlier exact resultant path could count roots of an irreducible quartic
but could not supply these coordinates. Its numerical fallback merged
nearby solutions. The corresponding first-quadrant arc request returned
an unsupported-operation diagnostic despite an empty intersection. The
same issue also occurred in the range between 10⁻¹⁶ and 10⁻¹⁸.

[Original probe and verification transcripts](Evidence/CenteredRankOne-Build62-Before.zip)
contain the 9 initial requests and a separate fixed suite. Both frozen helpers
passed **15/45** on the latter, with no verification issues. The archive
SHA256 is `d309f80692aa9160faeacae4178c4d8067d9b2cfc3358d7f3cdf9c7b1981b500`.

The copy was made from a modified checkout at
`8b72d51a6b691cd8f1cc1c64a9916885b2baf0ca`. The matching integrated source
is `986acd3a4b73ebabf40b55814bbf213c1c6005c0`, fingerprint
`13e8ce8dc752d889cb1fbfc9a4e02649cdb6afcd01b901b4ef513f8de111b9ea`.
The executable and resource hashes match that source's
[recorded receipt](Evidence/Cloud-QuadraticProjection.zip). The snapshot
also verifies its three shared native libraries and actual Linux loader paths.
The later checker worktree fingerprint is recorded separately.

| Frozen helper | SHA256 |
|---|---|
| axiom | `d40e2abb1b075537576e15fa6241a503480d14ad65d6e8627d4e070869e9dece` |
| axiom-mcp | `356f9e55ab19e2335ee111521439413d23f914db8765ed8c1d6d333c9b7a137f` |

## Exact reduction

Write the quadratic as Q(x,y) = Ax² + Bxy + Cy² + Dx + Ey + F. The new
reduction requires 4AC = B² and both components of ∇Q to vanish at the
circle center. All three checks use the exact supplied rationals or the
exact dyadic values of binary64 inputs. No tolerance participates.

Translate by the center to a displacement z. Divide by the diagonal
coefficient of larger magnitude to get (n·z)² = k, where one component
of n is 1 and the other has magnitude at most 1. Put s = n·n and
let p = (−nᵧ,nₓ). Then n and p are orthogonal, both with squared length s.

```text
z = u n + v p
u² = k / s²
v² = (s r² − k) / s²
```

A negative square gives an empty intersection. Zero contributes one
choice, and a positive square contributes both signs. The invertible
coordinate change makes these choices distinct. It handles a repeated
line through the center and a pair of tangent lines without duplicates.
A common negative or extreme coefficient scale cancels exactly.

Each coordinate can now contain two independent square roots. GMP
integer square roots first fold rational terms and identify equivalent
quadratic fields. When a second radical remains, the sign of
a + b√d + c√f follows from the signs of t = a + b√d and c. For opposite
signs, compare t² and c²f in the original quadratic field. This preserves
exact coordinate order, half-plane classification and cross products with
rational endpoint directions. Raw-radian directions use the existing
bounded outward trigonometric evaluator. Unresolved comparisons propagate
an error.

The original closed-arc test runs before coordinate projection. A pair can
straddle an arc boundary yet display at exactly the same point. A singleton
requires actual equality with its boundary. If both mathematically distinct
intersections survive filtering and cannot be represented distinctly,
the existing representation error remains mandatory.

This reduction introduces no library or ABI. It uses the existing locked GMP
and MPFR arithmetic. It leaves off-center quadratics, general ellipses and
other conics on their established paths. In particular, the unrepresentable
non-rank-one coefficient ratios in the existing irreducible-quartic fixture
still require an explicit diagnostic. The reduction is not a general quartic
root isolation method.

## Independent checks

[45 fixed cases](ValidationCases/CenteredRankOne.json) have SHA256
`c3ed96a640e22bae4fefee25611067bbaf3a1aeb96cef7191a11072c25ec5ac4`.
The Python generator substitutes each signed line into the original
circle equation, checks incidence on both loci and compares projections
at 160 and 240 decimal digits. The helper verifier requires exact rational
types where applicable, nearest binary64 coordinates with zero ULP slack,
the correct number and order of points, and honest error classifications.
The direct conic cases use their actual binary64 input and preserve the
requested tolerance. Only the input objects and expressions enter Axiom.

The Swift tests include opposite orientations, reversed arguments, translation
and JSON roundtrip, endpoint membership, raw-radian sweeps, coincident objects,
very close secants, exact tangencies, independent and equivalent radical fields,
and a non-rank-one regression. After the standard dependency checks, run

```sh
python3 script/generate_centered_rank_one_reference.py
swift test --filter 'CenteredRankOne|Conic|ArcIntersection|ElementaryIntersection'
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_centered_rank_one_reference.py
python3 script/test_factored_conic_reference.py
python3 script/test_conic_precision_reference.py
python3 script/test_arc_intersections_reference.py
python3 script/test_exact_geometry_reference.py
```

Use the identified native Swift test host on macOS. Source-specific integrated
validation and CI results belong in [DevelopmentProgress.md](DevelopmentProgress.md).
These frozen Linux baseline results do not constitute native acceptance.
