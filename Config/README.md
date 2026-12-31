# Generated Xcode settings

`python3 script/version.py` generates `Generated.xcconfig` and
`Generated-Info.plist`, `Generated-CLI-Info.plist`, `Generated-MCP-Info.plist`, and
`Generated-NativeTestHost-Info.plist` from the version resource. These generated files are
ignored in Git. `MARKETING_VERSION` is numeric, the build number is monotonic,
and Beta metadata has its own fields. The app packaging script always regenerates
and consumes this metadata. Generate these files, then open `Axiom.xcodeproj` in
Xcode 27 and select `AxiomMac` for the native app and App Intents metadata. The
local Swift package supplies the shared libraries, CLI and MCP used by CI.
The CLI and MCP plists are embedded in their Mach-O binaries on macOS, giving
each tool its own application identifier for native framework preferences.
The test-host plist belongs only to `script/native_swift_test.py`; that host is
not linked into or shipped with any product.
