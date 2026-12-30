# Native import queue and MathML clipboard routing

## Confirmed import loss and correction

`WorkspaceView` previously returned success for every nonempty URL drop, then
`importURLs` returned immediately when another import was active. A second
accepted batch could therefore disappear without being read or reported.

The drop callback now returns the result of enqueueing the actual URLs. A
single task drains batches in arrival order, retaining each original batch's
URL order and explicit repeated URLs. The sidebar reports pending file count.
Empty drops return false. The file-picker command reports why it is temporarily
unavailable while existing work is being drained.

The existing batch body still uses security-scoped access and
`NativeWorkspaceImport.read` with `NSFileCoordinator`. Insertable tables/images
are committed before opening full documents, as before. Native documents open
independently; converted workspaces retain their definitions/settings and use
the existing empty-document or save-a-copy paths. Original files are not
rewritten by the queue. Failures from processed batches are reported together
after the drain finishes.

Cancel stops the active task and clears requests already waiting. Completed
imports remain; cancellation is not an undo operation. A new explicit drop that
arrives while cancellation is finishing queues for a new task. It cannot replace
the active batch or be erased by its stale completion. Closing the view uses
the same cancellation path, preserving the existing exception while the system
is opening an imported document.

`NativeImportQueueTests` covers an active import receiving later batches, batch
ordering, repeated URLs, cancellation followed by a new drop, stale completion
and empty-drop rejection. These are queue-state tests, not fabricated file I/O
or a claim that the native drop interaction has been exercised physically.

## XML-only MathML paste

The native formula field now advertises the system XML pasteboard type as well
as the existing MathML types. XML-only data reaches the existing shared MathML
importer even when its root uses a namespace prefix, such as `m:math`. The old
substring filter could not recognize that root.

Root/element validation and entity restrictions remain with `MathMarkup.parseMathML`; an
arbitrary XML document is not treated as a valid formula. Explicit MathML flavors
retain their existing priority, and a plain-text flavor retains its previous
priority over generic XML. Formula export and function-context parameters are
unchanged by this routing correction.

`NativeMathMLPasteboardTests` uses an actual unique AppKit pasteboard and
`NativeFormulaTextView.readSelection` to deliver a namespaced XML fraction to
the shared importer and mathematical engine. It also checks rejection of a
non-MathML root and a DOCTYPE/entity declaration, and preserves plain-text
priority. This is programmatic AppKit coverage; manual paste/drag, VoiceOver,
save-panel cancellation and window-reuse behavior still require native checks.

## Verification checkpoint

Build 47 passed all four queue-state XCTest methods in the coordinated Linux
run: 74 targeted XCTest, followed by 717 full-suite XCTest and 49 Swift Testing
cases. The new AppKit pasteboard tests and actual macOS View behavior still
await native execution. Queue-state success does not claim physical drag/drop,
file-picker, save-panel or window-reuse acceptance. Full results and source
identity are recorded in `Verification-2026-12-31.md` and the Build 47 receipt.
