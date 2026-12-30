# Structural formula selection and AppKit accessibility

## Scope of this change

The native formula editor already supports atomic text editing, slot labels,
keyboard navigation, input-method composition and document/draft undo. Its
whole-structure selection was previously represented by an internal node ID
and a visual highlight. A focused numerator could expose the selected text `1`
while Copy or Delete operated on the entire fraction `1/2`.

The structural scope is now exposed separately through the focused field's
AppKit accessibility help and custom actions. The actual text value,
`accessibilitySelectedText()` and `accessibilitySelectedTextRange()` still belong
to that one `NSTextView`. The implementation does not override those properties,
invent a cross-node character range, or replace the field's value with the
whole formula.

## Documented native interfaces

The implementation uses these public Apple interfaces:

- [setAccessibilityHelp](https://developer.apple.com/documentation/appkit/nsaccessibilityprotocol/setaccessibilityhelp(_:)) supplies contextual help independently of the element's text value.
- [NSAccessibilityCustomAction](https://developer.apple.com/documentation/appkit/nsaccessibilitycustomaction) exposes named actions to assistive applications, including the VoiceOver Actions rotor.
- [setAccessibilityCustomActions](https://developer.apple.com/documentation/appkit/nsaccessibilityprotocol/setaccessibilitycustomactions(_:)) installs the actions on the existing accessible text view.
- [announcementRequested](https://developer.apple.com/documentation/appkit/nsaccessibility-swift.struct/notification/announcementrequested) uses the documented announcement and priority keys. AppKit delivers this notification to an enabled assistive application; ordinary `NotificationCenter` posting is not substituted.
- [accessibilitySelectedText](https://developer.apple.com/documentation/appkit/nsaccessibilityprotocol/accessibilityselectedtext()) and [accessibilitySelectedTextRange](https://developer.apple.com/documentation/appkit/nsaccessibilityprotocol/accessibilityselectedtextrange()) retain the underlying text-view contract.

No separate accessibility role or virtual text buffer is introduced. The
structural node snapshot supplies its type, complete source, and a concise
description such as numerator/denominator or radicand/root index. Automatic
announcements limit the formula detail to 180 whole Swift characters; the
complete source remains available in help and through Copy.

## Selection and available actions

| State | Information and actions |
| --- | --- |
| Caret or ordinary text selection inside a structure | Help describes atomic text editing. “选择所在结构” selects the enclosing node. No whole-structure Copy/Delete action is advertised. |
| Entire fraction, root, matrix or other structure selected | Help names the entire selected structure and gives its complete source. Actions read the selection, copy it, delete it, cancel selection and, when available, select the enclosing structure. |
| Input-method composition | Help retains the original structural target and explains that the commit will replace it. Structural actions are temporarily unavailable; retained action objects also reject execution. |
| Selection changed, source changed or field detached | Actions carrying an obsolete node/source snapshot cannot act on the new target. Detached fields lose the custom help/actions and handler. |

Selection changes post a concise announcement at the documented medium
priority. Explicit read, copy, delete and Escape cancellation provide matching
feedback. Ordinary focus movement and internal repainting do not generate a
second cancellation announcement.

Copy shares the existing `FormulaClipboard` source-writing path. Delete invokes
the existing structural insertion callback, so the owning document or draft
history records the same single edit. Cancel uses the existing Escape command:
it clears structural selection and moves the real atomic caret to the end of
its previous text selection. These accessibility metadata updates do not write
formula source or create undo operations.

## Tests and evidence limits

`Tests/AxiomAppTests/NativeFormulaAccessibilityTests.swift` contains four native
AppKit tests:

1. Fraction and square-root selection exposes the complete scope in help and
   actions while real AX value/selected text/range remain atomic. Ordinary
   selection of the same characters does not advertise structural deletion.
2. Invoking the actual custom Copy/Delete handlers targets the whole fraction,
   commits once, and uses the existing real `UndoManager` for undo/redo.
3. Actual marked-text composition suspends actions, preserves the original
   source until a Chinese commit, and records one replacement/undo operation.
4. Retained actions reject changed selections and detached fields rather than
   applying to a different structure.

The tests query actual `NSTextView` accessibility properties and invoke
`NSAccessibilityCustomAction.handler`; they do not substitute a simulated
accessibility tree. The copy test restores the previous pasteboard items.
Existing native keyboard, structural selection, composition and undo tests
remain required.

This module was authored without starting a parallel Swift build. Coordinated
macOS build/test results must be recorded separately before marking the tests
passed. A successful property/action test does not prove VoiceOver speech,
braille output, pronunciation, rotor discoverability or focus ergonomics.
Physical review must check selecting a fraction/root with VoiceOver, reading
the structural help, using the Actions rotor, canceling back to the atomic
caret, committing Chinese text and undoing a structural deletion. This change
does not claim complete accessibility acceptance for the editor or application.
