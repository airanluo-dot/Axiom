#include "pch.h"
namespace studio {
using namespace winrt;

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

Json const& member(Json const& item, char const* key) {
    static Json const empty;
    auto found = item.find(key);
    return found == item.end() ? empty : *found;
}
std::string text(Json const& item, char const* key, std::string fallback) {
    auto const& value = member(item,key);
    return value.is_string() ? value.get<std::string>() : fallback;
}
double number(Json const& item, char const* key, double fallback) {
    auto const& value = member(item,key);
    return value.is_number() ? value.get<double>() : fallback;
}
bool flag(Json const& item, char const* key, bool fallback) {
    auto const& value = member(item,key);
    return value.is_boolean() ? value.get<bool>() : fallback;
}

Engine::Engine(Microsoft::UI::Dispatching::DispatcherQueue const& queue) : dispatcher(queue) {
    start();
    worker = std::thread([this] { loop(); });
}

void Engine::start() {
    SECURITY_ATTRIBUTES security{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
    handle in, out, err;
    check_bool(CreatePipe(in.put(), writeEnd.put(), &security, 0));
    check_bool(CreatePipe(readEnd.put(), out.put(), &security, 0));
    check_bool(SetHandleInformation(writeEnd.get(), HANDLE_FLAG_INHERIT, 0));
    check_bool(SetHandleInformation(readEnd.get(), HANDLE_FLAG_INHERIT, 0));
    auto log = environment(L"AXIOM_DESKTOP_LOG");
    err.attach(CreateFileW(log.empty() ? L"NUL" : (log + L".stderr").c_str(), FILE_APPEND_DATA,
        FILE_SHARE_READ | FILE_SHARE_WRITE, &security, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr));
    if (!err || err.get() == INVALID_HANDLE_VALUE) throw_last_error();
    STARTUPINFOEXW setup{};
    setup.StartupInfo.cb = sizeof(setup);
    setup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    setup.StartupInfo.hStdInput = in.get();
    setup.StartupInfo.hStdOutput = out.get();
    setup.StartupInfo.hStdError = err.get();
    SIZE_T bytes = 0;
    InitializeProcThreadAttributeList(nullptr, 1, 0, &bytes);
    std::vector<unsigned char> attributes(bytes);
    setup.lpAttributeList = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(attributes.data());
    check_bool(InitializeProcThreadAttributeList(setup.lpAttributeList, 1, 0, &bytes));
    struct Cleanup { LPPROC_THREAD_ATTRIBUTE_LIST memory; ~Cleanup(){ DeleteProcThreadAttributeList(memory); } } freeList{setup.lpAttributeList};
    HANDLE handles[] = {in.get(),out.get(),err.get()};
    check_bool(UpdateProcThreadAttribute(setup.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
        handles, sizeof(handles), nullptr, nullptr));
    lifetime.attach(CreateJobObjectW(nullptr,nullptr));
    check_bool(static_cast<bool>(lifetime));
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
    limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    check_bool(SetInformationJobObject(lifetime.get(), JobObjectExtendedLimitInformation, &limits, sizeof(limits)));
    auto exe = executable().parent_path()/L"bin"/L"axiom.exe";
    std::wstring command = L"\"" + exe.wstring() + L"\" studio";
    PROCESS_INFORMATION process{};
    check_bool(CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, TRUE,
        CREATE_NO_WINDOW | EXTENDED_STARTUPINFO_PRESENT | CREATE_SUSPENDED, nullptr, exe.parent_path().c_str(),
        &setup.StartupInfo, &process));
    child.attach(process.hProcess);
    handle mainThread{process.hThread};
    if (!AssignProcessToJobObject(lifetime.get(), child.get()) || ResumeThread(mainThread.get()) == DWORD(-1)) {
        DWORD code = GetLastError();
        TerminateProcess(child.get(), code);
        throw_hresult(HRESULT_FROM_WIN32(code));
    }
    diagnose("Started studio process " + std::to_string(process.dwProcessId));
}

Engine::~Engine() {
    {
        std::scoped_lock lock(gate);
        stopping = true;
        pending.clear();
    }
    ready.notify_one();
    // Closing the private job also releases the reader after unexpected exits.
    lifetime.close();
    if (worker.joinable()) worker.join();
}

void Engine::request(Json value, Callback callback) {
    {
        std::scoped_lock lock(gate);
        if (stopping) return;
        pending.push_back({std::move(value), std::move(callback)});
    }
    ready.notify_one();
}

Json Engine::send(Json const& value) {
    std::string line = value.dump() + '\n';
    size_t offset = 0;
    while (offset < line.size()) {
        DWORD n = 0;
        check_bool(WriteFile(writeEnd.get(), line.data() + offset, static_cast<DWORD>(std::min<size_t>(65536, line.size()-offset)), &n, nullptr));
        if (!n) throw hresult_error(E_FAIL, L"计算进程写入失败");
        offset += n;
    }
    std::array<char, 65536> block;
    size_t begin = 0;
    for (;;) {
        auto end = remainder.find('\n',begin);
        if (end != std::string::npos) {
            auto result = Json::parse(remainder.begin(), remainder.begin() + end);
            remainder.erase(0,end+1);
            return result;
        }
        begin = remainder.size();
        DWORD n = 0;
        if (!ReadFile(readEnd.get(),block.data(),static_cast<DWORD>(block.size()),&n,nullptr) || !n) {
            DWORD code = 0;
            GetExitCodeProcess(child.get(),&code);
            diagnose("Studio stream closed: "+std::to_string(code));
            throw hresult_error(E_FAIL,L"计算进程已关闭，请在新窗口中重新打开文档。");
        }
        remainder.append(block.data(),n);
    }
}

void Engine::loop() {
    init_apartment(apartment_type::multi_threaded);
    for (;;) {
        Request request;
        {
            std::unique_lock lock(gate);
            ready.wait(lock, [this]{ return stopping || !pending.empty(); });
            if (stopping) break;
            request = std::move(pending.front());
            pending.pop_front();
        }
        Json response;
        auto failure = [&](std::string message) {
            diagnose("Engine error " + message);
            response = {{"ok",false},{"error",{{"message",message}}}};
        };
        try {
            auto then = GetTickCount64();
            response = send(request.value);
            diagnose(text(request.value,"op") + (flag(response,"ok") ? " OK " : " error ") +
                std::to_string(GetTickCount64()-then)+" ms");
        } catch (hresult_error const& e) { failure(to_string(e.message())); }
          catch (std::exception const& e) { failure(e.what()); }
        try {
            auto data = std::make_shared<Json const>(std::move(response));
            if (!dispatcher.TryEnqueue([callback=std::move(request.callback), data] { callback(data); })) break;
        } catch (...) { break; }
    }
    uninit_apartment();
}
}
