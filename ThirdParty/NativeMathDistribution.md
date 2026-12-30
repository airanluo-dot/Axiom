# Native math libraries in Axiom

GMP 6.3.0 and MPFR 4.2.2 are distributed as separately replaceable dynamic
libraries under LGPL version 3 or later. SymEngine 0.16.1 is statically linked
under its MIT license and included BSD notices. The complete upstream license
texts are in `Licenses/`. Exact corresponding source archives, including their
upstream build scripts, are in `Sources/`. The lock records each archive's
origin and SHA256. These are the sources of the shipped library builds; no
source modifications are applied by Axiom.

Users may replace or modify the LGPL libraries for their own use. Axiom does not
restrict reverse engineering for debugging such library modifications. The
libraries are under `Axiom.app/Contents/Frameworks/` and use `@rpath` install names.
Build replacement libraries with the same ABI and architecture, preserve their
filenames and install names, and place them in that directory. Re-sign modified
local copies, their CLI/MCP helpers and the outer application as required by
macOS; an ad-hoc signature is sufficient for a local development build. Axiom
does not pretend that a locally modified bundle retains a distributor's
Developer ID signature or notarization.

To reproduce the unmodified dependencies from the source repository:

```bash
python3 script/build_native_math.py --source-cache /path/to/ThirdParty/Sources --check
swift test --parallel
./script/package_app.sh release
```

Use Xcode 27 and an Apple Silicon Mac for the macOS build. Linux builds are
portable engine verification only. `BuildReceipt.json` records source checksums,
architecture, deployment target and compiled library/header checksums.
`BundledMathReceipt.json` records the relocated libraries and actual linked
dependencies in this application. The Python and shell programs are build tools;
the installed mathematical engine does not invoke them or any external process.
