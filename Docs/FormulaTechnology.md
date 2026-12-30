# Native formula technology and integration

Checked on 2026-12-31 for the complete `0.1.0 Beta 1` target.

All seven original Build 45 SwiftMath PNG fixtures are retained unchanged in
`Evidence/Native-Build45-Fixtures.zip`; member hashes and the original artifact
identity are in `Evidence/Native-Build45-Fixtures.json`. This is a copy of actual
runner output, not a newly generated rendering or visual acceptance result.

## Choice and actual integration

**SwiftMath 1.8.1**, commit
`404bdc709e43d0940e27969db0d98adc6ff39c4b`, is supplied as a local Swift package
under `Vendor/SwiftMath`. The MIT-licensed Swift sources are unmodified. Axiom
supplies a small macOS package manifest and only the Latin Modern Math 1.959
font, its MATH metrics and complete license notices. SHA256 verification and
an optional byte-for-byte comparison with the upstream checkout are performed
by `script/verify_swiftmath.py`.

`NativeFormulaTypesetter` passes **the shared Axiom AST's LaTeX representation**
to `MTMathImage`, sets the native Unicode fallback font, and requests Core Text
drawing. `MathFormulaDisplay` consumes the resulting drawing image in series
results and mathematical note attachments. This is an actual library call,
not merely a downloaded source tree or a declared package dependency.

Both SwiftPM `AxiomApp` and the Xcode `AxiomMac` target link the local product.
The font bundle must travel with the built app. Normal compilation and runtime
use no network package resolution or external TeX/Python/JavaScript process.
Python is only used by developer-side source integrity/build tooling.

The established native layout remains available for notation the external
renderer cannot draw. Source text remains authoritative and is never rewritten
by the rendering library. A renderer failure cannot produce a guessed result.

## Evaluation of mature options

| Technology checked | Native capability | Decision for this integration |
| --- | --- | --- |
| [SwiftMath 1.8.1](https://github.com/mgriebling/SwiftMath/releases/tag/1.8.1) | Swift, Core Text and AppKit; fractions, radicals, scripts, tables/cases and Unicode fallback; macOS 12+ manifest | Selected for displayed formulas. Its font metrics and TeX layout replace hand-set glyph spacing in this path. |
| [iosMath 2.5.0](https://github.com/kostub/iosMath/releases/tag/2.5.0) | Objective-C, Core Text and native NSView; macOS 10.15+ manifest; MIT | A viable alternative, with overlapping scope. Adding both renderers would duplicate fonts and adapter work without a demonstrated benefit. |
| [MathEditor](https://github.com/kostub/MathEditor) | Existing editable math label and keyboard, implemented against UIKit for iOS | Its declared UIView/keyboard API is not a native AppKit editor. It cannot directly replace Axiom's macOS selection, IME, focus and document undo handling. |

Primary manifests: [SwiftMath](https://github.com/mgriebling/SwiftMath/blob/404bdc709e43d0940e27969db0d98adc6ff39c4b/Package.swift),
[iosMath](https://github.com/kostub/iosMath/blob/2.5.0/Package.swift).
Rendering API: [MTMathImage](https://github.com/mgriebling/SwiftMath/blob/404bdc709e43d0940e27969db0d98adc6ff39c4b/Sources/SwiftMath/MathRender/MTMathImage.swift).
Licenses and provenance are recorded in the vendored README and manifest.

## Preserved editing and mathematics

The structural editor continues to own caret movement, complete-structure
selection, clipboard import/export, Chinese IME composition, document conflicts,
matrix/case edits and undo. These are independent of glyph spacing. Existing
formula parsing and template acceptance tests remain in place.

The mathematical parser/evaluator retains user-defined function registration,
domains, precedence, exact arithmetic and errors. SwiftMath's parsing model is
never used for computation or document migration. Installing a native layout
library does not establish the correctness of a symbolic simplification.

Integration also corrected the common LaTeX serializer: a negative power base
and an already powered base now receive **visible** parentheses, since TeX
grouping braces alone do not draw them. `root(value,index)` and `nthroot` now
export indexed radical notation. The same corrected representation is used by
copy/export and native display; no second mathematical serializer was added.

## Verification and remaining evidence

- `MathTypesettingTests.testLatexPowerBasesKeepVisibleMathematicalGrouping` checks
  AST roundtrips plus numerical values for signed/nested powers, including an
  exact negative rational value stored directly in an AST.
- `testLatexIndexedRootsRetainRadicandAndIndex` checks indexed radical export and
  the shared parser's result.
- macOS `NativeFormulaTypesetterTests` require actual bundled-font loading and
  visible rasterized glyphs for fractions, roots, scripts, matrices, cases and
  Chinese identifiers. Separate assertions inspect fraction ink bands, inline
  versus display sizing, dark/light ink and the SwiftUI note-image path.
- Native CI can retain the actual PNG fixtures via
  `AXIOM_RENDER_FIXTURE_OUTPUT`; image generation in a test is not visual human
  acceptance or a performance measurement.

At implementation time the local executor is Linux: it can verify source hashes
and run portable serialization tests, but it cannot run Core Text/AppKit. The
native tests, Xcode bundle build and relocated-app font-loading check must be
recorded in the main development/CI evidence before claiming native acceptance.
Physical keyboard/IME, VoiceOver, Retina and interaction performance remain
part of the existing full-product acceptance requirements.

## Recorded macOS evidence: Build 45

The later [native job 163564471107](https://github.com/airanluo-dot/Axiom/actions/runs/52837681674/job/163564471107)
executed commit `67fbec61a188e167b0658f22d75001e2324423a6` on ARM64 macOS
27.0.1, Xcode 27.1 and Swift 6.4. Its actual App Swift Testing log records all
54 App tests passing, including:

- `nativeFormulaTypesetterLoadsBundledFontAndDrawsStructuredFormulas`
- `nativeFormulaFractionHasSeparatedNumeratorBarAndDenominator`
- `nativeFormulaRenderingSurvivesSwiftUIImageRendererForNotes`
- `nativeFormulaColorsAndInlineStyleArePreserved`

These results establish that this CI execution loaded the bundled typesetter
resources, produced nonempty fraction/root/script/matrix/case/Unicode images,
passed the fraction-band and size assertions, rendered the SwiftUI note path,
and preserved the tested light/dark ink and inline/display distinctions.
The 54 App tests are Swift Testing results in the job log; they are not the
separate 677 XCTest results in `artifacts/native-tests.xml`.

The original rendering files are in artifact `18278527208`,
`Axiom-native-evidence-67fbec61a188e167b0658f22d75001e2324423a6`, from
[run 52837681674](https://github.com/airanluo-dot/Axiom/actions/runs/52837681674).
The downloaded ZIP is 857602 bytes with SHA256
`314d7971edad400aae31aae4ef7c888fa434c155ffa47294d8aad262fcbc8e75`.
The following original files were individually opened and their bytes checked;
none was regenerated, resized, recolored or combined with another image.

| File within `artifacts/rendering/` | Pixels | Bytes | SHA256 |
| --- | --- | ---: | --- |
| `swiftmath-fraction.png` | 53 × 130 | 1755 | `b7b294f27d5e0f97a760b09edae41682670f792f62304849b7000a120765834a` |
| `swiftmath-matrix.png` | 198 × 122 | 4267 | `1e956d06ca429f21dbca40b254a1bc10bf820aa636f6bd992ba013ed1c72ab77` |
| `swiftmath-cases.png` | 483 × 140 | 15295 | `653c75f32eedd288681e1f0832e158a8795f09673f311f1bf6df346813a3344f` |
| `swiftmath-indexed-root.png` | 102 × 71 | 3647 | `c991d044963671d1d22cddc25ac8da93ada844a5cb94a9820490f70993ddf970` |

**Visual-review limitation:** these are transparent RGBA PNGs with black RGB
channels. All four alpha channels range from 0 to 255; they contain respectively
558, 1852, 3344 and 775 pixels with alpha greater than 220. The current
`view_image` preview displayed their black glyphs against black, so the reviewer
could not reliably read the fraction, matrix entries, cases or root index.
A separate white-page preview of the unchanged files was attempted, but the
cloud browser rejected the local `file:` URL under its protocol security policy.
That route was stopped. No security setting was changed and no substitute
image was treated as original evidence. These observations verify preserved,
nonempty raster files; they do **not** establish manual glyph/layout acceptance.
An alpha-aware viewer on a light background is still needed for that inspection.

Earlier failures are retained: Build 41 native dependency downloads timed out;
Builds 43 and 44 could not run the native test executable because of the Swift
Testing key-path compilation error, and their App compilation failed on
`SCNNode.userData`. Build 45 subsequently passed the actual formula tests, but
its overall native correctness step still failed on three recognition cases.
Its App build reached App Intents metadata extraction and failed there, so it
did not establish packaging, relocated-app font loading or GUI-launch success.
See [DevelopmentProgress.md](DevelopmentProgress.md) and
[RecognitionVerification.md](RecognitionVerification.md) for the separate
failures and their original CI identifiers. The portable implementation-time
checks above and this later native test evidence are distinct from the complete
product's physical acceptance gate.
