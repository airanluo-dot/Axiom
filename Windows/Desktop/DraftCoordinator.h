#pragma once
#include <cstdint>
#include <functional>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace studio {
struct DraftSnapshot {
    std::uint64_t document = 0, editor = 0;
    std::string id, kind, source;
    bool sameEditor(DraftSnapshot const& other) const noexcept {
        return document == other.document && editor == other.editor;
    }
    bool sameInput(DraftSnapshot const& other) const noexcept {
        return kind == other.kind && source == other.source;
    }
};

// A submission is a receipt for one editor snapshot, never a lock on typing.
// Follow-up intentions (Save, a table tool, etc.) wait for the newest explicitly
// requested draft. A repeated Enter on an in-flight snapshot adds no mutation.
class DraftCoordinator {
public:
    using Action = std::function<void(std::string const&)>;
    struct Submission { std::uint64_t token; DraftSnapshot draft; };
    struct Completion {
        bool accepted = false, submitLatest = false, next = false;
        std::vector<Action> actions;
        void performActions(std::string confirmedID) {
            for(auto& action:actions) action(confirmedID);
        }
    };
    bool pending() const noexcept { return flight.has_value(); }
    std::optional<Submission> submit(DraftSnapshot draft, bool next = false, Action after = {}) {
        if (flight && !flight->draft.sameEditor(draft)) cancel();
        wantsNext = wantsNext || next;
        if (after) actions.push_back(std::move(after));
        if (flight) {
            wantsLatest = wantsLatest || !flight->draft.sameInput(draft);
            return std::nullopt;
        }
        flight = Submission{++sequence, std::move(draft)};
        return flight;
    }
    Completion complete(std::uint64_t token, DraftSnapshot const& current) {
        if (!flight || flight->token != token) return {};
        if (!flight->draft.sameEditor(current)) { cancel(); return {}; }
        const bool changed = !flight->draft.sameInput(current);
        flight.reset();
        const bool submitLatest = changed && (wantsLatest || !actions.empty());
        wantsLatest = false;
        if (submitLatest) return {true, true, false, {}};
        Completion result{true, false, !changed && wantsNext, std::move(actions)};
        actions.clear(); wantsNext = false;
        return result;
    }
    void fail(std::uint64_t token) noexcept {
        if (flight && flight->token == token) cancel();
    }
    void cancel() noexcept { flight.reset(); actions.clear(); wantsNext = wantsLatest = false; }
private:
    std::uint64_t sequence = 0;
    std::optional<Submission> flight;
    std::vector<Action> actions;
    bool wantsNext = false, wantsLatest = false;
};
}
