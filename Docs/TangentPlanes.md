# Tangent-plane membership and numeric scale

The shared `plot3d` operation with `kind: "tangent"` constructs a plane at a
specified point of an implicit scalar surface. The request must supply a point
on the original surface. It does not project a nearby point onto the surface.
The existing result fields remain `point`, `normal`, `basisU`, and `basisV`.

## Why an absolute residual is insufficient

For every nonzero constant `c`, `c*(z-1)=0` describes the same plane. A test such
as `abs(F(p)) <= 1e-7` admits the origin after multiplication by `1e-8`, although
the origin is one unit from the plane. An absolute gradient threshold similarly
rejects a valid point when the equation is multiplied by `1e-20`. Neither test
describes the geometry independently of the equation's numeric scale.

The implementation in `Sources/AxiomAutomation/PlotOperations.swift` therefore
uses the existing shared mathematical engine in this order:

1. Preserve every supplied finite binary64 coordinate and scalar binding as its
   exact represented rational value. JSON `1/3` represented as a binary64 number
   is not the exact mathematical fraction `1/3`; it does not satisfy `3*z=1`.
   Equal represented coordinates and document bindings still agree exactly.
2. Evaluate the original, unsimplified scalar residual and decide whether it is
   zero using the existing exact rational provenance and outward MPFR interval
   evaluator. The decision precedes differentiation. A denominator hole or an
   invalid eager user-function argument cannot disappear because a derivative
   no longer refers to that subexpression.
3. Compute the three symbolic partial derivatives with the engine's established
   rules and domain restrictions. Establish that their squared norm is positive.
   A zero gradient does not certify a unique tangent plane by this method. This
   includes `z^2=0` at the origin: the zero set is a plane, but its given defining
   function has a zero gradient there. The operation reports that limitation.
4. Normalize the gradient in the shared high-precision evaluator, before any
   binary64 projection. The norm uses an explicit built-in square root, so a
   user-defined function named `sqrt` cannot change its meaning. Each component
   uses the evaluator's adaptive binary64 projection, rather than a fixed number
   of fractional decimal places. A small component such as `1e-300` must survive
   when representable; printing 24 or even 256 fractional places cannot do this.
5. Construct the orthogonal basis using the existing scaled `Point3D.normalized`
   implementation in `Sources/AxiomPlot/Plot3D.swift`.

The shared expression source serializer preserves parentheses around a power's
base. This matters both for the original surface and for squared derivatives:
`(-z)^2` and `(-1)^2` cannot become `-z^2` and `-1^2` when passing the existing
syntax tree into the precision evaluator. Nonintegral rational atoms already
carry their own parentheses, including when used as a division denominator.

The membership and nonzero-gradient decisions are mathematical checks for the
represented inputs. The returned direction and basis are binary64 numerical
coordinates. Multiplying the equation by a negative constant reverses the
oriented normal while describing the same geometric plane.

## Limits and failure meanings

The existing parser, symbolic work budgets, cancellation checks, high-precision
work budget, and supported real elementary functions still apply. Unsupported
symbolic derivatives are not replaced by a numerical claim of differentiability.
An unresolved interval comparison reports `non_convergence`: it does not prove
that the point is outside the surface, or that no geometric tangent exists.
Original domain errors and resource limits propagate as their existing typed
errors. A known nonzero component outside the binary64 output range cannot be
silently represented as an exact zero.

Strict membership intentionally rejects an approximate point whose represented
coordinates do not satisfy the equation, even if it lies very close to the
surface. A future projection operation would need a separate contract describing
its changed point and convergence; this operation does not perform one.

## Lower-level callback API

`MeshSampler3D.tangentPlane(at:gradient:)` accepts an independently established
finite, nonzero gradient. It builds a basis without imposing an absolute gradient
threshold. Its caller is responsible for domain, membership, and differentiability.

The pre-existing `tangentPlane(at:step:function:)` callback overload remains a
central-difference estimate for the level set through the supplied point. It
does not assert that the level equals zero or prove differentiability from a
finite set of samples. It now checks the center as well as the six neighboring
samples, and carries binary exponents separately while taking differences and
dividing by sample spacing. Opposite-signed large samples and subnormal sample
spacing therefore need not overflow or underflow before normalizing the direction.

If the callback has already rounded all changes to zero, the sampler reports an
unresolved gradient. It cannot recover discarded callback precision or distinguish
every singularity from cancellation. The equation-based automation operation uses
the verified symbolic path above rather than this callback estimate.

## Focused verification

`TangentPlaneScalingTests` checks analytic plane and sphere normals across large
and small equation scales, significant small normal components, exact input
coordinates, genuinely nonzero cancellation residuals, original domain holes,
unused function arguments, custom-function dispatch, angle mode, zero gradients,
nondifferentiability, resource errors, and cancellation.
`ExpressionSourceRoundTripTests` independently checks unary and negative constant
power bases, nested powers, rational bases, and rational division denominators.

`TangentPlaneNormalizationTests` checks the lower-level gradient and callback
contracts, including overflowing sample differences, subnormal spacing, center
domain validation, and an explicitly unresolved underflowed callback.

Run these through the repository's coordinated Swift test process:

```sh
swift test --jobs 2 --filter 'TangentPlaneScalingTests|TangentPlaneNormalizationTests|ExpressionSourceRoundTripTests|PlotTests.testTangentPlaneAndCrossSection'
```

This document describes the implementation and intended checks. Passing results
must be recorded from the actual test run and CLI/MCP evidence; writing the tests
does not establish that they passed or replace native acceptance.
