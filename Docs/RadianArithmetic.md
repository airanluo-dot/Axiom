# Radian values and symbolic turns

A numeric variable represents the actual binary64 number supplied to the
engine. A finite positive binary64 number is rational. It cannot be an
integer multiple of π. For example, the binary64 approximation of π multiplied
by 2⁵⁰ equals the integer 3537118876014220. Its sine is about
−0.13744648822779856. Taking the remainder against a rounded π before
computing sine had incorrectly returned zero and made the reciprocal fail.

The ordinary numeric path now delegates range reduction to the platform
trigonometric library, preserving signed zero. Exact rational values keep
the existing native evaluation. For a direct affine expression qπ + r,
Axiom recovers the rational coefficients from the evaluated expression's
scope. Literal π and τ, explicit standard constants, actual scalar arguments,
and overrides are distinguished before interpreting the expression.
The coefficient and offset are reduced separately with FLINT/Arb. Angle
addition precedes the final MPFR projection. For example,
`tan(pi/2-1e-30)` is about 10³⁰, whereas `tan(pi/2)` is undefined.

The optional source analysis only visits supported arithmetic over known
values. The selected graph evaluator inspects its populated cache. It cannot
execute a callback, inspect an inactive branch, or substitute a mathematical
constant for a variable with the same name. Ordinary evaluation still checks
the argument's original arithmetic first. Unsupported symbolic compositions,
including opaque function results and values already materialized as
binary64, use numeric semantics. These rules do not preserve arbitrary
symbolic information across a document's numeric value boundary.

## Verification

Run `python3 script/test_native_math.py`, then
`python3 script/test_scientific_native.py`. The latter also checks the
explicit `pi:` C operations and invalid argument contracts. After building
both helpers, run `python3 script/test_radian_reference.py` and
`python3 script/test_scientific_functions_reference.py`.
The [fixed inputs](ValidationCases/Radians.json) retain the original real
and exact large integer, near-axis values, shadowing, signs, huge arguments,
genuine poles and rational offsets. The development-only generator uses
mpmath 1.3.0 at 480 and 650 decimal places. Exact source calculations require
the nearest binary64 result, and ordinary double functions allow up to two
ULPs. Zero status must always match.
