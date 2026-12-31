# Actual native SVG asset decoding

Base: `c66511c0c6957e033a28cb459f63a80633290e7e`.
Branch: `codex/native-svg-20261231`. Target: Axiom 0.1.0 Beta 1.

The original portable format suite already preserves SVG bytes as an opaque
image attachment. That does not prove the native image block can display it.
The current image block uses AppKit `NSImage(data:)`; this native-only test
executes that exact decoder and its AppKit drawing path with the existing
four-quadrant SVG from `Docs/ValidationCases/FormatRoundtrip.json`.

The reference is a small PNG encoded independently from the same fixed fixture's
explicit RGB pixel values. It is an input reference, not an exported product
file or a replacement for an unsuccessful SVG decode. Both original inputs
pass through AppKit, then 36 interior pixels at each of 1x and 2x scale are
compared in the same bitmap coordinate convention. The test requires the
original dimensions, opaque color regions, and matching color/orientation.
The original SVG bytes and fixed fixture are unchanged.

The actual SVG and reference raster images, measurements and original source
SHA256 are recorded under the existing `AXIOM_RENDER_FIXTURE_OUTPUT` directory.
The normal native workflow already sets this directory and retains its files.

Run as part of the combined native suite, or after building its real host:

```sh
python3 script/native_swift_test.py --test-product AxiomAppTests --filter nativeSVGImageDecoderPreservesTheOriginalAssetColorsAndOrientation
```

At this source commit the test has not run on macOS. If AppKit cannot decode
or correctly draw the original SVG, retain that actual failure and implement
the required native SVG path using a suitable mature library or OS API.
Do not replace the SVG with its PNG reference, discard the input, skip the
test, or claim that opaque byte retention alone fulfills SVG display.

This check covers native decoder/raster behavior. It does not drive the actual
import panel, prove general SVG syntax support, validate every vector feature,
or establish physical visual/accessibility acceptance. FILES-024 and the full
358-row final acceptance remain pending.

## Combined CI requirements

The native build and publication workflow run
`python3 script/check_native_methods.py` after the identified test host.
The check requires each named XCTest or Swift Testing method exactly once,
including this AppKit decoder, the real audio engine, the appearance, source
editor and rasterization tests. It cross-checks the input SHA256, both
scales, 36 samples per scale, the original per-channel bound, and the
dimensions and hashes of the four actual PNGs. Historical XML from another
source does not establish a current Apple execution.
