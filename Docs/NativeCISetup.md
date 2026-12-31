# Independent native library and recognition checks

The [PR test merge](https://github.com/airanluo-dot/Axiom/actions/runs/52904469752/job/163786840035)
ran on an Apple Silicon Mac with macOS 27.0.1 and Xcode 27.1. The original
[receipts and job steps](Evidence/Cloud-PR1-010c6f1.json) bind both raw ZIP
archives to the tested tree. In the native archive, inspect
`artifacts/native-flint-functions/Results.json` and `.native-math/logs/flint.log`.
The build and installed FLINT hashes differed. The old guard failed before
running the three upstream functions.

FLINT 3.6.0's locked `Makefile.in` copies the library and its aliases, then
runs `install_name_tool -id` on Darwin to set the installed path. The verifier
checks the test sources and Makefile against the locked archive. On macOS it
checks the installed ID, replays the command through an unversioned alias on a
private copy of the build image, then requires equality of the resulting SHA256
and the installed image. It records command output and both IDs. On Linux it
retains direct byte equality. The installed binaries and upstream sources must
remain unchanged. The named tests must report PASS as well as exit successfully.
A failed identity check remains fatal even when the independent tests run.

GitHub's [status check behavior](https://docs.github.com/en/actions/reference/workflows-and-actions/expressions#status-check-functions)
made an unrelated earlier failure skip the old formula preparation step.
The native test host consequently lacked the compiled model and pen source.
The original error is recorded under `formula.load-local-model`. The relocated
app had its separately compiled model and produced the fraction through both
interfaces. The final diagnostic failed for the missing isolated PNG.

Model restoration, pen staging and model compilation now run independently
unless cancelled. We retain the full native suite, isolated raster, packaged
recognition and native UI checks. All product test failures fail the workflow.
No fixture injects the expected mathematics into recognition. The release gate
still requires full scope and physical acceptance.
