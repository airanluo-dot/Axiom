#pragma once
namespace studio {
using Json = nlohmann::json;
using Path = std::filesystem::path;
using Reply = std::shared_ptr<Json const>;
using Callback = std::function<void(Reply)>;

Path executable();
std::wstring environment(wchar_t const* name);
void diagnose(std::string const& message) noexcept;
void newWindow(Path const& path = {});
std::string text(Json const& item, char const* key, std::string fallback = {});
double number(Json const& item, char const* key, double fallback = 0);
bool flag(Json const& item, char const* key, bool fallback = false);
Json const& member(Json const& item, char const* key);

/// A single worker serializes a window's edits. Only the dispatcher touches
/// XAML. The inheritable handles are limited to the three private streams.
class Engine final {
public:
    explicit Engine(winrt::Microsoft::UI::Dispatching::DispatcherQueue const& queue);
    ~Engine();
    Engine(Engine const&) = delete;
    Engine& operator=(Engine const&) = delete;
    void request(Json value, Callback callback);
private:
    struct Request { Json value; Callback callback; };
    winrt::Microsoft::UI::Dispatching::DispatcherQueue dispatcher{nullptr};
    std::mutex gate;
    std::condition_variable ready;
    std::deque<Request> pending;
    winrt::handle writeEnd, readEnd, child, lifetime;
    std::string remainder;
    bool stopping = false;
    std::thread worker;
    void start();
    void loop();
    Json send(Json const&);
};
}
