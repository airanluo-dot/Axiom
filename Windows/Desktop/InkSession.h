#pragma once
#include <cstdint>
#include <string>
#include <utility>

namespace studio {

// Recognition receipts belong to the document and the request that produced
// them. Editing the canvas does not rewrite a receipt's immutable original.
struct InkTicket {
    std::uint64_t document = 0, request = 0, revision = 0;
    std::string image;
};
struct InkPictureTicket {
    std::uint64_t document = 0, request = 0;
    std::string image;
};

template<class Drawing, class Image>
struct InkReviewSnapshot {
    InkTicket ticket;
    Drawing drawing;
    Image original;
};

enum class InkSourceKind { none, strokes, image };
struct InkSource {
    InkSourceKind kind = InkSourceKind::none;
    std::string image;
};

inline InkSource recognitionSource(bool formula, std::string const& selectedImage,
                                   std::string const& displayedImage, bool hasStrokes) {
    // The text command names the selected image, even after Clear has removed
    // its preview. Never reinterpret that command as stroke recognition.
    if (!formula) return selectedImage.empty() ? InkSource{} : InkSource{InkSourceKind::image, selectedImage};
    if (!displayedImage.empty()) {
        if (displayedImage != selectedImage) return {};
        return {InkSourceKind::image, displayedImage};
    }
    return hasStrokes ? InkSource{InkSourceKind::strokes, {}} : InkSource{};
}

class InkSession {
public:
    InkTicket recognize(std::string image = {}) {
        return {document, ++request, revision, std::move(image)};
    }
    InkPictureTicket picture(std::string image) {
        return {document, ++pictureRequest, std::move(image)};
    }
    bool current(InkTicket const& ticket) const noexcept {
        return ticket.document == document && ticket.request == request;
    }
    bool current(InkPictureTicket const& ticket) const noexcept {
        return ticket.document == document && ticket.request == pictureRequest;
    }
    bool unchanged(InkTicket const& ticket) const noexcept {
        return current(ticket) && ticket.revision == revision;
    }
    void edited() noexcept { ++revision; }
    void cancelRequests() noexcept { ++request; ++pictureRequest; }
    void cleared() noexcept { edited(); cancelRequests(); }
    void documentChanged() noexcept { ++document; cleared(); }
    std::uint64_t requestGeneration() const noexcept { return request; }
    std::uint64_t documentGeneration() const noexcept { return document; }
    std::uint64_t revisionGeneration() const noexcept { return revision; }

private:
    std::uint64_t document = 1, request = 0, pictureRequest = 0, revision = 0;
};

}
