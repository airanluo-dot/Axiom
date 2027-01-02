#if defined(AXIOM_ENGINE_HEADLESS)
#include <windows.h>
#include <winrt/base.h>
#include <algorithm>
#include <fstream>
#include <string>
#include <vector>
#include "Engine.h"
#else
#include "pch.h"
#endif
#include "PipeTransport.h"
namespace studio {
using namespace winrt;
namespace {
std::atomic<uint64_t> nextGeneration{0};
}

Path executable() {
    std::wstring path(32768, L'\0');
    auto size = GetModuleFileNameW(nullptr, path.data(), static_cast<DWORD>(path.size()));
    if (!size || size >= path.size()) throw_last_error();
    path.resize(size);
    return path;
}

std::wstring environment(wchar_t const* name) {
    auto count = GetEnvironmentVariableW(name, nullptr, 0);
    if (!count) return {};
    std::wstring value(count, L'\0');
    auto n = GetEnvironmentVariableW(name, value.data(), count);
    if (!n || n >= count) return {};
    value.resize(n);
    return value;
}

void diagnose(std::string const& message) noexcept {
    try {
        auto file = environment(L"AXIOM_DESKTOP_LOG");
        if (file.empty()) return;
        static std::mutex mutex;
        std::scoped_lock lock(mutex);
        std::ofstream(Path(file), std::ios::app) << GetTickCount64() << " " << GetCurrentProcessId()
            << " " << message << '\n';
    } catch (...) {}
}

void newWindow(Path const& path) {
    auto exe = executable();
    std::wstring line = L"\"" + exe.wstring() + L"\" ";
    line += path.empty() ? L"--new" : L"\"" + path.wstring() + L"\"";
    STARTUPINFOW startup{sizeof(STARTUPINFOW)};
    PROCESS_INFORMATION process{};
    check_bool(CreateProcessW(exe.c_str(), line.data(), nullptr, nullptr, FALSE, 0, nullptr,
        exe.parent_path().c_str(), &startup, &process));
    CloseHandle(process.hThread);
    CloseHandle(process.hProcess);
}

#if !defined(AXIOM_ENGINE_HEADLESS)
Engine::Engine(Microsoft::UI::Dispatching::DispatcherQueue const& queue)
    : Engine([queue](std::function<void()> callback) { return queue.TryEnqueue(std::move(callback)); },
        executable().parent_path()/L"bin"/L"axiom.exe", L"studio", Options{}) {}
#endif

Engine::Engine(Dispatch dispatch, Path executable, std::wstring commandArguments, Options timeouts)
    : dispatcher(std::move(dispatch)), program(std::move(executable)), arguments(std::move(commandArguments)),
      options(timeouts), epoch(std::make_shared<Lifetime>(++nextGeneration)),
      cancelled(CreateEventW(nullptr, TRUE, FALSE, nullptr)) {
    native::check(static_cast<bool>(cancelled), "Create studio cancellation event");
    if (options.requestTimeout <= Duration::zero() || options.recognitionTimeout <= Duration::zero())
        throw std::invalid_argument("Engine request deadlines must be positive");
    if (!options.maximumReplyBytes) throw std::invalid_argument("Engine reply limit must be positive");
    start();
    worker = std::thread([this] { loop(); });
}

void Engine::start() {
    SECURITY_ATTRIBUTES security{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
    auto input = native::privatePipe(true);
    auto output = native::privatePipe(false);
    writeEnd = std::move(input.parent);
    readEnd = std::move(output.parent);
    native::Handle err;
    auto log = environment(L"AXIOM_DESKTOP_LOG");
    err.reset(CreateFileW(log.empty() ? L"NUL" : (log + L".stderr").c_str(), FILE_APPEND_DATA,
        FILE_SHARE_READ | FILE_SHARE_WRITE, &security, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr));
    if (!err || err.get() == INVALID_HANDLE_VALUE) throw_last_error();
    STARTUPINFOEXW setup{};
    setup.StartupInfo.cb = sizeof(setup);
    setup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    setup.StartupInfo.hStdInput = input.child.get();
    setup.StartupInfo.hStdOutput = output.child.get();
    setup.StartupInfo.hStdError = err.get();
    SIZE_T bytes = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &bytes);
    std::vector<unsigned char> attributes(bytes);
    setup.lpAttributeList = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(attributes.data());
    check_bool(InitializeProcThreadAttributeList(setup.lpAttributeList, 1, 0, &bytes));
    struct Cleanup { LPPROC_THREAD_ATTRIBUTE_LIST memory; ~Cleanup(){ DeleteProcThreadAttributeList(memory); } } freeList{setup.lpAttributeList};
    HANDLE handles[] = {input.child.get(),output.child.get(),err.get()};
    check_bool(UpdateProcThreadAttribute(setup.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
        handles, sizeof(handles), nullptr, nullptr));
    lifetime.reset(CreateJobObjectW(nullptr,nullptr));
    check_bool(static_cast<bool>(lifetime));
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    check_bool(SetInformationJobObject(lifetime.get(), JobObjectExtendedLimitInformation, &limits, sizeof(limits)));
    std::wstring command = L"\"" + program.wstring() + L"\" " + arguments;
    PROCESS_INFORMATION process{};
    check_bool(CreateProcessW(program.c_str(), command.data(), nullptr, nullptr, TRUE,
        CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED, nullptr, program.parent_path().c_str(),
        &setup.StartupInfo, &process));
    child.reset(process.hProcess);
    handle mainThread{process.hThread};
    if (!AssignProcessToJobObject(lifetime.get(), child.get()) || ResumeThread(mainThread.get()) == DWORD(-1)) {
        DWORD code = GetLastError();
        TerminateProcess(child.get(), code);
        throw_hresult(HRESULT_FROM_WIN32(code));
    }
    diagnose("Started studio process " + std::to_string(process.dwProcessId));
}

Engine::~Engine() {
    cancel();
    {
        std::scoped_lock lock(gate);
        stopping = true;
    }
    ready.notify_one();
    if (worker.joinable()) worker.join();
    lifetime.reset();
}

bool Engine::available() const noexcept { return epoch->available.load(); }
uint64_t Engine::generation() const noexcept { return epoch->generation.load(); }
void Engine::invalidate() noexcept {
    if (epoch->available.exchange(false)) epoch->generation.store(++nextGeneration);
}
void Engine::cancel() noexcept {
    invalidate();
    SetEvent(cancelled.get());
    ready.notify_one();
}

Json Engine::failure(std::string kind, std::string message, uint64_t generation, bool unknown, uint32_t code) {
    return {{"ok", false}, {"transportFailure", true}, {"error", {{"kind", std::move(kind)},
        {"message", std::move(message)}, {"generation", generation}, {"outcomeUnknown", unknown}, {"code", code}}}};
}

void Engine::deliver(Request item, Json response) {
    try {
        auto data = std::make_shared<Json const>(std::move(response));
        auto context = epoch;
        bool accepted = dispatcher([item=std::move(item), data=std::move(data), context=std::move(context)] {
            if (!item.callback) return;
            if ((!context->available.load() || context->generation.load() != item.generation) && !flag(*data, "transportFailure")) {
                auto stale = std::make_shared<Json const>(failure("cancelled", "旧计算会话的回复已丢弃，草稿未被覆盖。",
                    item.generation, true, ERROR_CANCELLED));
                item.callback(std::move(stale));
            } else item.callback(data);
        });
        if (!accepted) diagnose("Studio dispatcher is no longer available");
    } catch (...) { diagnose("Studio callback could not be dispatched"); }
}

void Engine::request(Json value, Callback callback, Duration budget) {
    if (budget == Duration::zero())
        budget = text(value, "op") == "recognize" ? options.recognitionTimeout : options.requestTimeout;
    Request item{std::move(value), std::move(callback), budget, generation()};
    {
        std::scoped_lock lock(gate);
        if (!stopping && available()) {
            pending.push_back(std::move(item));
            ready.notify_one();
            return;
        }
    }
    auto id = item.generation;
    deliver(std::move(item), failure("unavailable", "计算进程需要恢复；此请求尚未发送。", id, false));
}

void Engine::loop() {
    init_apartment(apartment_type::multi_threaded);
    native::PipeTransport channel(writeEnd.get(), readEnd.get(), child.get(), cancelled.get(), options.maximumReplyBytes);
    for (;;) {
        Request request;
        std::deque<Request> abandoned;
        bool halt = false;
        {
            std::unique_lock lock(gate);
            ready.wait(lock, [this]{ return stopping || !available() || !pending.empty(); });
            halt = stopping || !available();
            if (halt) abandoned.swap(pending);
            else {
                request = std::move(pending.front());
                pending.pop_front();
            }
        }
        if (halt) {
            for (auto& item : abandoned) {
                auto id = item.generation;
                deliver(std::move(item), failure("cancelled", "排队操作已取消，尚未发送到计算进程。", id, false, ERROR_CANCELLED));
            }
            break;
        }
        Json response;
        bool transportFailed = false;
        auto fail = [&](std::string kind, std::string message, uint32_t code = 0) {
            transportFailed = true;
            invalidate();
            SetEvent(cancelled.get());
            response = failure(std::move(kind), std::move(message), request.generation, channel.attempted(), code);
        };
        auto then = GetTickCount64();
        try {
            auto raw = channel.exchange(request.value.dump() + '\n', native::PipeTransport::Clock::now() + request.budget);
            response = Json::parse(raw);
            if (!response.is_object() || !member(response, "ok").is_boolean())
                throw native::TransportFailure("protocol", "计算进程返回了无效协议回复，未应用此回复。");
        } catch (native::TransportFailure const& e) { fail(e.kind, e.what(), e.code); }
          catch (Json::parse_error const& e) { fail("protocol", std::string("计算进程返回了无效 JSON：") + e.what()); }
          catch (hresult_error const& e) { fail("io", to_string(e.message()), static_cast<uint32_t>(e.code().value)); }
          catch (std::exception const& e) { fail("io", e.what()); }
        diagnose(text(request.value,"op") + (flag(response,"ok") ? " OK " : " error ") +
            std::to_string(GetTickCount64()-then) + " ms, written=" + std::to_string(channel.written()) +
            ", received=" + std::to_string(channel.received()) +
            (transportFailed ? ", " + member(response,"error").dump() : ""));
        deliver(std::move(request), std::move(response));
        if (transportFailed) {
            std::scoped_lock lock(gate);
            abandoned.swap(pending);
        }
        for (auto& item : abandoned) {
            auto id = item.generation;
            deliver(std::move(item), failure("not_sent", "计算会话已停止；此排队操作尚未发送，不会自动重试。", id, false));
        }
    }
    // Termination is explicit after cancellation/fault. No edit is replayed into
    // a replacement process; a caller must choose how to restore its document.
    if (lifetime) {
        TerminateJobObject(lifetime.get(), ERROR_CANCELLED);
        WaitForSingleObject(child.get(), 1000);
    }
    uninit_apartment();
}
}
