# SwiftMath supplied with Axiom

- Upstream: <https://github.com/mgriebling/SwiftMath>
- Version: **1.8.1**
- Commit: `404bdc709e43d0940e27969db0d98adc6ff39c4b`
- Release: <https://github.com/mgriebling/SwiftMath/releases/tag/1.8.1>
- Swift code license: MIT; see `LICENSE` and retained source notices.

This is a controlled local fork of the pinned commit. Unpatched upstream files
remain byte-for-byte copies. The two local patches below are explicitly recorded
and must reverse to the original source hashes; they are not a new upstream
release. `Package.swift` is Axiom's macOS-only package adapter; the original
is retained as `Upstream/Package.swift`. Axiom uses SwiftPM's Swift 5 language
mode for this dependency while Axiom's own targets remain in Swift 6 mode.
There are no remote or transitive package dependencies.

## Local patch series

1. `Patches/0001-radical-degree-layout.patch` supplies the actual script-sized
   font to radical degrees and includes their raised vertical bounds in layout.
   The radical body's baseline, rule and degree raise remain independent of the
   expanded overall bounds. This preserves the pinned version's choice of
   script style; it does not claim to change that choice to TeX scriptscript.
2. `Patches/0002-app-resource-location.patch` adds `MTResourceBundle` and routes
   all three existing font-resource lookups through it. Installed app and helper
   executables find `Contents/Resources/SwiftMath_SwiftMath.bundle`; development
   builds fall back to `Bundle.module`. A real `.app` with missing resources
   fails explicitly and cannot use an absolute checkout path. A SwiftPM `.xctest`
   host remains eligible for the development fallback. No root-of-app or Helpers
   resource symlink is required.

The fixes, observation-canvas native regressions and validation limits are
described in `Docs/NativeRadicalLayout.md` in the Axiom checkout. The font bytes,
metric plist and licenses are unmodified by either patch.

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

Run `python3 script/verify_swiftmath.py` from Axiom's root. For each upstream
file, the checked manifest's `sha256` and `upstream_git_blob` continue to describe
the **original** source. Modified files separately record `patched_sha256` and
`patch_id`; each patch and Axiom-added file has its own current SHA256 entry.
The verifier checks every file, reverses the patches in a temporary directory,
and checks the restored original SHA256 and Git blob IDs. It never modifies this
checkout, downloads replacements or needs history beyond the checked manifest.

To independently compare the vendored code and font bytes with their origin:

```bash
git clone https://github.com/mgriebling/SwiftMath.git /tmp/SwiftMath-upstream
git -C /tmp/SwiftMath-upstream checkout 404bdc709e43d0940e27969db0d98adc6ff39c4b
python3 script/verify_swiftmath.py --upstream /tmp/SwiftMath-upstream
```

That comparison verifies the original bytes, including the bytes restored by
reversing local patches. To reconstruct the compiled sources, copy each file
with a non-null `upstream_path` from that checkout to its manifest `path`, then
apply the patches in manifest order from the reconstructed vendor directory:

```bash
git apply --unidiff-zero /path/to/Axiom/Vendor/SwiftMath/Patches/0001-radical-degree-layout.patch
git apply --unidiff-zero /path/to/Axiom/Vendor/SwiftMath/Patches/0002-app-resource-location.patch
```

These exact-version patches use zero context, avoiding copied upstream
whitespace-only context lines; the verifier checks original and final bytes.
The second patch adds the Axiom resource helper. Copy the remaining local package,
license-copy and provenance files from this selection, then run the verifier.
Do not replace an original hash with a patched hash or describe the patched
files as unmodified upstream sources.

The manifest's `upstream_path` fields enumerate exactly which upstream files
to copy when reconstructing this selection. Axiom-specific files are marked
with `upstream_path: null`. Normal builds use only this checked-in directory;
they do not need a package registry, GitHub, a Python runtime inside the app,
TeX, JavaScript or a web view.

The native product must contain `SwiftMath_SwiftMath.bundle/mathFonts.bundle`
and must pass `NativeFormulaTypesetterTests` on an actual macOS runner. Source
verification alone is not evidence that a shipped executable can find fonts.
