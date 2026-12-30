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

The initial implementation does not fabricate t/u/v parameters from coordinates.
Preserving parameter provenance in every curve and surface sampler remains a
separate incomplete requirement. The five color constructors and coordinate
color source paths therefore do not by themselves establish full public parity.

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

## References and licensing

- [Desmos custom color public interface](https://help.desmos.com/hc/en-us/articles/4406795899533-Custom-Colors)
- [Desmos coordinate color public interface](https://help.desmos.com/hc/en-us/articles/40475048737421-Coordinate-Based-3D-Color-Maps)
- [Oklab definition by Björn Ottosson](https://bottosson.github.io/posts/oklab/)
- [Okhsv/Okhsl reference implementation and MIT terms](https://bottosson.github.io/posts/colorpicker/)

The complete applicable MIT notice is preserved in source,
`Docs/ThirdPartyNotices.txt`, the offline `licenses` operation, and the app's
About window. No Desmos source code or proprietary assets are used.
