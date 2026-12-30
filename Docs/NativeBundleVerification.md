# Verification after moving the native app bundle

`script/test_native_bundle.py` verifies an **actual already-packaged**
`Axiom.app` on an Apple Silicon Mac. It does not build or sign a substitute app.
Run it after packaging, and retain its receipt even if a command fails:

```sh
python3 script/test_native_bundle.py dist/Axiom.app \
  --output artifacts/native-bundle/RelocationResults.json
```

The script copies the app with `ditto` into a fresh `/private/tmp` directory
outside the checkout. It keeps the existing user home unchanged, uses a system
command PATH, inherits no `DYLD_*` or `LD_*` overrides, and runs the copied
helpers from that outside directory. It never renames or removes the checkout,
changes signatures/entitlements, or relies on a package-manager library path.
The temporary copy is removed after the checks.

## Checks that really execute on macOS

The copied main executable, CLI, MCP and Frameworks dylibs must have the same
bytes as their packaged originals, be ARM64-only, and pass strict code-signature
verification. The receipt records the actual `codesign` output and distinguishes
ad-hoc, Developer ID and other signatures; it does not infer notarization.
App Info.plist, CLI version, MCP initialization and the shared `version` operation
must match the canonical version source and bundled dependency lock.

`otool -L` and `otool -l` inspect dependency install names and `LC_RPATH` entries.
Non-system absolute or working-directory-dependent library paths are rejected;
bundle-relative paths and symlinks must remain inside the relocated app. GMP and
MPFR references must resolve to the copied `Contents/Frameworks` files. The
system shared cache may supply Apple system libraries even when their paths do
not exist as ordinary files; those are recorded separately from bundled math.

Both actual helper processes then execute these requests:

| Check | Real operation and expected result |
| --- | --- |
| Version/resources | `version`, `capabilities`, CLI `--version`, MCP initialization |
| GMP | Exact square of a forty-digit all-nine integer; compare the full decimal integer with Python's independent integer arithmetic |
| MPFR | `sqrt(2)` to 80 decimal places; require the full known decimal and an MPFR method identifier |
| SymEngine | Solve `(3*x+1)^2=0`; the exact polynomial conversion invokes `NativePolynomial.power`, with exact root `-1/3` and `isComplete=true` |

Mathematical results must agree between CLI JSON, MCP `structuredContent`, and
the MCP text JSON. The actual backend versions reported by both helpers must
match the dependency lock. MCP has a session registry and intentionally lists
additional session tools; its complete tool array need not equal a one-shot
CLI's array. Common capability fields and all three mathematical results remain
strictly checked.

Only the diagnostic `DYLD_PRINT_LIBRARIES=1` is added to helper runs. When dyld
reports GMP/MPFR image paths, they must be the copied files, and both libraries
must appear in the retained trace. Some protected signing configurations may
suppress dyld environment diagnostics. In that case the receipt explicitly
records `otool-resolution-and-successful-native-calls`, with a limitation that
**no actual loaded-image trace was obtained**. It does not alter entitlements or
claim traced loading. Every requested command, working directory, input, exit
code, stdout/stderr and timeout is retained for review. Commands have a 60-second
limit; failures produce a nonzero script result and an incomplete failure
receipt, never a success placeholder.

The main GUI executable is inspected but not launched by this script. Native
UI rendering, App Intents, physical trackpad/IME/VoiceOver, offline network
monitoring, performance and full OCR acceptance remain separate. SymEngine is
statically linked according to the current lock; no SymEngine dylib load trace
is claimed. Python is a development verification harness, not an application
calculation runtime.

Ordinary verification retains the real test/render/relocation receipts. It
builds installation archives inside the runner for validation but does not
upload unaccepted DMG/ZIP files or their checksums. Publishing remains in the
release workflow after the complete scope and physical-evidence gate passes.

## Evidence currently available

On 2026-12-31 the script passed Python syntax inspection on Linux. The existing
**Build 42 Linux debug** CLI and MCP additionally executed the five request
shapes above, with strict arithmetic/JSON comparisons. The GMP result matched
Python integers; the 80-place square root matched `decimal.Decimal.sqrt()` at
150 digits followed by rounding to 80 places. The exact quadratic root and
completeness flag matched the real API. Both backends reported GMP 6.3.0,
MPFR 4.2.2 and SymEngine 0.16.1. CLI and MCP advertised 59 and 72 tools respectively,
the difference being MCP's 13 session operations.

That portable check validates the request assertions only. **No macOS relocation,
otool, codesign, copied helper or dyld execution has been performed by the Linux
check.** A real ARM64 receipt is required before describing relocation as passed.
The preliminary cubic solver expectation was rejected after observing the actual
API; that historical failure and the later bounded-factor correction are
recorded in `KnownLimits.md`. The bundle check keeps its independently valid
quadratic case; equation-solver completeness is verified separately.

Primary references for dependency diagnostics:

- [Apple: Dynamic Library Usage Guidelines](https://developer.apple.com/library/archive/documentation/DeveloperTools/Conceptual/DynamicLibraries/100-Articles/DynamicLibraryUsageGuidelines.html)
- [Apple: Allow DYLD environment variables entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.cs.allow-dyld-environment-variables)

These references describe diagnostic mechanisms; they are not evidence that this
specific app has completed the native relocation checks.
