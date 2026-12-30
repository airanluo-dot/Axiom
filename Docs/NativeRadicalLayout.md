# Native radical degree bounds and packaged font resources

## Scope and evidence

The Build 48 native formula probe produced an indexed-root input image whose
degree touched the top edge. The unchanged historical observations, raw model
output and original artifact identifiers remain in
[CoreMLFormulaProbeResults.md](CoreMLFormulaProbeResults.md). That observation
alone did not establish how many pixels, if any, were lost.

A subsequent source and font-metric inspection identified two concrete layout
problems in the pinned SwiftMath 1.8.1 tokenization path:

1. `tokenizeRadical` requested `.script` for the degree but passed the unscaled
   body font. This path expects the supplied font to have already been sized for
   its style. An ordinary degree such as `3` therefore reached its Core Text run
   at the body size.
2. `MTRadicalDisplay.setDegree` raised the index and included its horizontal
   extent in width, but did not include its raised ascent or descent in the
   containing display's vertical metrics. `MTMathImage` sizes its image from
   those metrics.

The checked font is the unmodified Latin Modern Math 1.959. Its metric plist
specifies a script scale of 70% and a radical degree raise of 60%. The existing
version deliberately selects `.script` for radical degrees. The patch preserves
that choice and supplies its actual font size. It does not claim the choice is
TeX's scriptscript policy or change all script layout conventions.

The patch and native regressions below are implemented. At the time this
document was added, the local environment had only run the source/patch
verifier; **the new Swift code and native raster regressions had not yet been
executed**. Native compilation, actual PNG results and relocated application
validation must be recorded by the coordinated macOS build before claiming
this issue verified.

## Layout change

`MTTypesetter.font(_:from:to:)` already converts between the current style's
actual font size and another style using the font's MATH scale factors. The
radical tokenization path now calls that existing helper before creating the
degree display. The ratio conversion avoids applying a second script reduction
when the containing list is already in script style.

The radical retains two separate concepts:

- The body's stored ascent and descent determine the root glyph, horizontal
  rule and index raise relative to the radicand.
- The public ascent and descent contain the union of that body and the index
  after its raise. Parent line layout and image sizing use these overall bounds.

The union is computed from the stored body values. Replacing or setting the
degree repeatedly cannot feed an already expanded height back into the raise.
The horizontal rule still reads the body ascent, so a tall fraction or nested
superscript in the degree cannot lift the rule away from the radicand.

`NativeFormulaTypesetter` continues to use its existing 2-point inset. No new
fixed production padding, font-file edit or artificial minimum image height is
part of this fix. The change is in the underlying measured layout.

## Native regressions

`Tests/AxiomAppTests/NativeRadicalLayoutTests.swift` contains four native test
methods. These test the following distinct contracts:

| Contract | Observation |
| --- | --- |
| Actual degree size | Inspect the font in the resulting `CTRun`, including display, inline, script and scriptscript parent contexts. A 30-point body gives the pinned 21-point script degree. |
| Image and metric containment | Draw the real underlying display directly into a larger Core Graphics observation canvas, without clipping to reported metrics. Check ink against the reported vertical bounds and existing production frame. |
| Stable body layout | Compare a raster column through the unchanged radicand and rule with and without a tall degree. Repeated `setDegree` and later positioning must not accumulate size or lose the relative degree offset. |
| Packaged resources | Copy the real built SwiftMath resource bundle into a temporary `Axiom.app/Contents/Resources` layout. Verify app and helper lookup paths and load the actual Latin Modern font through Core Graphics, with no app-root or helper resource symlink. |

The observation-canvas cases include `root(8,3)`, `root(8,123)`,
`root(8,(n+1)/(n-1))`, `root(8,n^(n^n))`, and `root(8,root(27,3))`, at 30 and
48 points in both inline and display styles. The ink scan allows one device
pixel for edge antialiasing when checking vertical metrics. The separate
production-frame check uses only the existing 2-point inset.

The larger canvas is exclusively a test instrument. Checking only the final
`NSImage` would miss a glyph already clipped while creating that image. When
`AXIOM_RENDER_FIXTURE_OUTPUT` is set, the native test writes the observation
PNGs for inspection. These are newly rendered regression artifacts; they do
not replace the original Build 48 probe images or its raw recognition output.

Run on the supported native macOS toolchain, under the repository's single
Swift-runner coordination:

```bash
python3 script/verify_swiftmath.py
AXIOM_RENDER_FIXTURE_OUTPUT="$PWD/artifacts/radical-layout" \
  swift test --jobs 2 --filter NativeRadicalLayoutTests
```

The existing `nativeFormulaTypesetterLoadsBundledFontAndDrawsStructuredFormulas`
and other native formula tests remain relevant broader integration checks.
The resource-layout test is not a substitute for executing a signed or ad-hoc
signed relocated app/helper with its real packaged resources.

## Controlled third-party changes

The upstream remains SwiftMath **1.8.1**, commit
`404bdc709e43d0940e27969db0d98adc6ff39c4b`. It is not relabeled as a new
upstream release. The local series is recorded in
`Vendor/SwiftMath/manifest.json`:

| Patch | Files and purpose |
| --- | --- |
| `0001-radical-degree-layout` | `MTAtomTokenizer.swift` and `MTMathListDisplay.swift`: actual degree font size and union of vertical bounds while retaining body geometry. |
| `0002-app-resource-location` | `MTFont.swift`, `MathFont.swift` and new `MTResourceBundle.swift`: local packaged font lookup before the development accessor. |

Each upstream `sha256` and `upstream_git_blob` is preserved. A modified file has
a separate `patched_sha256` and `patch_id`; patch files and the new local helper
also have their own recorded SHA256 values. The verifier reverses the patch
series in a temporary directory and checks that every restored original
matches both original hashes. With `--upstream`, it additionally compares those
restored bytes with the specified checkout at the exact pinned commit.

The local verification performed when preparing this change reported:

```text
SwiftMath 1.8.1: verified 42 pinned source/resource files, 2 reversible local patches and original source hashes
```

Two temporary-copy rejection checks also ran: an unrecorded source edit was
rejected by the compiled-source hash, and a patch altered to reconstruct a
different upstream line was rejected by the original-source hash even after
its patch-file hash was updated. Neither check edited the real vendor tree.

The full reproduction commands and license provenance are in
`Vendor/SwiftMath/README.axiom.md`. All font bytes, MATH metric resources and
license texts remain unchanged. The local Swift additions use the existing MIT
code-license terms.

## App resource location

SwiftMath previously evaluated `Bundle.module` directly at all three font
resource lookups. A SwiftPM development accessor can expect a resource bundle
near a binary or an absolute build path. Copying resource symlinks into the
root of a macOS app to satisfy such paths caused the separately observed native
code-signing failure. The package adapter now checks these real resource
locations first:

1. `Bundle.main.resourceURL/SwiftMath_SwiftMath.bundle`.
2. `Contents/Resources/SwiftMath_SwiftMath.bundle` relative to an executable in
   `Contents/MacOS` or `Contents/Helpers`.
3. The unmodified `Bundle.module` accessor as the development/test fallback.

A candidate must contain `mathFonts.bundle`. If the main bundle is a `.app`, or
the executable is inside `.app/Contents/MacOS` or `.app/Contents/Helpers`, missing
packaged resources fail explicitly before evaluating `Bundle.module`. An
absolute build/checkout path therefore cannot conceal a broken app package.
A `.xctest/Contents/MacOS` test host is not classified as an application and may
use the SwiftPM development fallback; the native resource test covers this
distinction.

This change does not synthesize
font data, change the source-resource checksums, or add runtime network lookup.
The parent packaging change is responsible for supplying the bundle and
removing the invalid symlink layout. Actual packaging and relocation evidence
is recorded separately from these source changes.

## Limits

These regressions address radical degree sizing, raised vertical bounds and
the packaged font lookup contract. They do not prove all TeX layout commands,
all fonts, Unicode fallback combinations, line wrapping, OCR accuracy,
VoiceOver usability or physical-device acceptance. The existing parser and
mathematical evaluator remain the source of expression semantics; this local
fork is used for native typesetting only.
