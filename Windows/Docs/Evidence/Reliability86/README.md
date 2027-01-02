# Windows Build 86 reliability evidence

This index separates observed results, interrupted operations and pending work.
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
