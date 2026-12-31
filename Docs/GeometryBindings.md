# Geometry and document mathematics

Geometry blocks use the document's existing `MathEngine` and dependency resolver.
A node may publish a `symbol`, distinct from its display `label`, and may replace
eligible stored literal parameters with `parameterExpressions`. These expressions
can refer to scalar definitions, functions, table data and other geometry symbols.
Conversely, ordinary definitions and graphs can use measurements such as
`C.radius`, `P.area`, `S.length`, `A.x`, or `theta.measure`. Forward references are
resolved together. Undefined names, duplicate bindings and cycles are errors;
there is no stale geometry fallback used for calculation.

For example, a circle node can contain:

```json
{
  "id": "circle",
  "label": "Circle",
  "symbol": "C",
  "construction": { "circleRadius": { "center": "origin", "radius": 1 } },
  "parameterExpressions": { "radius": "r/2" }
}
```

The node `origin` must exist in the same geometry block. With a document
definition `r=6` explicitly marked as a value definition, `C.radius` evaluates
to exact `3`. `x`, `y`, `z`, `r` and `rho` are plotting coordinate names, so an
ordinary unmarked `r=6` remains a polar-coordinate equation and does not create a
shared scalar. Use the native inspector's “定义变量 r” switch, a slider named
`r`, or this ordinary editable expression-block metadata:

```json
{ "kind": "expression", "source": "r=6", "isValueDefinition": true }
```

(The snippet shows the relevant fields; complete documents also contain the
normal block ID, enabled state and style.) Non-coordinate names such as
`radius=6` are recognized as definitions without the explicit switch.
Internal construction
references use node IDs, not labels. Public symbols share the document namespace;
they cannot silently replace another definition, variable, slider or table column.

## Typed mathematical values

`MathGeometryObject` is immutable, validated and Codable. Its `kind`, planar
`points`, `parameters`, optional angle unit and complete-turn count are readable
data. Points, segments, vectors and triangles reuse the existing typed point and
spatial values. Nested lists remain lists. Geometry objects cannot silently become
coordinate arrays or scalar numbers. Angles alone support scalar coercion, using
the unit recorded with that angle.

The shared mathematical functions include lines, rays, circles, polygons, arcs,
ellipses, hyperbolas, parabolas, general conics, ordinary and directed angles,
parallel/perpendicular constructions, bisectors, circumcircles, intersections,
gliders, measurements and explicit translation/rotation/reflection/dilation.
`arc(A,B,C)` passes through three points. `arcCenter(O,A,B,ccw)` represents the
legacy center/start/end construction explicitly. Circle and ellipse
`glider(object,t)` uses one full turn for an increase of one in `t`;
`gliderRadians` retains literal angular parameters used in existing files.

A named rotation that turns the axes of an explicit ellipse returns
an ellipse with the original semiaxes, the rotated center and a composed
direction in radians. It retains which endpoint corresponds to `glider(e,0)`.
For example, `perimeter(rotate(ellipse((0,0),5,4),(0,0),0.5))` measures
the same boundary length as the source. The identity image still follows
the existing coefficient path. A general quadratic supplied by its six
coefficients keeps its own measurement and range rules.

Line coefficients/intersections, polygon signed areas and rational similarities
of points, lines, rays, circles, polygons and source-defined arcs preserve their
supported rational values. Norms are exact when their square roots are rational.
General conic transformations currently use the numerical geometry backend and
return an approximate quadratic with stored binary64 coefficients. A common
scale is used when this keeps the exact coefficient ratios representable.
For example a factor of −3 can give the equation x² + 4y² = 36.
Manually rounding the coefficients 1/36 and 1/9 in the unscaled polynomial
describes a slightly different ellipse. Measurements
of that typed value use those actual coefficients. There is no hidden exact
conic-source field: even an exact ellipse followed by an exact dilation currently
crosses this declared numerical boundary. The original expression can remain in
the document, but the evaluated conic does not retain exact transformation
provenance. Complete nested exact conic transformations remain a limitation.
Trigonometric angles, the general conic numerical intersection fallback,
arc-through construction and the numerical constraint solver use binary64. Conversions reject
unrepresentable coordinates. Undefined, coincident, degenerate and out-of-range
cases return errors or explicit degenerate objects according to the operation;
they are not replaced with invented points. Area/interior angles require a simple
polygon; `signedarea` separately returns the ordered boundary sum.

Ordinary angles use the smaller angle. Directed angles are positive
counterclockwise and negative clockwise, with an explicit stored number of full
turns. `.radians` is independent of the current document angle mode. Polygon
`.angles` includes reflex interior angles of simple concave polygons.

## Parameter keys

| Construction | Expression keys |
| --- | --- |
| Free point | `x`, `y` |
| Radius circle | `radius` |
| Intersection | `branch` (stored zero-based branch; the public function uses one-based indexing) |
| Point on line/segment | `parameter` |
| Point on circle | `angle` |
| Point on conic | `parameter`, `branch` |
| Translation | `dx`, `dy` |
| Rotation | `angle` |
| Dilation | `factor` |
| Ellipse/hyperbola conic | `centerX`, `centerY`, `a`, `b`, `rotation` |
| Parabola conic | `vertexX`, `vertexY`, `focalParameter`, `rotation` |
| General quadratic conic | `a`, `b`, `c`, `d`, `e`, `f` |

Expressions for circle-glider `angle`, rotation `angle` and conic `rotation`
follow the document's degree/radian mode. Existing literal angles remain radians
for file compatibility. A conic glider's `parameter` retains its original
parameterization: ellipse parameters are always radians; hyperbola parameters
are dimensionless; parabola parameters are local y coordinates; general
quadratic parameters are world x coordinates. It is not an angle-mode field or a
full-turn fraction. Unrecognized parameter keys are rejected. An
`.expression(source)` construction may directly use any supported typed planar
expression. A parameter-driven point is changed through its parameters or
defining variables; dragging does not overwrite an inactive literal.

## UI, Agent and action access

The native geometry editor evaluates through `WorkspaceGeometryEvaluator`.
It displays shared measurements, permits publishing an object's name, supports
angle/vector tools and accepts direct construction expressions. Selecting an
object opens native parameter-expression fields for its supported construction
keys. An explicit apply uses `geometry.setParameter`; clearing a field or
choosing restore removes the binding and restores the stored literal. Invalid
expressions keep their drafts and report the actual shared-engine error.

The Add menu opens native forms for ellipses, hyperbolas, parabolas and general
quadratic conics, and for gliders on lines, segments, circles and conics. Each
creation field can either evaluate once to a stored numerical literal or retain
a linked expression. A single `geometry.append` validates the complete new node.
Symbol publication uses `geometry.setSymbol`. Successful submissions write the
geometry block once through the existing native document change/undo path.
Drafts detect source or angle-mode changes and require an explicit review/rebase
before replacing the newer document. The JSON editor remains available for the
open format; it is not required to use these dedicated controls. See
[NativeGeometryEditing.md](NativeGeometryEditing.md) for UI contracts and tests.

The creation form currently exposes the four native glider construction kinds
that also support the shared drag projector. The mathematical `glider` function
also supports rays, vectors, arcs and polygon boundaries through expression
constructions; these are not presented as draggable native glider constructors.

The `geometry` structured operation accepts `geometry`, or `document` and
`blockID`. Context includes the same variables, functions and installed modules as
ordinary calculations. `bindings` returns exact typed objects, public bindings,
numerical render values and individual conversion diagnostics. `property` returns
a typed property and its exactness; legacy `measure` returns a numerical scalar.
`setParameter`, `setSymbol`, `move` and `append` return a validated replacement
GeometryDocument. Their callers decide where to save the document. No operation
silently writes a file.

Actions assigning a published geometry symbol update that same node, retaining
its ID and symbol and replacing its construction with a verified typed literal.
All right-hand sides observe the prior state. Invalid or non-planar assignments
fail atomically. The ordinary document action state, undo/redo and persistence
mechanisms apply.

Rendering consumes the typed values through `PlanarPrimitiveGeometry`: polygons
keep a genuine fill and closed boundary, vectors have actual arrowhead segments,
zero-radius circles produce points, and unbounded objects are clipped to the
requested viewport. Static tessellation has no invented `t`, `u`, or `v` values.
Unsupported numerical scales report errors instead of distorted coordinates.

The proof assistant uses the same evaluated scene. Expression-driven dependencies
receive current-configuration numerical evidence, not a context-free construction
certificate. Literal construction certificates retain their existing structural
verification.

## Public behavior references

- [Supported Functions](https://help.desmos.com/hc/en-us/articles/212235786-Supported-Functions)
- [Geometry Tool User Guide](https://help.desmos.com/hc/en-us/articles/25041924352909-Desmos-Geometry-Tool-User-Guide)
- [Connections Between Geometry and Algebra](https://help.desmos.com/hc/en-us/articles/15367077146893-Connections-Between-Geometry-and-Algebra)
- [Advanced Recursion Techniques: gliders](https://help.desmos.com/hc/en-us/articles/26816825639053-Advanced-Recursion-Techniques)

These describe public mathematical behavior. No proprietary implementation or
resources are used. This document records implemented contracts and current
limits; it is not a complete-coverage or native-test acceptance claim.

## Complete bounded ellipse perimeter

Ellipse primitives and bounded general-conic documents now expose perimeter through the shared typed and numerical geometry measurement paths. The fixed native FLINT elliptic-integral implementation retains exact axis invariants and projects only the final result; source-specific verification and remaining native acceptance are recorded in [ConicPerimeter.md](ConicPerimeter.md). Hyperbolas, parabolas and other unbounded loci retain explicit unsupported/domain results. The current exact proportional conic transformations and the 38-case area contract remain unchanged.
