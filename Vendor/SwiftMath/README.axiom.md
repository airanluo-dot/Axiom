# SwiftMath supplied with Axiom

- Upstream: <https://github.com/mgriebling/SwiftMath>
- Version: **1.8.1**
- Commit: `404bdc709e43d0940e27969db0d98adc6ff39c4b`
- Release: <https://github.com/mgriebling/SwiftMath/releases/tag/1.8.1>
- Swift code license: MIT; see `LICENSE` and retained source notices.

All Swift source files under `Sources/SwiftMath` are byte-for-byte copies of
this commit. `Package.swift` is Axiom's macOS-only package adapter; the original
is retained as `Upstream/Package.swift`. Axiom uses SwiftPM's Swift 5 language
mode for this dependency while Axiom's own targets remain in Swift 6 mode.
There are no remote or transitive package dependencies.

## Font resources

Only the unmodified **Latin Modern Math 1.959** OpenType font and its upstream
MATH metric plist are supplied. Axiom selects this font explicitly. The other
upstream font families and upstream demonstration/test assets are not shipped.
No font selector for the absent families is exposed by Axiom.

Copyright 2012–2014 for Latin Modern Math OTF by B. Jackowski,
P. Strzelczyk and P. Pianowski, on behalf of TeX users groups. The font is under
the GUST Font License, which refers to LPPL 1.3c or later. The bundle includes
both license texts and `MANIFEST-LatinModernMath.txt`; original font bytes,
font name, copyright metadata and metrics are unchanged. A complete original
font distribution can be obtained at <https://www.gust.org.pl/projects/e-foundry/lm-math>
or <https://ctan.org/pkg/lm-math>. Axiom does not represent the upstream authors
as maintainers or support providers for Axiom.

`SwiftMath-LICENSE.txt` in the resource bundle duplicates the package's MIT
notice so an installed app retains that notice without access to this checkout.
The resource bundle also retains the upstream `LICENSE` notice for iosMath.

## Verify and reproduce

Run `python3 script/verify_swiftmath.py` from Axiom's root. The checked manifest
records SHA256 for every compiled Swift source, font, license and package file.
It also records the original Git blob IDs for upstream files. The verification
is local and never downloads replacement source.

To independently compare the vendored code and font bytes with their origin:

```bash
git clone https://github.com/mgriebling/SwiftMath.git /tmp/SwiftMath-upstream
git -C /tmp/SwiftMath-upstream checkout 404bdc709e43d0940e27969db0d98adc6ff39c4b
python3 script/verify_swiftmath.py --upstream /tmp/SwiftMath-upstream
```

The manifest's `upstream_path` fields enumerate exactly which upstream files
to copy when reconstructing this selection. Axiom-specific files are marked
with `upstream_path: null`. Normal builds use only this checked-in directory;
they do not need a package registry, GitHub, a Python runtime inside the app,
TeX, JavaScript or a web view.

The native product must contain `SwiftMath_SwiftMath.bundle/mathFonts.bundle`
and must pass `NativeFormulaTypesetterTests` on an actual macOS runner. Source
verification alone is not evidence that a shipped executable can find fonts.
