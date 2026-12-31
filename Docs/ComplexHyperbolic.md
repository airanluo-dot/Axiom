# Complex hyperbolic functions

## Scope and observed defect

Build 52 (`a90901d7b712b1b3b7fb3938f50460946772ffd8`) accepted the names
`sinh`, `cosh`, `tanh`, their reciprocals and inverses, but sent complex
arguments to `requireReal()`. The actual Build 52 CLI returned
`non_real_result` for `cosh(i*pi)` and all 14 other complex calls in
[the preserved before transcript](Evidence/Build52-ComplexHyperbolic-Before.json).
That transcript records the executable SHA256, version, complete requests,
responses, exit code and four real-domain controls.

The change adds a scalar C ABI and a Swift dispatch adapter for the twelve
operations below. The three existing `arcsinh`, `arccosh`, `arctanh` aliases
share their corresponding inverse operation. Existing list broadcasting and
user-defined/native function precedence remain in the shared engine.

| Axiom operation | Platform runtime operation |
| --- | --- |
| `sinh`, `cosh`, `tanh` | `csinh`, `ccosh`, `ctanh` |
| `asinh`, `acosh`, `atanh` | `casinh`, `cacosh`, `catanh` |
| `sech`, `csch` | Reciprocal of the native hyperbolic result, with the bounded scaling adapter below |
| `coth` | Reciprocal of native `ctanh` |
| `asech`, `acsch`, `acoth` | Native inverse function of the reciprocal, with the subnormal adapter below |

## Mature native implementation and provenance

`Sources/CNativeMath/Complex.c` calls the platform C99 complex library through
`<complex.h>`. Apple documents these exact functions and their C99 contract in
[complex(3)](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/complex.3.html).
The public Axiom header exposes only enums, doubles, output addresses and the
existing native status enum. Swift does not depend on a C complex value's
calling convention or a C++ template layout.

This uses the operating system/toolchain runtime: macOS `libSystem`, and the
Linux development runner's `libm`. It adds no downloaded source library,
package version, Python runtime, process call or network service to Axiom.
The platform implementation is linked, not copied or redistributed in the
repository. Its headers and runtime remain supplied under the installed
SDK/operating system terms; the adapter is Axiom source under this repository's
license. The reference generator's mpmath 1.3.0 dependency is development-only
and is not packaged with the app or required to execute the fixed checks.

C++ `std::complex` was evaluated as an alternative. Apple's
[toolchain description](https://developer.apple.com/xcode/cpp/) identifies
Apple Clang and libc++ as its C++ implementation. The reviewed upstream
[libc++ complex header](https://github.com/llvm/llvm-project/blob/main/libcxx/include/complex)
expresses some inverse functions through intermediate squaring or quotients.
The C99 interface avoids adding such algebraic reimplementations to Axiom.
This source inspection is not a claim that a particular installed Apple SDK
fails a test. The actual target runtime must pass the same references in CI.

## Mathematical and representation contracts

Ordinary real inputs keep the existing real-domain path. Explicit complex
values, including `complex(x,0)`, select the complex principal branch. This
adds meaningful values on the real-axis cuts without changing `acosh(0)` or
`atanh(2)` for an ordinary real input. Signed zero in an existing complex
binding is retained through the native call, so the two sides of a branch cut
remain distinguishable. Hyperbolic inputs and outputs are independent of the
trigonometric degree/radian preference.

Apple documents `casinh` with cuts outside `[-i,i]` on the imaginary axis,
`cacosh` with its real-axis cut below 1, and `catanh` outside `[-1,1]` on the
real axis. Their principal imaginary ranges and one-sided limits follow the
platform functions, including signed zero. See
[casinh(3)](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/casinh.3.html),
[cacosh(3)](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/cacosh.3.html),
and [catanh(3)](https://developer.apple.com/library/archive/documentation/System/Conceptual/ManPages_iPhoneOS/man3/catanh.3.html).

There is no exact symbolic complex arithmetic or arbitrary-precision complex
claim. Inputs are their actual binary64 components. A value written using
`pi` has the existing rounded binary64 coordinate; this adapter does not snap
nearby finite coordinates to a pole by an arbitrary tolerance. The MPFR real
evaluator and the previously implemented complex `sin`, `cos`, `exp`, `ln`
and `sqrt` paths are unchanged.

### Avoiding intermediate overflow in reciprocals

The standard library has no `sech` or `csch` function. For `|Re z| <= 20`, the
adapter uses native `ccosh`/`csinh` followed by complex division. For a larger
positive real part `x`, with `w = exp(-i*y)`, it uses the factored identity

```
sech(x+i*y) = 2*exp(-x)*w / (1 + exp(-2*x)*w*w)
csch(x+i*y) = 2*exp(-x)*w / (1 - exp(-2*x)*w*w)
```

Reflection handles negative real parts. The unit phase comes from native
`cexp`; the code does not double a potentially huge imaginary argument.
Multiplication by the final amplitude uses two `exp(-x/2)` factors. Thus
`2*exp(-x)` can remain representable even when forming `exp(-x)` first would
round to zero. Neither a growing exponential nor an overflowing `cosh(x)`
is needed. `sech(710+i)` and the nonzero subnormal components at `745+i` are
independent reference cases.

The inverse reciprocal functions normally call the corresponding C99 inverse
on `1/z`. If that reciprocal overflows for a nonzero subnormal input, the
adapter evaluates the principal large-argument limit using native `clog(z)`
instead of constructing the unrepresentable reciprocal. In this bounded
region, the omitted corrections for `asech`/`acsch` are of order `|z|²`, below
`2^-2040`; they are far below the rounding of the logarithmic result. `acoth`
uses the exact one-sided identity `atanh(1/z) = atanh(z) +/- i*pi/2`.
The sign is selected from the original component, including signed zero.
Ordinary branch endpoints continue to use the native inverse functions.

### Errors and cancellation

Nonfinite input components are rejected. Zero arguments of reciprocal
operations are `division_by_zero`; the complex inverse tangent poles at
`+1` and `-1` are `domain_error`. A nonfinite result or an entirely underflowed
nonzero `sech`/`csch` is `unsupported_operation` with a binary64 range message.
The latter cannot silently become an exact-looking zero. An individual
component may round to zero while the other component remains representable;
for example, native `ctanh(1000+i)` returns a finite value. The native function
allocates no memory and contains no input-sized loops. Swift checks task
cancellation immediately before and after the bounded native call.

## Verification and remaining target evidence

[ComplexHyperbolic.json](ValidationCases/ComplexHyperbolic.json) contains 77
fixed independent cases. For finite references, mpmath 1.3.0 evaluates the
exact stored binary64 inputs at both 500 and 650 decimal digits; the rounded
components must agree. Signed-zero cut cases use a stated one-sided limit.
The source is reproducible with
`python3 script/generate_complex_hyperbolic_reference.py`; this explicit
developer command uses only the analytic inputs and never reads Axiom output.
The [mpmath hyperbolic documentation](https://mpmath.org/doc/1.3.0/functions/hyperbolic.html)
defines the independent functions, including the inverse reciprocals.

The developer-only source/wheel versions, official URLs and SHA256 values are pinned
in `ThirdParty/development-reference-tools.lock.json`; the original BSD-3-Clause
license is retained in `ThirdParty/Licenses/mpmath-1.3.0.txt`. A separate reference
environment can be installed with `python3 -m pip install --require-hashes -r
ThirdParty/development-reference-requirements.txt` before running the generator.
No such installation is required by Axiom or by the fixed checks below.

The gate consumes the fixed JSON with Python's standard library:

```sh
python3 script/test_complex_hyperbolic_reference.py --native-only
python3 script/test_complex_hyperbolic_reference.py --binary-dir .build/debug
```

Neither command invokes Swift. The second additionally requires the already
built actual CLI/MCP and tests all 74 expressions that can preserve their
fixture inputs through the current text parser. The three negative-zero cut
cases use native/binding tests because a parsed exact decimal zero loses its
sign under the existing rational representation. Raw CLI/MCP requests and
responses, text/structured agreement, executable hashes, source fingerprint,
native symbol references and dynamic linkage are preserved in
`artifacts/complex/ComplexHyperbolicResults.json`.

The initial native-only run passed **77/77 mathematical cases and 11/11 ABI
controls** on Linux x86_64, glibc 2.41, GCC 14.2.0. The receipt is preserved in
[Build53-ComplexNativeReference.json](Evidence/Build53-ComplexNativeReference.json).
It records every result and all four signed-zero assertions, not just a pass
count. The largest observed finite-component difference was 2 ULP; the fixed
gate permits 8 ULP and separately requires every expected nonzero component
to stay nonzero. A fixed absolute error tolerance cannot hide underflow.
The 8 ULP threshold is the acceptance tolerance for these fixed references,
not a claimed whole-domain accuracy bound or correct-rounding guarantee for
the platform C99 implementation. Reference values, input bit patterns and
mpmath version are stored independently of a checkout's absolute path.

Seven new Swift test methods cover those references, alias/degree behavior,
broadcasting, user override and explicit `builtin`, original real domains,
the unchanged high-precision contract, nonfinite input and cancellation.
At this checkpoint the agent has **not run Swift, the rebuilt CLI/MCP, or
the Apple ARM64 runtime**. Those require the root-coordinated build and native
CI. Linux linkage evidence is not macOS functional acceptance, and none of
these checks is a physical UI or accessibility test.

## Root integration result

Build53 passed833 XCTest and58 Swift Testing, including all seven new methods.
The full native C77+11-control check and74 actual CLI/MCP cases per protocol
passed with stable source fingerprint; see [the source-bound record](Evidence/Build53-ReferenceResults.json).
The original initial compile and test-harness failures remain in its archive.
An explicit public C module map fixes incremental visibility of the added ABI;
the expected-error evaluator call occurs outside XCTUnwrap so required errors
are checked without XCTest recording them as unexpected unwrap failures.
Apple ARM64 execution of this new module and physical acceptance still require CI.

## Build 55 Darwin failure and range-reduction repair

The completed [Build 55 native run](https://github.com/airanluo-dot/Axiom/actions/runs/52878383276/job/163700768335)
ran on macOS 27.0.1 ARM64. Its C reference passed 75/77, and its actual CLI and
MCP each passed 72/74. The two failing cases already lost a component at the C
ABI boundary: `tanh(350+i)` returned imaginary zero instead of
`1.793075702114858e-304`; `atanh(1e308+1e308*i)` returned real zero instead of
`5e-309`. Both reported success, and the structured CLI/MCP values preserved
those same zeros. Thus JSON or Swift display formatting is not the first loss.
The original native receipt is preserved in [the failure record](Evidence/ComplexRangeReduction-Before.json).
These observations do not establish the internal implementation of libSystem.

The original C source sends those arguments directly to `ctanh`/`catanh` and
copies `creal`/`cimag` to the scalar outputs. The fixed verifier now also builds
a developer-only wrapper around the unmodified platform functions; every
applicable row records those components as hexadecimal binary64 values next
to the product C ABI result. Actual CLI/MCP responses remain in the same receipt.
An additional Swift test checks the C adapter, MathValue and Codable roundtrip
by component bit patterns, including tiny nonzero values and signed zero.

For `|Re z| > 20`, `tanh` now uses the exact exponentially scaled identity with
`d = exp(-|Re z|)`:

```
Re tanh(x+i*y) = sign(x)*(1-d^4)/(1+d^4+2*d^2*cos(2*y))
Im tanh(x+i*y) = 4*d^2*sin(y)*cos(y)/(1+d^4+2*d^2*cos(2*y))
```

Native `sin`/`cos` reduce the original finite angle, so doubling a huge `y`
cannot overflow. Multiplying the imaginary numerator by `d` twice preserves
subnormal values which would be lost by prematurely rounding `d²` to zero.
The ordinary range still uses `ctanh`; `coth` shares the corrected tangent.

For `max(|Re z|,|Im z|) >= 2^28`, `atanh` uses the exact identity
`atanh(z) = atanh(1/z) + sign(Im z)*i*pi/2`, including the sign of imaginary
zero. The platform `catanh` receives the small finite reciprocal instead of
the large original argument. This is an identity with no omitted series terms;
the large-input threshold simply confines the adaptation to the problematic
numerical range. `acoth` shares this adapter when its reciprocal is large.

All 77 original fixed cases and their tolerances remain unchanged. Twenty-one
additional independent references cover the reduction boundary, conjugate and
odd symmetries, subnormal outputs, large finite angle reduction and both sides
of the large real cut. The 500/650-digit mpmath generator remains development
only. Linux verification of this repair passed 98/98 C cases and 11/11 ABI
controls; it does not establish that the Darwin failure has been repaired.
The next source-bound Mac CI must run these same checks and the actual helpers.


## Actual Build58 Darwin verification

The authorized native job for main `1d0745ae81c70933db1561661dfa92bdc8ed5745` on ARM64/macOS27.0.1 passed98/98 native complex-hyperbolic references and11/11 ABI controls; real CLI/MCP each passed94/94, retaining the original lost-component cases. Complex elementary references passed140/140 natively and through each interface, with11/11 controls; basic complex arithmetic passed36/36 per interface. `Evidence/Build58-NativeCIResults.json` indexes the original unchanged artifact and raw logs. This verifies those source-specific regressions on Darwin. Exact-rational input projection and complete complex-number/physical acceptance remain separate work.
