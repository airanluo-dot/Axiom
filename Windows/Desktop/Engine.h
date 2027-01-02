#pragma once
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <deque>
#include <filesystem>
#include <functional>
#include <memory>
#include <mutex>
#include <thread>
#include <json.hpp>
#include "WinHandle.h"
#include "Presentation.h"
namespace studio {
using Reply = std::shared_ptr<Json const>;
using Callback = std::function<void(Reply)>;

Path executable();
std::wstring environment(wchar_t const* name);
void diagnose(std::string const& message) noexcept;
void newWindow(Path const& path = {});

/// A single worker serializes a window's edits. Only the dispatcher touches
/// XAML. The inheritable handles are limited to the three private streams.
class Engine final {
public:
    using Duration = std::chrono::milliseconds;
    using Dispatch = std::function<bool(std::function<void()>)>;
    struct Options {
        Duration requestTimeout{30000};
        Duration recognitionTimeout{120000};
        size_t maximumReplyBytes = 512u * 1024u * 1024u;
    };
#if !defined(AXIOM_ENGINE_HEADLESS)
    explicit Engine(winrt::Microsoft::UI::Dispatching::DispatcherQueue const& queue);
#endif
    // Also used by the native transport tests: the worker/queue/process code is
    // unchanged, while delivery can be exercised without loading a XAML app.
    Engine(Dispatch dispatch, Path program, std::wstring arguments, Options options);
    ~Engine();
    Engine(Engine const&) = delete;
    Engine& operator=(Engine const&) = delete;
    void request(Json value, Callback callback, Duration budget = Duration::zero());
    void cancel() noexcept;
    bool available() const noexcept;
    uint64_t generation() const noexcept;
private:
    struct Request { Json value; Callback callback; Duration budget; uint64_t generation; };
    struct Lifetime {
        std::atomic<uint64_t> generation;
        std::atomic<bool> available{true};
        explicit Lifetime(uint64_t id) : generation(id) {}
    };
    Dispatch dispatcher;
    Path program;
    std::wstring arguments;
    Options options;
    std::shared_ptr<Lifetime> epoch;
    std::mutex gate;
    std::condition_variable ready;
    std::deque<Request> pending;
    native::Handle writeEnd, readEnd, child, lifetime, cancelled;
    bool stopping = false;
    std::thread worker;
    void start();
    void loop();
    void deliver(Request item, Json response);
    void invalidate() noexcept;
    static Json failure(std::string kind, std::string message, uint64_t generation,
        bool outcomeUnknown, uint32_t code = 0);
};
}
