# Shared document file organization

Original requirement: AGENT-012. Work continues the one complete Beta target;
this is not a release stage and does not claim native acceptance.

## Baseline and isolated ownership

Branch: `codex/file-management-20261231`.
Integration base: `03c7a159de467f8f2507a90a8b2d599e0831c582`, whose parents preserve
latest cloud at branch creation (`5d914fbe18fcaa5556ed4565bc25a97f944eaeab`) and verified
file listing (`c6fd58a327e299a05bc748118c9c8f43433a98f6`). No existing cloud history is
replaced. The first checkpoint adds only a fixed executable fixture, its checker,
a focused Linux workflow and this record; product Sources are unchanged.
The original actual baseline is preserved below; no file-organization product methods were present in that run.

## Shared operation contract

| Operation | Required arguments | Behavior |
| --- | --- | --- |
| `document.move` | `path`, `destination`, `expectedRevision` | Move or rename the original file without overwriting an existing destination. Preserve original bytes, internal ID and revision. |
| `document.copy` | `path`, `destination` | Copy original bytes to another path; optional `expectedRevision` checks the source. This is a raw file copy, not a new document identity. |
| `document.trash` | `path`, `expectedRevision` | On macOS, use the real Foundation Trash service and return its actual resulting path. Other platforms report unsupported and retain the file. Never permanently delete. |
| `directory.create` | `path` | Create one empty directory under an existing parent; refuse an existing file or directory. |
| `directory.list` | `path` | Return sorted typed entries. `recursive` defaults to false; `maximumItems` defaults to 10,000 and is bounded to 1...100,000. Exceeding the limit reports an error, not a truncated success. |

Both source and destination go through the existing configured workspace root
resolver. No new access policy is introduced. Moves/copies require an existing
destination parent; callers can create it explicitly. Hidden entries stay skipped
and directory symlinks are not traversed. Entry kinds are `file`, `directory`,
`symbolicLink` and `other`, so a `.axiom` directory never becomes a document file.
File metadata errors remain errors. Listing checks cancellation while traversing.

Successful copy/move results contain `source`, destination `path` and the unchanged
`document`. Trash additionally reports `trashed: true` and only the actual system
path (or null if the system does not provide it). Directory creation returns
`path` and `created: true`; directory lists return `path`, `recursive` and
`entries` of `path`, `name` and `kind`.

On macOS, Foundation coordination uses the URLs actually passed to its accessor.
Coordinated writes use the moving option and notify file presenters of the new
location after success. The related-item extension request before a move is
specific to hosts with the App Sandbox entitlement. It is unnecessary in the
unsandboxed app and helpers. The Trash destination always comes from the system.
When two paths refer to the same parent and name, receipts keep the authorized
spelling of that parent. Source file links still identify their resolved targets.
Missing parents produce a stable directory error before coordination and are
checked again by the accessor. Relevant primary documentation:
[coordinated writes](https://developer.apple.com/documentation/foundation/nsfilecoordinator/coordinate(writingitemat:options:writingitemat:options:error:byaccessor:)),
[willMoveTo](https://developer.apple.com/documentation/foundation/nsfilecoordinator/item(at:willmoveto:)),
[didMoveTo](https://developer.apple.com/documentation/foundation/nsfilecoordinator/item(at:didmoveto:))
and [Trash](https://developer.apple.com/documentation/foundation/filemanager/trashitem(at:resultingitemurl:)).
These are implementation contracts; documentation lookup is not runtime evidence.

## Fixed actual checks

`Tests/Fixtures/document-file-reference.json` fixes **36 requests per actual
executable**. The checker creates original, protected and Trash-control documents
through the real API, then independently changes only the original JSON whitespace
to verify byte-preserving copy/move. It tests rename, relocation, both copy modes,
revision conflicts, destination collisions, path boundaries, typed shallow and
recursive listings, hidden/link behavior and resource/type errors. It reopens real
results. On Linux, Trash checks only explicit unsupported errors and unchanged
bytes. On macOS, it must inspect the real returned Trash path and restores only
that synthetic fixture for cleanup. No user files are used.

```sh
python3 script/build_native_math.py --check
python3 script/verify_swiftmath.py
swift test --parallel --filter 'AxiomDocumentTests\.(DocumentListingTests|DocumentTests|DocumentFileOperationsTests)/|AxiomAutomationTests\.(AutomationTests|FileOperationsTests)/' --xunit-output artifacts/file-management/tests.xml
swift build --product axiom
swift build --product axiom-mcp
python3 script/test_document_file_reference.py
python3 script/test_document_list_reference.py --output artifacts/file-management/DocumentListReferenceResults.json
```

Default new receipt: `artifacts/file-management/ReferenceResults.json`.
The previous 21 shared controls and unchanged 14-request listing fixture run
independently of new-operation failures. Raw process input/output and file
inventories are retained. Original failed inputs and expectations must remain
unchanged when product methods are added.

The root integration owns version/coverage, reference-suite registration and the
single native validation batch. Existing system Rename, Duplicate and Move To
menus are not reimplemented. Actual App Intents, file presenters, native menus,
Trash, Finder and the complete original requirement remain pending runtime and
acceptance evidence.

## Original actual baseline

[Run 52949657115](https://github.com/airanluo-dot/Axiom/actions/runs/52949657115)
finished for source `3286cbe34a75864b187b99763f8191cfd21a6286`, Linux x86_64
with Swift 6.2.4. The native dependency and SwiftMath checks passed. The cache log
explicitly reported no matching entry. Its Sources tree
`9d863226b17c5bf5a3b3abed9706bdc24e97a799` matches integration base
`03c7a159de467f8f2507a90a8b2d599e0831c582` exactly.

The original **21/21 shared XCTest** and **14/14 document-list requests in each
executable passed**. The new file-organization fixture executed all **36 requests
per executable** and passed **6/36** in CLI and MCP. Each adapter rejected the 28
unregistered operation requests: CLI used the shared `Unknown operation` error;
MCP returned its real `-32602 Unknown tool` JSON-RPC error. Two later reads failed
because their missing copy/move operations had not produced files. The six passed
controls were the three actual creates and original/source/protected reads. No
protocol/setup issue was recorded. These failures are preserved, not converted
into accepted negative-case passes. Native Trash did not run.

Permanent [manifest](Evidence/FileManagement-Before/Manifest.json),
[raw job log](Evidence/FileManagement-Before/Job.log),
[XCTest XML](Evidence/FileManagement-Before/tests.xml),
[original file-operation requests and replies](Evidence/FileManagement-Before/ReferenceResults.json),
[existing listing controls](Evidence/FileManagement-Before/DocumentListReferenceResults.json)
and [source identity](Evidence/FileManagement-Before/SourceIdentity.json) bind each
result to this exact original source.

Before implementing the product, cloud advanced to
`016a33a5b71317aa28164c41b10bc862611753a9`. Its later document-list alias/root/
cancellation behavior, two additional scope tests, unchanged original fourteen
listing inputs plus two scoped alias queries, statistical-tool descriptions and
parallel bin-projection work must all remain intact. The old baseline score is
not a score for that newer tree. New file-organization edits will be applied to
an explicit merge of both histories, and the combined source must run again.

## Product implementation checkpoint

Integration commit `53451b8b08bc3e12261d22890ce8124ba11fc5b1` preserves the entire
`016a33a5b71317aa28164c41b10bc862611753a9` cloud tree and this branch's original
baseline/evidence history. Its parallel document-list implementation, scope tests,
statistical registry changes and bin-projection tests are not replaced.

New `Sources/AxiomDocument/DocumentFileOperations.swift` provides copy, move,
Trash, one-directory creation and bounded typed listing. It uses native
`FileManager`, and on macOS, `NSFileCoordinator` with actual accessor URLs.
Moves issue `willMoveTo` and `didMoveTo` within the coordinated write. Trash is
coordinated as removal from the original path, calls the real `trashItem`, and
retains its returned destination. An already-stale Trash request is rejected
before asking file presenters to accommodate removal; the revision is checked
again inside the operation. Linux returns an explicit macOS Trash error.

A shared `DocumentWriterLocks` helper retains the existing `.lock` file and
`flock` convention, acquires multiple paths in stable order, and releases them
on error. The existing `saveLocked` body uses this helper without changing its
revision checks or atomic save. Like the original save contract, these locks
coordinate cooperating writers; they are not a claim of transactional protection
against arbitrary noncooperating filesystem writes or across volumes. Lock files
are real entries and are retained in the new directory inventory, not disguised
as Axiom documents.

`Sources/AxiomAutomation/FileOperations.swift` routes all five operations through
the existing root resolver. The registry includes input/result schemas and real
write annotations. No separate CLI, MCP or App Intent file implementation exists.
New shared tests cover original-byte/ID/revision preservation, Unicode path
rename/relocation, stale/collision failures, aliases, directory types, cancellation,
a copy-versus-save destination race, root boundaries and ordered asynchronous
batch results. The new 14 XCTest methods supplement the previous 21 controls;
the integrated two listing-scope tests are included as well.

This checkpoint is **not a test success claim**. Its source must run the original
36 requests per executable unchanged, the existing listing fixture plus its
parallel scoped-link queries, and the combined shared tests. Actual Mac Trash,
coordinator/presenter behavior, native UI and App Intents remain for the root's
unified native batch. No version or original coverage ID is modified.

## Actual successful Linux result

[Run 52951890939](https://github.com/airanluo-dot/Axiom/actions/runs/52951890939)
completed successfully for product source
`846bccc54b91521402d7b5e6a746bdad00cb0829`. The real XML contains **37/37 passing
XCTest cases**. The actual CLI and MCP each pass **36/36** original file-operation
requests, with fixture and checker SHA-256 identical to the original failed run.
The prior document-list fixture remains **14/14 per executable**, and the two
additional scoped alias queries in each executable pass as well. Both native
dependency checks passed and the actual cache log reports a matching hit.

The source identity records Linux x86_64, Swift 6.2.4, Sources tree
`c66f2ec568deb010dab0b71564568edc8dc2e8de`, and source fingerprint
`2e402bf6d0fd1c139fe61fa669c9131f151b3c71c5123521756893b2f985b088`.
The independent source snapshot includes the parallel `016a33a5` history before
the five operation implementations. It is not evidence for later cloud commits.

Actual requests verified two raw-byte copy modes, same-directory rename and
relocation, unchanged document identity/revision on copies and moves, rereadable
outputs, protected destinations, stale/malformed/missing preconditions, workspace
boundaries, typed depth/hidden/link behavior, complete bounded listings and invalid
input errors. Shared XCTest also ran the save-versus-copy destination race,
cancellation and asynchronous batch behavior.

**Native Trash did not execute.** On this Linux run, the valid/stale Trash requests
verified explicit platform rejection and unchanged original bytes. The receipt
records `nativeTrashExecuted: false`; neither those checks nor the conditional
macOS source are a macOS acceptance result. Native coordination/presenters,
real Trash paths and cleanup, system File menu actions, Finder and App Intents
still require the unified actual Mac run and relevant usage acceptance.

Permanent [manifest](Evidence/FileManagement-Passed/Manifest.json),
[raw job log](Evidence/FileManagement-Passed/Job.log),
[XCTest XML](Evidence/FileManagement-Passed/tests.xml),
[source identity](Evidence/FileManagement-Passed/SourceIdentity.json),
[all file-operation requests/replies/inventories](Evidence/FileManagement-Passed/ReferenceResults.json),
[all listing and scoped-alias controls](Evidence/FileManagement-Passed/DocumentListReferenceResults.json),
[run summary](Evidence/FileManagement-Passed/RunSummary.json) and
[bounded source-only review](Evidence/FileManagement-Passed/SourceScopeReview.json)
are retained. GitHub's artifact digest is recorded as metadata, not represented
as an independently downloaded archive checksum.

The writer locks preserve the existing caller-path naming for direct
`DocumentStore.save` calls. Public automation resolves paths before dispatch;
the copy-versus-save race uses the same resolved destination. A lower-level caller
saving through a distinct unresolved alias has not been established to share the
canonical target's lock. This old direct-store boundary was not expanded or
reported as verified by the source review.

Register `python3 script/test_document_file_reference.py` in the shared reference
runner. Its fixed count is 36 operation requests per actual executable and its
receipt is `artifacts/file-management/ReferenceResults.json`. The evidence-only
follow-up preserves the tested product Sources and does not trigger another build.
Version/coverage and the unified native batch remain owned by root integration.
No original requirement ID, Beta number, release tag or acceptance status changes
because of this bounded Linux result.

## Additional integration checks

[File organization results](Evidence/Cloud-FileOperations67.json) include a
separate three-operation regression per helper. Resolving an existing
destination link to a missing file previously created that target. Copy,
move and directory creation now resolve the parent and check the actual final
entry before creating anything. All three errors preserve the private fixture
tree byte-for-byte. Source aliases still have their documented target semantics.
The original Linux verification and those new controls are separate from
macOS system Trash and coordinated file presenter validation.
