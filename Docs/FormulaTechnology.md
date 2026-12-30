# Native formula technology and integration

Checked on 2026-12-31 for the complete `0.1.0 Beta 1` target.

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
