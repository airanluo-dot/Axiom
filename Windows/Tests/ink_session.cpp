// The same lifecycle/source-selection code used by the WinUI ink pane. These
// are deterministic operation-order tests; native image rendering is exercised
// separately by InkReliability.ps1 through Windows UI Automation.
#include "../Desktop/InkSession.h"
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
int checks = 0;
void check(bool value, char const* description) {
    ++checks;
    if (!value) throw std::runtime_error(description);
    std::cout << "PASS " << description << '\n';
}
using Drawing = std::vector<std::vector<double>>;
using Image = std::shared_ptr<std::string const>;
using Snapshot = studio::InkReviewSnapshot<Drawing, Image>;
}

int main() {
    try {
        studio::InkSession session;
        Drawing drawing{{110,43,112,38,116,36}, {98,80,148,80}, {108,96,114,94,121,95}};
        auto originalDrawing = drawing;
        Image activeCanvas = std::make_shared<std::string const>("original fraction pixels");
        auto originalPreview = activeCanvas;
        session.edited();
        Snapshot first{session.recognize(), drawing, activeCanvas};

        // Dispatch recognition, switch to a graph (which replaces CanvasImage's
        // Source), then receive the result. The review retains the old source.
        activeCanvas = std::make_shared<std::string const>("2D axes and curve pixels");
        check(session.current(first.ticket), "view switch keeps the pending recognition in its document");
        check(first.original == originalPreview && first.original != activeCanvas,
              "late recognition review owns the dispatch-time image");
        check(first.drawing == originalDrawing, "late recognition review owns the dispatch-time points");

        // Continuing to write while the result is pending preserves the receipt,
        // but accepting it must not clear the later unsaved draft.
        drawing.push_back({15,16,17,18});
        session.edited();
        check(session.current(first.ticket) && !session.unchanged(first.ticket),
              "adopting an older snapshot cannot mark newer strokes saved");
        check(first.drawing == originalDrawing && first.drawing != drawing,
              "later pen samples never mutate the original captured for recognition");

        auto second = session.recognize();
        check(!session.current(first.ticket) && session.current(second),
              "a later request rejects the earlier reply even with identical source points");
        check(session.unchanged(second), "unchanged captured strokes may be marked saved after adoption");
        check(session.requestGeneration() != first.ticket.request,
              "a late earlier completion cannot clear the current request busy state");

        auto picture = session.picture("image-A");
        session.cleared();
        check(!session.current(second) && !session.current(picture),
              "Clear rejects both an old recognition reply and a pending image decode");
        auto text = studio::recognitionSource(false, "image-B", "", false);
        check(text.kind == studio::InkSourceKind::image && text.image == "image-B",
              "text recognition after Clear explicitly reloads the selected image");
        text = studio::recognitionSource(false, "image-B", "image-A", true);
        check(text.kind == studio::InkSourceKind::image && text.image == "image-B",
              "text recognition cannot use the prior image or retained pen strokes");
        check(studio::recognitionSource(false, "", "image-A", true).kind == studio::InkSourceKind::none,
              "text recognition without a selected image never falls back to strokes");
        check(studio::recognitionSource(true, "image-B", "image-A", true).kind == studio::InkSourceKind::none,
              "a mismatched image preview cannot silently become a formula input");
        check(studio::recognitionSource(true, "image-B", "", true).kind == studio::InkSourceKind::strokes,
              "the handwriting formula action still uses its visible pen draft");

        auto replacedPicture = session.picture("image-B");
        auto newestPicture = session.picture("image-C");
        check(!session.current(replacedPicture) && session.current(newestPicture),
              "out-of-order image decode cannot replace the newer preview");

        auto beforeOpen = session.recognize("image-C");
        auto document = session.documentGeneration();
        session.cancelRequests(); // The user approved Open; the open may fail.
        check(!session.current(beforeOpen) && !session.current(newestPicture),
              "starting a document switch rejects old replies before Open completes");
        check(document == session.documentGeneration(),
              "canceling requests does not claim that a failed Open replaced the document");
        auto afterFailedOpen = session.recognize();
        check(session.current(afterFailedOpen), "the retained draft can be recognized after a failed Open");

        auto oldDocumentPicture = session.picture("shared-image-ID");
        session.documentChanged(); // Only a successful Open/New calls this.
        auto newDocumentPicture = session.picture("shared-image-ID");
        check(!session.current(afterFailedOpen) && !session.current(oldDocumentPicture),
              "new document rejects a stale review and image even when IDs are reused");
        check(session.current(newDocumentPicture) && session.documentGeneration() != document,
              "the new document has an independent picture and recognition lifetime");
        auto newDocument = session.recognize();
        check(session.current(newDocument) && !session.current(first.ticket),
              "an old dialog confirmation cannot adopt evidence into the new document");

        std::cout << checks << " operation-order checks passed\n";
        return 0;
    } catch (std::exception const& error) {
        std::cerr << "FAIL " << error.what() << '\n';
        return 1;
    }
}
