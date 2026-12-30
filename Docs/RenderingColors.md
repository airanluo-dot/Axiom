# Plot color semantics

Color expressions use the shared mathematical evaluator. The native 2D and 3D
views, SVG/PNG/PDF renderers and `plot.colors` operation consume the same resolved
values. Expressions remain editable in `BlockStyle.colorExpression`; documents
without the optional field keep their existing fixed color.

## Values and ranges

| Function | Components | Effective input policy |
| --- | --- | --- |
| `rgb(r,g,b)` | sRGB components, 0–255 | Clamp each input to that range |
| `hsv(h,s,v)` | degrees, saturation, value | Wrap hue; clamp s/v to 0–1 |
| `okhsv(h,s,v)` | perceptual hue, saturation, value | Wrap hue; clamp s/v to 0–1 |
| `oklab(l,a,b)` | lightness and opponent axes | Clamp l to 0–1 and a/b to −0.4…0.4 |
| `oklch(l,c,h)` | lightness, chroma, hue | Clamp l to 0–1, c to 0–0.4; wrap hue |

All inputs must be finite. Hue always uses degrees independently of the
document's trigonometric angle setting. Constructors also accept a three-value
point such as `rgb((255,128,0))`; list arguments broadcast through the same
evaluator. `.r`, `.g` and `.b` return rendered sRGB components on a 0–255 scale.

Each structured color retains its original and effective inputs, extended sRGB,
rendered RGB, and flags for component clamping, hue wrapping and gamut clipping.
Out-of-gamut output is clipped by sRGB channel; this is an explicit Axiom policy,
not an assertion of undocumented Desmos behavior. Inputs are never rewritten
in the user's formula. Conversion roundoff near gamut boundaries is tolerated
when deciding whether a meaningful gamut diagnostic is warranted.

## Geometry and sample mapping

Coordinate colors receive actual mathematical x/y/z positions before visual
normalization. A coordinate-free color or list is evaluated once. A list must
have one entry or match the original sample count: curve vertices in segment
order, then inequality polygon centers for 2D; mesh vertices followed by spatial
interior samples for 3D. This explicit index mapping is also available through
the machine operation. It is not a stable identity across changes of sampling
resolution. Use coordinate formulas when resolution-independent color is wanted.

Parameterized samplers capture the actual callback inputs at the same time as
the position. A 2D or 3D curve supplies `t`; a polar curve supplies `theta` and
the original signed `r`; a parameterized surface supplies `u` and `v`. Polar
`theta` uses the document's degree or radian setting, remains unwrapped, and is
stored with its explicit unit. Hue constructors still use degrees independently.
For example, a polar radius of −2 retains `r = -2`, even though its Cartesian
distance from the origin is 2. Parameters are never reconstructed from x/y/z.

Curve2D and Curve3D carry optional `parameters` arrays with the same nested
segment/vertex shape as `segments`. Mesh3D carries an optional `parameters`
array in its `vertices` order. Each entry is a tagged object: `{"kind":"curve",
"t":1.5}`, `{"kind":"polar","theta":90,"radius":-2,"angleUnit":"degrees"}`,
or `{"kind":"surface","u":0.2,"v":0.8}`. Old data without this field remains
valid. Missing provenance is not filled with zero, and incompatible kinds,
nonfinite inputs or mismatched topology are errors. Explicit functions,
implicit boundaries, point data, region interiors and helpers whose u/v names
exist only inside the meshing implementation do not acquire invented parameters.

Samples at coincident coordinates remain distinct when their parameters differ.
Failed samples and path breaks remove or separate their parameter records along
with their vertices. Color resolution happens on these original samples before
display clipping or camera normalization. Clipping records the originating
sample or source edge and its interpolation fraction; an interpolated display
vertex is not represented as a new function evaluation. Its color interpolates
the two resolved source colors. Coincident stationary dots are painted in source
order, so later samples may cover earlier samples at the same pixel.

`PlotColorResolver.coordinates(for:)` and `PlotSeriesColorResolver` provide the
common mapping for native UI, SVG/PDF/PNG exports and structured tools.
`plot.colors` accepts exactly one of `coordinates`, `curve2D`, `curve3D`,
`mesh3D`, `curveSeries2D`, `regionSeries2D`, `curveSeries3D`, `meshSeries3D`,
`regionSeries3D` or `primitiveSeries`. Geometry inputs retain and validate the
complete provenance returned by the plot operations. A document variable remains an ordinary variable where no
local parameter exists; an undefined name remains an error.

2D line attributes interpolate encoded sRGB between sampled vertices. SceneKit
vertex colors are converted to linear-light sRGB before native interpolation.
PDF surface gradients interpolate triangle vertex colors in their graphics
context. These documented interpolation choices need not have identical pixels
across different display pipelines. Native pixel/color-management fixtures must
run on macOS before claiming visual acceptance.

Opacity in the resolver result is final. Fixed `#RRGGBBAA` combines its alpha
with style opacity once; formula colors combine their alpha with style opacity
once. A filled inequality applies its additional area-fill attenuation after
that. Cropping never joins separate source segments. Very large 2D intersections
use exact binary-rational construction before final binary64 rounding so a
rounded interpolation fraction cannot move the visible line.

## Lists of objects and primitive surfaces

`BlockStyle.colorScope` selects `samples` or `objects`; absence preserves
`samples`. Sample colors use the retained vertices of the whole family in
member order before splitting native display buffers. Object colors evaluate
once for the whole family. One color broadcasts to every object; a color list
matches original leaf-object order. A singleton color list colors only the
first object. Missing list entries set `hiddenByColor:true`, without deleting
the mathematical geometry. An earlier component error still occupies its
original object index. Nested component paths are retained in the color result.

Object coloring does not manufacture x/y/z or t/u/v coordinates. Such names
must exist in the document if the expression uses them. Sample coloring receives
only genuine coordinates and parameter provenance from that geometry.

A two-dimensional primitive maps boundary vertices first, then one actual
polygon center per fill. A three-dimensional primitive maps curve vertices
first, then mesh vertices. These exact orders are shared by `PrimitivePlotLayout`
and the native/export consumers. A triangle has a real face and closed boundary;
its fill uses the resolved style opacity directly. The separate 0.18 attenuation
belongs to inequality-region fills. Polygon clipping occurs after resolving
original colors and before screen projection, retaining component/color indices
even for fully clipped faces. Static primitive tessellation has no invented
function parameters.

## References and licensing

- [Desmos custom color public interface](https://help.desmos.com/hc/en-us/articles/4406795899533-Custom-Colors)
- [Desmos coordinate color public interface](https://help.desmos.com/hc/en-us/articles/40475048737421-Coordinate-Based-3D-Color-Maps)
- [Oklab definition by Björn Ottosson](https://bottosson.github.io/posts/oklab/)
- [Okhsv/Okhsl reference implementation and MIT terms](https://bottosson.github.io/posts/colorpicker/)

The complete applicable MIT notice is preserved in source,
`Docs/ThirdPartyNotices.txt`, the offline `licenses` operation, and the app's
About window. No Desmos source code or proprietary assets are used.
