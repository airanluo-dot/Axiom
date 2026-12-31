import Foundation

/// Embedded in native applications and command-line tools for offline access.
public enum AxiomThirdPartyNotices {
    public static let text = """
    Axiom third-party notices

    Native mathematics
    GMP 6.3.0 — Free Software Foundation and GMP contributors.
    Selected license: GNU LGPL version 3 or later (upstream also offers GPL v2+).
    MPFR 4.2.2 — The MPFR team. GNU LGPL version 3 or later.
    FLINT 3.6.0 (including Arb) — FLINT contributors. GNU LGPL version 3 or later.
    SymEngine 0.16.1 — SymEngine Development Team. MIT and included BSD notices.
    The installed app includes complete license texts, exact corresponding source
    archives, source SHA256 values and library replacement instructions under
    Contents/Resources/ThirdParty/. GMP, MPFR and FLINT are replaceable dynamic libraries.
    See ThirdParty/NativeMathDistribution.md and ThirdParty/native-math.lock.json
    in the source repository for the same terms and reproducible build recipe.

    Offline formula recognition
    PP-FormulaNet_plus-L — Copyright (c) 2016 PaddlePaddle Authors, Apache-2.0.
    The Core ML conversion is pinned at a994339cda5fe6ba90170981219395dfb025332b
    from MoraxCheng/ohmyshot-ppformulanet-plus-l-coreml. The model license and
    conversion notice are installed in Contents/Resources/ThirdParty/Licenses/
    pp-formulanet-coreml-LICENSE.txt. See FormulaRecognition/Manifest.json for the
    model identity, original hashes and local compilation metadata.

    Native formula layout
    The native app uses SwiftMath 1.8.1 (MIT), upstream commit
    404bdc709e43d0940e27969db0d98adc6ff39c4b, with Latin Modern Math 1.959.
    The font is distributed under the GUST Font License/LPPL 1.3c or later, not MIT.
    Full code and font licenses accompany the installed mathFonts.bundle resources
    and the vendored sources under Vendor/SwiftMath/.

    Oklab and Okhsv color models
    Author: Björn Ottosson (2020, 2021)
    Sources: https://bottosson.github.io/posts/oklab/
             https://bottosson.github.io/posts/colorpicker/
    Axiom uses a Swift implementation of the published models; its gamut cusp is
    located by bounded numerical bisection. This notice accompanies the derived
    color mathematics in source and compiled distributions.

    Copyright (c) 2020, 2021 Björn Ottosson
    Permission is hereby granted, free of charge, to any person obtaining a copy
    of this software and associated documentation files (the "Software"), to deal
    in the Software without restriction, including without limitation the rights
    to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    copies of the Software, and to permit persons to whom the Software is
    furnished to do so, subject to the following conditions:
    The above copyright notice and this permission notice shall be included in
    all copies or substantial portions of the Software.
    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    SOFTWARE.
    """
}
