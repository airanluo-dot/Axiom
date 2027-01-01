Axiom for Windows — native software notices

The "Licenses" folder includes the SDK package lock, program dependencies and
notices for Swift. See also "bin\Licenses" for the individual UCRT package
licenses, and "bin\vision" for the ONNX Runtime MIT license, third-party
notices, PP-FormulaNet_plus-L conversion notice and Apache License 2.0.

The x64 Swift runtime and Foundation, FoundationICU and libdispatch are from
Swift 6.4.4. Swift.json lists the original licenses and notice URLs with SHA256
digests. Microsoft Windows App SDK, C++/WinRT and the Visual C++ runtime are
used under Microsoft's applicable distribution terms. Axiom contains no web UI.
The NuGet lock lists build dependencies as well as runtime components.

Native math
-----------
GMP 6.3.0, MPFR 4.2.2, GNU MPC 1.4.1 and FLINT 3.6.0 are replaceable DLLs.
See their LGPLv3 and GPL texts here. SymEngine 0.16.1 is statically linked
into AxiomNative.dll and includes its MIT and BSD notices. OpenBLAS and the
GCC runtimes, including libquadmath, are distributed as separate DLLs.
The original package notices, LGPL terms and GCC Runtime Library Exception
are included where applicable.

Axiom does not restrict modification of the libraries for personal use or
reverse engineering for debugging those modifications. To substitute compatible
builds, close Axiom and its tools and replace the corresponding DLLs in the
installed bin directory, retaining each filename and ABI. Windows Installer
repair or updates can restore the shipped files.

The Windows release provides a separate MathSources.zip. It includes the exact
MSYS2 source archives, their build scripts and patches, plus the SymEngine
source. Source.lock.json maps the binary package names to their source archives
and records SHA256 for each source package and PKGBUILD. Native.lock.json
identifies the matching UCRT64 binaries. Rebuild a package in a clean MSYS2
UCRT64 environment using the contained PKGBUILD with makepkg-mingw and the
listed build dependencies. The UCRT64 target must be selected. Consult
Windows/Build/native.py in the tagged repository for the shared C ABI build.

Formula recognition
-------------------
PP-FormulaNet_plus-L is by the PaddlePaddle authors. The ONNX export is by
m92. The graph weights are unchanged. During packaging Axiom obtains the
ordered UTF-8 token lines from tokenizer.json. Axiom performs image decoding,
ink rasterization and resampling with Windows Imaging Component and Direct2D,
and uses the byte decoder and mathematical review policy in AxiomRecognition.
Vision.lock.json records the export revision, files and checksums. The model
runs locally with the CPU provider. Review each proposal before use.

Repository and source: https://github.com/airanluo-dot/Axiom
MSYS2 package sources: https://repo.msys2.org/mingw/sources/

Document export
---------------
The native document renderer uses libHaru 2.4.6 and zlib 1.4. The exact
archives are identified by bin\Licenses\Render.lock.json. Their licenses are
included next to that file. The renderer stores losslessly compressed page
images in PDF. Keep the original .axiom file for editing and structured data.
