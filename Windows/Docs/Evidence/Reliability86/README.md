# Windows Build 86 reliability evidence

This index separates observed results, interrupted operations and pending work.
The latest native x64 result is **fully passing** at source [`f6ac730`](https://github.com/airanluo-dot/Axiom/commit/f6ac730cc0ed1905b5ed4cccadd1e5118930a4e4):
[fifth-run result](FifthWindowsRun/Result.json), [unreleased MSI and installation guide](../../Build86-TestPackage.md).
The earlier pending/failure sections below are historical checkpoints, not the current status.
The Windows runs used GitHub-hosted **Windows Server 2025 Datacenter, AMD64**.
The UI suites exercised the native window in its test directory; they are not
Razer hardware, Windows 11 physical-device or MSI-installation acceptance.
The baseline is the unchanged published Build 85 binary, administratively
extracted from its MSI; see its [identity record](ThirdWindowsRun/Baseline85/Identity.json).

## Source and run chronology

| Source | Actions run | Observed outcome |
| --- | --- | --- |
| [`a163818`](https://github.com/airanluo-dot/Axiom/commit/a163818d780946093c75876ecc75fc6bf97ebda2) | [53283739748](https://github.com/airanluo-dot/Axiom/actions/runs/53283739748) | Native transport/file cases and shared studio/recognition passed; WinUI compilation failed at the MSVC PCH boundary. Fixed-window UI tests did not run. [Record](FirstWindowsRun/Result.json). |
| [`4b6c5ec`](https://github.com/airanluo-dot/Axiom/commit/4b6c5ec3cafe65e9edaf4f242471beaa56b0dddf) | [53286771993](https://github.com/airanluo-dot/Axiom/actions/runs/53286771993) | WinUI compiled and 111 presentation checks passed. Both new UI suites stopped in their click driver before any product assertions. [Record](SecondWindowsRun/Result.json). |
| [`0196834`](https://github.com/airanluo-dot/Axiom/commit/0196834f80a3215c36d53d46bfbdda510750cec4) | [53288710491](https://github.com/airanluo-dot/Axiom/actions/runs/53288710491) | 14 draft and 12 ink assertions passed; five draft and two ink scenarios remained interrupted. Presentation had 118 passes and one failure; the existing interaction suite also recorded a save error. This was not a passing complete Windows gate. [Record](ThirdWindowsRun/Result.json). |
| [`4ccf385`](https://github.com/airanluo-dot/Axiom/commit/4ccf3851f5c46f3b5dc04c38f8d2318757a890c7) | [53291258102](https://github.com/airanluo-dot/Axiom/actions/runs/53291258102) | 24 native, 120 studio, 88 recognition and 41 original interaction checks/events passed; 33 draft and 14 ink assertions passed. Sharing-control and native-dialog driver failures kept the full gate red. [Record](FourthWindowsRun/Result.json). |
| [`f6ac730`](https://github.com/airanluo-dot/Axiom/commit/f6ac730cc0ed1905b5ed4cccadd1e5118930a4e4) | [53295013882](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882) | Complete x64 job passed: 49 draft, 17 ink, 24 native, 122 presentation, 88 pre-install / 9 installed recognition checks; studio 120 events before and after install; installed UI 45 events; 426 payload hashes, enforced outbound isolation and uninstall passed. [Record](FifthWindowsRun/Result.json). |

Original artifact IDs, SHA256 values and job links are in each run record.
The first two runs' handwriting input was later found to contain only stroke
endpoint chords. Do not use those images as evidence of a complete handwritten
fraction. The third run used real MOVE input and independently checked all curves.

## Third-run old/new UI comparison

Sources: Build 85 [`DraftUI`](ThirdWindowsRun/Baseline85/DraftUI.json) and
[`InkUI`](ThirdWindowsRun/Baseline85/InkUI.json), versus `0196834`
[`DraftUI`](ThirdWindowsRun/DraftUI.json) and [`InkUI`](ThirdWindowsRun/InkUI.json).

| Operation actually exercised | Build 85 observation | `0196834` observation |
| --- | --- | --- |
| Delayed Apply/Save, followed by newer typing | Initial Save intent did not complete; duplicate rows appeared. See the exact sequence below. | First Save intent completed with one row containing the latest `2+4`. |
| Select table A, style B, export CSV | Editor remained A, but CSV contained B's `91/93` data. | CSV contained A's `11/13` data. This proves CSV selection only. |
| Select B while its response is delayed, type `y=7`, save | Editor initially showed A; saved A became `y=7`, while B remained `y=3`. | B bound immediately; saved A remained `y=x` and B became `y=7`. |
| Fast A then B selection | One selection acknowledgment; final editor showed A. | Two acknowledgments; final editor showed B. |
| Confirm unchanged coordinate fields and save | Both distinct minima rounded to `1` / binary64 `3FF0000000000000`. | `1.0000000000000002` and `1.0000000000000004` retained bits `3FF0000000000001` and `3FF0000000000002`. |
| Recognize ink, switch to 2D before the reply, inspect review original | Original-image coverage was `0.09884 / 0.38889`; review used the wrong canvas. | Coverage was `0.99709 / 1.0`; review retained the dispatched ink. |
| Type `7+8` during recognition, then adopt `2/4` | Adoption replaced the editor with `2/4`; the saved document omitted `7+8`. | Editor and saved document retained `7+8` alongside `2/4`; reopening showed `15` and exact `1/2`. |
| Clear canvas, request text OCR from the selected image | No OCR review appeared during the observation window; text was empty. | Review contained the selected image's `ORANGE LEMON`. |
| Switch documents with unsaved ink, then Cancel | No save/cancel choice was offered; the switch proceeded. | Cancel was offered and retained the original document and ink. Saving before a completed switch remained unverified. |

### Exact queued-save sequence and counting caveat

The test opened a new document, entered `2+3`, paused the real studio process,
clicked **Apply twice**, pressed **Ctrl+S**, entered `2+4`, then resumed the process.
Build 85 logged three `add` replies and three rows before the Save wait expired.
Only the baseline then used an **additional Ctrl+S** to inspect a saved result:
that added a fourth row, yielding three `2+3` rows and one `2+4` row.

Do not describe this as “two Enter presses create four rows.” The test used Apply
clicks, an initial Save intention and a baseline-only recovery Save. The fixed
binary completed the initial intention without that additional Ctrl+S.
An explicit subsequent same-value addition created a second, distinct `2+4` row
in the fixed binary. Build 85 also appended a distinct row, but to its already
contaminated four-row document; its failing total-count assertion is not a
separate failure to permit intentional equal rows.

### Passed behavior that was already correct in Build 85

Both binaries drew the complete fixture with screenshot coverage `1 / 1` and
returned the actual model candidate `\frac { 2 } { 3 }`, without an injected
transcript. Both saved all **27 original landmarks (12/2/13)**, the unchanged raw
recognition result and the reviewed source `2/4`. Both reopened that correction
as exact `1/2` without changing the evidence file's SHA256. These are preserved
capabilities, not evidence that Build 85 calculated the correction incorrectly.

Both also retained the initial cancelled statistics draft and the newer editor
text in the delayed-selection case; the latter's old defect was the wrong
document row being written. The fixed binary alone exercised engine cancellation:
it returned in **1,400 ms**, retained `8+7`, and wrote a readable recovery copy
containing the confirmed `2+3` row and the unapplied draft. Build 85 lacked that
command and was explicitly not tested for it.

## Incomplete paths: do not count as passed repairs

| Path | Third-run stopping point |
| --- | --- |
| Table draft mean 4, invalid columns, histogram and reopening value 9 | Only the first statistics cancellation completed; the second menu item hovered without activating. |
| TSV export after styling B | CSV completed, but the TSV menu item did not activate. |
| SVG export and unchanged style precision | Row-center right clicks landed in the blank area beside a short formula image. The inner Grid lacked a hit-test background; the context menu did not open. Style values in an `expected` dictionary are not measured results. |
| Restart after cancellation | The restart item remained hovered; no second process start or restore handler ran. Cancellation passed, restart did not execute. |
| Save unsaved ink and finish document switching | First Cancel worked; the second example-menu activation did not occur. The old binary retained three strokes after switching, but the fixed successful-switch clearing path did not complete. |
| Occupied ink-file replacement and dirty-state preservation | The overwrite prompt was present, but its actual Yes ID was `CommandButton_6`, not `6`. Neither binary entered the intended write-failure branch. |

Third-run fixed counts are **26 executed assertions passed plus seven interrupted
scenarios**, not 26 completed acceptance cases. The later pointer/button, exact
native-button-ID, row hit-area and save-observer changes require their own Windows
results. Tests now wait for a real Save receipt before reading the destination;
the third-run permission error and the pending independent sharing control remain
documented in [its run record](ThirdWindowsRun/Result.json).

## Other evidence and scope

- [First native Win32 harness](FirstWindowsRun/NativeReliability.json) and
  [environment](FirstWindowsRun/Environment.json): real transport and atomic-file cases.
- [Presentation before](Presentation-Before.json), [portable presentation](Presentation-Portable.json),
  [second native presentation](SecondWindowsRun/Presentation.json) and
  [third native presentation](ThirdWindowsRun/Presentation.json): distinguish portable
  layout checks from actual DirectWrite/Direct2D/WIC execution.
- [Surface save diagnostic](SurfaceSave-Native-Diagnostic.json): retained native occupied-file
  failure details; the third run's exact error-code expectation failed despite preserved bytes.
- [Draft target evidence](DraftTargets-Portable.json) and
  [recovery evidence](Recovery-Portable.json): Linux shared-engine/coordinator reproductions
  and fixes, not Windows UI execution.

The new recovery-copy, close-save/new-setting, renamed-column and queued-selection
UI paths are pending Windows results at this checkpoint. New-process startup failure
UI work was deferred while the existing driver failures were corrected. MSI installation
and downstream Mac/Windows Arm jobs did not execute in the first three runs because
their prerequisite Windows gates failed. No release or hardware acceptance is implied.


## Fourth-run additions

[Source-specific record](FourthWindowsRun/Result.json), [draft UI](FourthWindowsRun/DraftUI.json),
[ink UI](FourthWindowsRun/InkUI.json), [native cases](FourthWindowsRun/NativeReliability.json),
[actual sharing control](FourthWindowsRun/ReadSharing.json), [original interaction](FourthWindowsRun/OriginalInteraction.json),
[studio](FourthWindowsRun/StudioResults.json) and [recognition](FourthWindowsRun/Recognition.json).

Fourth-run native UI now completes TSV/SVG explicit selection, exact unchanged style fields,
Save/close with a newer setting, cancellation and explicit restart, and saving ink before a document
switch that clears the old canvas. Reordered table-column names and values also reach real statistics.
The remaining invalid-column and occupied-ink-write interruptions were unrecognized native confirmation
buttons; the recovery Open dialog used Edit/1148 instead of the assumed FileNameControlHost/Edit1001.
These reports do not yet complete the original mean-4/histogram and recovery-picker scenarios.

ReadSharing's original positive-control assertion was false for ordinary MoveFileExW: the actual
ShareDelete reader still produced code 5 with complete unchanged bytes. The next control asserts that
refusal and retries the identical operation only after the same reader closes. The Get-Content control
already demonstrated a refused rename during its active callback and a successful identical retry
when reading completed. Original failures remain preserved; no production protection is removed.

Committed JSON mirrors normalize only UTF-8 BOM/line endings and trailing layout whitespace.
All parsed values, failures and messages are unchanged; original ZIP bytes are identified by each
run record's artifact SHA256 and remain in the referenced Actions artifacts.

## Fifth-run completed x64 result

The entire [native x64 job](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165047733725)
passed at `f6ac730`. Its product sources are unchanged from `4ccf385`; this follow-up corrected the
observed native-dialog selectors and sharing-control assumption, then executed every original data
assertion. No assertion was removed and no failed prerequisite was bypassed for MSI packaging.

- [Draft UI](FifthWindowsRun/DraftUI.json): **49/49**, no issues or omitted scenarios.
- [Ink UI](FifthWindowsRun/InkUI.json): **17/17**, no issues or omitted scenarios.
- [Native transport/file cases](FifthWindowsRun/NativeReliability.json): **24/24**; this includes three
  old-behavior controls, eleven repaired transport cases and ten repaired file cases.
- [Native presentation](FifthWindowsRun/Presentation.json): **122/122** = 38 numeric checks,
  3 axis checks, 70 formula glyph/raster checks and 11 Surface/independent-rename checks.
- Shared studio: **120 events before and after installation**. Recognition: **88 before / 9 after**.
- [Installed original interaction](FifthWindowsRun/InstalledInteraction.json): **45 events**, zero issues.
- [Reference cases](FifthWindowsRun/References.json): **377 through CLI**, **377 through MCP**,
  and **246 native DLL checks**, zero failures.
- [Installation](FifthWindowsRun/Installation.json): all **426 files** matched; actual installation
  and removal returned **0**; documents survived removal; app/CLI/MCP outbound firewall isolation
  was active during the installed checks and was removed afterwards. Both MSI and Axiom.exe are unsigned.

The complete reports ZIP was downloaded and verified against GitHub's SHA256
`3b3c0de3e6a3e7d131a6dbe4341cf353e6ae6fb3c17920f26c699e271c36c042`.
[Mirrors.json](FifthWindowsRun/Mirrors.json) maps every retained JSON/PNG to its original artifact path
and digest. PNGs are byte-identical originals. The MSI is an unreleased Actions test artifact;
[download, SHA256, installation and signature details](../../Build86-TestPackage.md) are separate from
the immutable Beta 1 release records.

### Newly complete old/new comparisons

The fifth run re-executed the unchanged published Build 85 with the same scenario scripts.
Its [identity](FifthWindowsRun/Baseline85/Identity.json), [draft report](FifthWindowsRun/Baseline85/DraftUI.json)
and [ink report](FifthWindowsRun/Baseline85/InkUI.json) retain every old failure and interruption.

| Actual operation | Build 85 | Build 86 |
| --- | --- | --- |
| Unapplied `1,2,9` draft → statistics | Mean 2, sum 6, maximum 3 | Mean **4**, sum **12**, maximum **9** |
| Unapplied draft → histogram → save/reopen | Chart reloaded `1,2,3`; saved/reopened third value 3 | Chart includes bin 9; editor, saved file and reopen all retain **9** |
| Renamed/reordered columns → first-column statistics | Old labels; mean 12 / sum 24 | Draft labels; mean **13** / sum **26**; Cancel does not apply |
| A selected, B styled → CSV and TSV | Both contain B's 91/92 and 93/94 | Both contain A's **11/12 and 13/14**; B alone receives the style |
| Save-on-close with a later coordinate edit | Old save closes the process; file keeps xMin=-10 | Window and recovery remain; second save closes with **xMin=-8** and `8+7` |
| Open this window's own recovery | Original recovery disappears; document closes without a save choice | Original hash survives a new checkpoint and Cancel; **Save As** writes the changed document and leaves the formal original unchanged |
| Export ink while a target reader disallows replacement | Direct write changes the 28-byte old file to 3475 bytes and clears dirty state | Reports access denied; original **28 bytes and SHA256** survive; dirty prompt and Cancel remain available |

The queued duplicate-submit comparison retains the exact counting caveat above: Apply twice plus an
initial Save, newer typing, and a **baseline-only extra Save** yielded four old rows. The fixed first
Save produced one `2+4`; an intentional new equal-valued row produced two distinct IDs. Do not describe
this as two Enter presses alone creating four rows. SVG and untouched style precision now pass on the
fixed binary; their old-binary right-click scenarios still stopped before those particular assertions.

The same fifth-run ink checks preserve actual raw recognition `\\frac { 2 } { 3 }`, all 27 source points,
reviewed source `2/4`, exact reopened `1/2`, and separately typed `7+8=15`. Build 85 already preserved
the 27-point receipt and `1/2`; the newly repaired paths are dispatch-original selection, later typing,
Clear/selected-image OCR, unsaved-ink switching, and failed export preservation.

Cancellation stopped the suspended actual studio process in **1420 ms**, kept the confirmed row plus
independent draft, and an explicit new process restored the confirmed snapshot in **47 ms** without
replaying the unconfirmed write. Later `8+8` updated the same single row and saved result 16. Native
blocked-read/write probes used a **300 ms test budget**, reporting 297/296 ms; production defaults
remain 30 seconds for ordinary requests and 120 seconds for recognition.

### Current limits

The new suites execute in the compiled test directory; the installation stage verifies the same
payload byte-for-byte and independently runs installed studio, recognition, exports and original UI
interaction. It does not repeat the entire added 49/17 suites under the installed path. The host is
Windows Server 2025 x64, not the user's Razer or an Arm emulator. Mac Build 79 and Windows 11 Arm
follow-on job states are kept in [Result.json](FifthWindowsRun/Result.json), separate from this passing x64 job.

The startup-failure injection sequence remains unexecuted. Existing-target final identity inspection
followed by path replacement still has a narrow external rename race; this is not a file-ID compare-and-swap.
Clean installation passed, but an in-place installed Build 85 → Build 86 upgrade was not exercised.
The historical roughly 200-second Build 84 review failure remains causally unproven. No physical
pen/high-DPI/long-document acceptance is claimed. See the test-package guide for the PDF raster limitation.

Published Windows Beta 1's 12 assets and Mac Beta 1's four assets were read-only compared against the
saved release receipts: IDs, names, sizes, server-reported digests, release bodies and tag targets are
unchanged. [Comparison record](PublishedAssetsUnchanged.json). This comparison is not a new complete
download of every published file. No Mac branch or PR #9 operation was performed.

### Published Mac Build 79 readback completed

The [Mac job](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165054126217) subsequently
passed on **macOS 27.0.1 arm64** using the immutable published Build 79. It verified the original ZIP
digest and app signature, then both original CLI/MCP helpers opened, edited and saved all **10**
documents from the installed Windows Build 86. [Readback record](FifthWindowsRun/Mac79Readback.json)
preserves per-file input/output hashes and the original ink/correction receipt with exact `1/2`.
All ten input hashes were checked against the downloaded installed-Windows originals, and all ten
output hashes against the downloaded Mac files. The Mac report ZIP SHA256 is
`807589a1761a6b6e96a883ba517504e73a8e7804f9d05d6898df992b86434c59` and was independently verified.

This proves the Mac side of this current exchange. The Build 86 Mac-edited return was not replayed
on a native x64 runner; the separate Windows 11 Arm job attempts that return with the same x64 MSI
under emulation. Its current outcome remains separate in Result.json. The already passing Build 85
native x64 return is historical evidence and is not relabelled as a Build 86 run.

### Windows 11 Arm: background checks passed, desktop blocked by first-run privacy setup

The [Arm job](https://github.com/airanluo-dot/Axiom/actions/runs/53295013882/job/165056236282) completed
with **failure** on Windows 11 Enterprise **10.0.26200 / ARM64** using the exact same x64 MSI.
It downloaded the MSI artifact with its recorded digest, installed successfully, verified all **426**
files, passed **16 engine checks**, **120 studio events**, **9 installed recognition checks** and
**five exports**, then uninstalled successfully with documents preserved. Outbound blocks were enforced,
but the overall offline/installed-window gate did not pass.

The actual [captured screen](FifthWindowsRun/Windows11Arm/PrivacySetupForeground.png) shows Windows'
first-run privacy setup, not Axiom. [Window.log](FifthWindowsRun/Windows11Arm/Window.log) records that
Axiom loaded and reached Workspace ready in the background, but the dark keyboard command produced
no expected theme receipt. [Installation.json](FifthWindowsRun/Windows11Arm/Installation.json) retains
`failedStage=installed window`, `launched=false`, `uiPassed=false`. The full installed Interaction suite
and Mac-edited return were not reached. The report ZIP was independently downloaded and matched
`7d3ea237197c512057434f4f2c939b1bb2129fce49054d09789e0057f2e12bbe`.

The overall workflow therefore remains red while **native x64 and Mac reader jobs are green**.
Do not call this a passing Arm GUI test, an Arm-native build, or evidence that Axiom's visible dark
theme failed on an unobstructed desktop. A future Arm check can reuse this exact MSI on an initialized,
interactive cloud desktop and exercise only the unfinished window/Mac-return paths. No new x64 build
or physical-user acceptance is required to record that separate result.
