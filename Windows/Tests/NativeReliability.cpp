// Native failure-path tests. Engine.cpp is the shipping implementation; only
// its WinUI dispatcher constructor is excluded in this console test executable.
#include <windows.h>
#include <winrt/base.h>
#include <array>
#include <chrono>
#include <condition_variable>
#include <deque>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
#include "../Desktop/Engine.h"
#include "../Desktop/AtomicFile.h"

using studio::Json;
using studio::Path;
using studio::native::Handle;
using namespace std::chrono_literals;
namespace {
void require(bool condition, char const* message) { if (!condition) throw std::runtime_error(message); }
std::string bytes(Path const& path) {
    std::ifstream input(path, std::ios::binary);
    return {std::istreambuf_iterator<char>(input), std::istreambuf_iterator<char>()};
}
void rawWrite(Path const& path, std::string const& data) {
    std::ofstream output(path, std::ios::binary | std::ios::trunc);
    output.write(data.data(), static_cast<std::streamsize>(data.size()));
    output.close();
    require(bool(output), "Test fixture write failed");
}
void awaitFile(Path const& path) {
    auto stop = std::chrono::steady_clock::now() + 5s;
    while (!std::filesystem::exists(path)) {
        require(std::chrono::steady_clock::now() < stop, "Fixture did not receive the active command");
        std::this_thread::sleep_for(5ms);
    }
}
unsigned injectedWriteCalls = 0;
BOOL WINAPI diskFullAfterPartial(HANDLE file, LPCVOID data, DWORD requested, LPDWORD written, LPOVERLAPPED overlapped) {
    if (++injectedWriteCalls == 1) return WriteFile(file, data, std::min<DWORD>(requested, 32768), written, overlapped);
    *written = 0;
    SetLastError(ERROR_DISK_FULL);
    return FALSE;
}
BOOL WINAPI failedFlush(HANDLE) { SetLastError(ERROR_WRITE_FAULT); return FALSE; }
BOOL WINAPI failedClose(HANDLE file) {
    require(CloseHandle(file) != FALSE, "Could not close injected-failure fixture");
    SetLastError(ERROR_WRITE_FAULT);
    return FALSE;
}
void symbolicLink(Path const& link, Path const& target) {
    std::filesystem::remove(link);
    if (CreateSymbolicLinkW(link.c_str(), target.c_str(), SYMBOLIC_LINK_FLAG_ALLOW_UNPRIVILEGED_CREATE)) return;
    // Hosted runners may grant the privilege without enabling it in the token.
    Handle token;
    HANDLE raw = nullptr;
    if (OpenProcessToken(GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, &raw)) {
        token.reset(raw);
        TOKEN_PRIVILEGES privileges{};
        privileges.PrivilegeCount = 1;
        if (LookupPrivilegeValueW(nullptr, SE_CREATE_SYMBOLIC_LINK_NAME, &privileges.Privileges[0].Luid)) {
            privileges.Privileges[0].Attributes = SE_PRIVILEGE_ENABLED;
            AdjustTokenPrivileges(token.get(), FALSE, &privileges, 0, nullptr, nullptr);
        }
    }
    studio::native::check(CreateSymbolicLinkW(link.c_str(), target.c_str(), 0) != FALSE, "Create real symbolic-link fixture");
}
struct Dispatch {
    std::mutex mutex;
    std::condition_variable ready;
    std::deque<std::function<void()>> pending;
    bool enqueue(std::function<void()> callback) {
        { std::scoped_lock lock(mutex); pending.push_back(std::move(callback)); }
        ready.notify_one();
        return true;
    }
    bool wait(std::chrono::milliseconds budget) {
        std::unique_lock lock(mutex);
        return ready.wait_for(lock, budget, [this] { return !pending.empty(); });
    }
    void pump() {
        std::function<void()> callback;
        {
            std::unique_lock lock(mutex);
            require(ready.wait_for(lock, 5s, [this] { return !pending.empty(); }), "An accepted request lost its callback");
            callback = std::move(pending.front());
            pending.pop_front();
        }
        callback();
    }
    studio::Engine::Dispatch callable() { return [this](auto callback) { return enqueue(std::move(callback)); }; }
};

// The original method is preserved verbatim, then executed in an isolated
// subprocess with a watchdog. This records the red result without hanging CI.
namespace baseline {
using namespace winrt;
using studio::diagnose;
struct Engine {
    handle writeEnd, readEnd, child;
    std::string remainder;
    Json send(Json const& value);
};
#include "Fixtures/EngineSend-68392fb.inc"
int blocked(bool writing, Path const& marker) {
    Engine engine;
    handle receiver, sender;
    check_bool(CreatePipe(receiver.put(), engine.writeEnd.put(), nullptr, 0));
    check_bool(CreatePipe(engine.readEnd.put(), sender.put(), nullptr, 0));
    engine.child.attach(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, GetCurrentProcessId()));
    Json request{{"op", "probe"}};
    if (writing) request["payload"] = std::string(2 * 1024 * 1024, 'x');
    rawWrite(marker, "Entering original Engine::send");
    engine.send(request);
    return 0;
}
}

int child(std::wstring const& mode) {
    if (mode == L"stall-read") { Sleep(10000); return 0; }
    std::string raw;
    while (std::getline(std::cin, raw)) {
        auto input = Json::parse(raw);
        if (input.contains("marker")) rawWrite(Path(winrt::to_hstring(input.at("marker").get<std::string>()).c_str()), "received");
        if (mode == L"exit") return 42;
        if (mode == L"close-stream") { CloseHandle(GetStdHandle(STD_OUTPUT_HANDLE)); Sleep(10000); return 0; }
        if (mode == L"stall-reply") { std::cout << "{\"ok\":" << std::flush; Sleep(10000); return 0; }
        if (mode == L"invalid") { std::cout << "not JSON\n" << std::flush; continue; }
        if (mode == L"stderr") {
            std::string block(65536, 'E');
            for (int i = 0; i < 32; ++i) {
                DWORD written = 0;
                studio::native::check(WriteFile(GetStdHandle(STD_ERROR_HANDLE), block.data(), static_cast<DWORD>(block.size()),
                    &written, nullptr) != FALSE && written == block.size(), "Write fixture stderr");
            }
        }
        std::cout << Json{{"ok", true}, {"echo", std::move(input)}}.dump() << '\n' << std::flush;
    }
    return 0;
}

Json legacyDeadline(Path const& executable, Path const& directory, bool writing) {
    auto marker = directory / (writing ? L"baseline-write-started.txt" : L"baseline-read-started.txt");
    std::filesystem::remove(marker);
    std::wstring command = L"\"" + executable.wstring() + (writing ? L"\" --baseline-write \"" : L"\" --baseline-read \"") + marker.wstring() + L"\"";
    STARTUPINFOW startup{sizeof(STARTUPINFOW)};
    PROCESS_INFORMATION process{};
    auto then = GetTickCount64();
    studio::native::check(CreateProcessW(executable.c_str(), command.data(), nullptr, nullptr, FALSE,
        CREATE_NO_WINDOW, nullptr, executable.parent_path().c_str(), &startup, &process) != FALSE, "Start baseline subprocess");
    Handle running(process.hProcess), mainThread(process.hThread);
    try { awaitFile(marker); }
    catch (...) { TerminateProcess(running.get(), ERROR_TIMEOUT); throw; }
    auto result = WaitForSingleObject(running.get(), 350);
    TerminateProcess(running.get(), ERROR_TIMEOUT);
    require(WaitForSingleObject(running.get(), 1500) == WAIT_OBJECT_0, "Could not stop isolated baseline subprocess");
    require(result == WAIT_TIMEOUT, "The baseline no longer reproduces the blocked pipe");
    return {{"source", "68392fb9e619c49550d0fcc84bab7cf10560dfd7"}, {"bounded", false},
        {"watchdogMs", GetTickCount64() - then}, {"blockedCall", writing ? "WriteFile" : "ReadFile"}};
}

Json failedSession(Path const& executable, Path const& directory, std::wstring mode, std::string expected) {
    Dispatch dispatcher;
    studio::Engine engine(dispatcher.callable(), executable, L"--child " + mode, {300ms, 500ms});
    std::vector<Json> replies;
    Path marker = directory / L"queued-must-not-run.txt";
    std::filesystem::remove(marker);
    Json first{{"op", "add"}};
    if (mode == L"stall-read") first["payload"] = std::string(2 * 1024 * 1024, 'x');
    auto callback = [&](studio::Reply reply) { replies.push_back(*reply); };
    auto then = GetTickCount64();
    engine.request(std::move(first), callback);
    engine.request({{"op", "save"}, {"marker", winrt::to_string(marker.wstring())}}, callback);
    engine.request({{"op", "add"}, {"marker", winrt::to_string(marker.wstring())}}, callback);
    for (int i = 0; i < 3; ++i) dispatcher.pump();
    auto elapsed = GetTickCount64() - then;
    require(elapsed < 3000, "Pipe failure did not respect its deadline");
    require(replies.size() == 3, "A queued request was lost or repeated");
    require(!engine.available(), "A broken session accepted further edits");
    require(replies[0].at("error").at("kind") == expected, "Transport failure was misclassified");
    require(replies[1].at("error").at("kind") == "not_sent" && replies[2].at("error").at("kind") == "not_sent",
        "Queued writes were not rejected without sending");
    require(!replies[1].at("error").at("outcomeUnknown").get<bool>(), "An unsent write was described as executed");
    require(!std::filesystem::exists(marker), "A failed session replayed a queued write");
    if (mode == L"exit") require(replies[0].at("error").at("code") == 42, "The real child exit code was lost");
    engine.request({{"op", "add"}}, callback);
    dispatcher.pump();
    require(replies.back().at("error").at("kind") == "unavailable", "A faulted session sent another request");
    require(!dispatcher.wait(30ms), "A request completed more than once");
    return {{"elapsedMs", elapsed}, {"responses", replies}};
}
}

int wmain(int argc, wchar_t** argv) {
    try {
        if (argc > 1 && std::wstring(argv[1]) == L"--child") return child(argv[2]);
        if (argc > 2 && std::wstring(argv[1]) == L"--baseline-read") return baseline::blocked(false, Path(argv[2]));
        if (argc > 2 && std::wstring(argv[1]) == L"--baseline-write") return baseline::blocked(true, Path(argv[2]));
        require(argc == 2, "Pass a disposable output directory");
        auto output = std::filesystem::absolute(Path(argv[1]));
        std::filesystem::create_directories(output);
        auto executable = studio::executable();
        auto log = (output / L"native-engine.log").wstring();
        SetEnvironmentVariableW(L"AXIOM_DESKTOP_LOG", log.c_str());
        Json report{{"platform", "Win32 x64"}, {"baselineCommit", "68392fb9e619c49550d0fcc84bab7cf10560dfd7"}, {"cases", Json::array()}};
        int failures = 0;
        auto run = [&](char const* name, auto check) {
            auto then = GetTickCount64();
            Json result{{"name", name}};
            try { result["details"] = check(); result["passed"] = true; }
            catch (winrt::hresult_error const& error) { result["error"] = winrt::to_string(error.message()); result["passed"] = false; ++failures; }
            catch (std::exception const& error) { result["error"] = error.what(); result["passed"] = false; ++failures; }
            result["elapsedMs"] = GetTickCount64() - then;
            std::cout << result.dump() << '\n' << std::flush;
            report["cases"].push_back(std::move(result));
            rawWrite(output / L"NativeReliability.json", report.dump(2) + '\n');
        };
        run("before: original ReadFile has no deadline", [&] { return legacyDeadline(executable, output, false); });
        run("before: original WriteFile has no deadline", [&] { return legacyDeadline(executable, output, true); });
        run("after: blocked read rejects queued writes once", [&] { return failedSession(executable, output, L"stall-reply", "timeout"); });
        run("after: blocked write respects deadline", [&] { return failedSession(executable, output, L"stall-read", "timeout"); });
        run("after: early exit keeps real exit code", [&] { return failedSession(executable, output, L"exit", "exited"); });
        run("after: stream closure differs from process exit", [&] { return failedSession(executable, output, L"close-stream", "stream_closed"); });
        run("after: malformed JSON faults session", [&] { return failedSession(executable, output, L"invalid", "protocol"); });
        run("after: cancellation fails active and queued requests once", [&] {
            Dispatch dispatcher;
            studio::Engine engine(dispatcher.callable(), executable, L"--child stall-reply", {10s, 10s});
            auto marker = output / L"active-command.txt";
            std::filesystem::remove(marker);
            std::vector<Json> replies;
            auto callback = [&](studio::Reply value) { replies.push_back(*value); };
            engine.request({{"op", "add"}, {"marker", winrt::to_string(marker.wstring())}}, callback);
            engine.request({{"op", "save"}}, callback);
            awaitFile(marker);
            auto generation = engine.generation();
            auto then = GetTickCount64();
            engine.cancel();
            dispatcher.pump(); dispatcher.pump();
            require(GetTickCount64() - then < 2000, "Cancellation waited for the request deadline");
            require(engine.generation() != generation, "Cancellation did not invalidate the generation");
            require(replies.size() == 2 && replies[0].at("error").at("kind") == "cancelled", "Cancellation lost a callback");
            require(!dispatcher.wait(30ms), "Cancellation delivered a callback twice");
            return Json{{"responses", replies}};
        });
        run("after: old success already in UI queue cannot apply", [&] {
            Dispatch dispatcher;
            studio::Engine engine(dispatcher.callable(), executable, L"--child echo", {5s, 5s});
            Json result;
            engine.request({{"op", "add"}}, [&](studio::Reply reply) { result = *reply; });
            require(dispatcher.wait(5s), "Echo reply never reached the dispatch queue");
            engine.cancel();
            dispatcher.pump();
            require(!result.at("ok").get<bool>() && result.at("error").at("kind") == "cancelled", "Old queued success survived cancellation");
            return result;
        });
        run("after: oversized response is a recoverable session error", [&] {
            Dispatch dispatcher;
            studio::Engine engine(dispatcher.callable(), executable, L"--child echo", {5s, 5s, 4096});
            std::vector<Json> replies;
            auto callback = [&](studio::Reply reply) { replies.push_back(*reply); };
            engine.request({{"op", "state"}, {"asset", std::string(8192, 'A')}}, callback);
            engine.request({{"op", "save"}}, callback);
            dispatcher.pump(); dispatcher.pump();
            require(!engine.available() && replies.size() == 2 && replies[0].at("error").at("kind") == "response_limit" &&
                replies[1].at("error").at("kind") == "not_sent", "Response limit lost callbacks or sent the queued write");
            return Json{{"configuredLimitBytes", 4096}, {"responses", replies}};
        });
        run("after: close interrupted session without waiting for deadline", [&] {
            Dispatch dispatcher;
            auto engine = std::make_unique<studio::Engine>(dispatcher.callable(), executable, L"--child stall-reply", studio::Engine::Options{10s, 10s});
            Path marker = output / L"close-active.txt";
            std::filesystem::remove(marker);
            Json result;
            engine->request({{"op", "add"}, {"marker", winrt::to_string(marker.wstring())}}, [&](studio::Reply reply) { result = *reply; });
            awaitFile(marker);
            auto then = GetTickCount64();
            engine.reset();
            auto elapsed = GetTickCount64() - then;
            require(elapsed < 2000, "Engine destructor waited for a nonresponsive child");
            dispatcher.pump();
            require(result.at("error").at("kind") == "cancelled", "Closing lost the in-flight callback");
            return Json{{"closeMs", elapsed}, {"response", result}};
        });
        run("after: restart only performs newly requested work", [&] {
            Dispatch dispatcher;
            studio::Engine engine(dispatcher.callable(), executable, L"--child echo", {5s, 5s});
            std::vector<Json> replies;
            for (int i = 0; i < 2; ++i) {
                engine.request({{"op", "add"}, {"source", "2+3"}}, [&](studio::Reply reply) { replies.push_back(*reply); });
                dispatcher.pump();
            }
            require(replies.size() == 2 && replies[0].at("ok").get<bool>() && replies[1].at("ok").get<bool>(),
                "Intentional equal-value commands were deduplicated by transport");
            require(!dispatcher.wait(30ms), "A previous failed session was replayed");
            return Json{{"explicitRequests", replies.size()}};
        });
        run("after: stderr burst does not block reply", [&] {
            Dispatch dispatcher;
            auto stderrPath = Path(log + L".stderr");
            auto before = std::filesystem::exists(stderrPath) ? std::filesystem::file_size(stderrPath) : 0;
            studio::Engine engine(dispatcher.callable(), executable, L"--child stderr", {5s, 5s});
            Json result;
            engine.request({{"op", "probe"}}, [&](studio::Reply reply) { result = *reply; });
            dispatcher.pump();
            require(result.at("ok").get<bool>(), "stderr blocked stdout or was parsed as JSON");
            auto size = std::filesystem::file_size(stderrPath) - before;
            require(size >= 2 * 1024 * 1024, "The actual stderr burst was not preserved");
            return Json{{"stderrBytesWritten", size}};
        });
        auto target = output / L"existing-export.bin";
        std::string original("original\0bytes\xff", 15), replacement(131073, 'N');
        run("before: truncate loses old bytes on mid-write failure", [&] {
            rawWrite(target, original);
            { std::ofstream file(target, std::ios::binary | std::ios::trunc); file.write("partial", 7); file.setstate(std::ios::badbit); }
            require(bytes(target) != original, "The original truncate bug did not reproduce");
            return Json{{"oldBytesPreserved", false}, {"writtenBytes", bytes(target).size()}};
        });
        run("after: incomplete writer preserves original and cleans temporary", [&] {
            rawWrite(target, original);
            try { studio::AtomicFile file(target); file.write(replacement.data(), 8192); throw std::runtime_error("Injected encoder/write failure"); }
            catch (std::runtime_error const&) {}
            require(bytes(target) == original, "Partial export changed the old bytes");
            for (auto const& entry : std::filesystem::directory_iterator(output))
                require(entry.path().extension() != L".tmp", "Failed export leaked its temporary file");
            return Json{{"oldBytesPreserved", true}};
        });
        auto injectedFailure = [&](studio::AtomicFile::Operations operations, int expectedCode) {
            rawWrite(target, original);
            injectedWriteCalls = 0;
            int code = 0;
            try {
                studio::AtomicFile file(target, operations);
                file.write(replacement.data(), replacement.size());
                file.commit();
            } catch (std::system_error const& error) { code = error.code().value(); }
            require(code == expectedCode, "An OS write/flush/close failure was hidden or misclassified");
            require(bytes(target) == original, "An OS write/flush/close failure changed the old file");
            for (auto const& entry : std::filesystem::directory_iterator(output))
                require(entry.path().extension() != L".tmp", "An OS failure leaked the temporary file");
            return Json{{"oldBytesPreserved", true}, {"errorCode", code}, {"injectedWriteCalls", injectedWriteCalls}};
        };
        run("after: partial OS write then disk-full preserves original", [&] {
            studio::AtomicFile::Operations operations;
            operations.write = diskFullAfterPartial;
            auto result = injectedFailure(operations, ERROR_DISK_FULL);
            require(injectedWriteCalls == 2, "The test did not perform a real partial write before failing");
            return result;
        });
        run("after: flush failure preserves original", [&] {
            studio::AtomicFile::Operations operations;
            operations.flush = failedFlush;
            return injectedFailure(operations, ERROR_WRITE_FAULT);
        });
        run("after: close failure preserves original", [&] {
            studio::AtomicFile::Operations operations;
            operations.close = failedClose;
            return injectedFailure(operations, ERROR_WRITE_FAULT);
        });
        run("after: sharing violation preserves original", [&] {
            rawWrite(target, original);
            bool rejected = false;
            {
                studio::AtomicFile file(target);
                file.write(replacement.data(), replacement.size());
                Handle occupied(CreateFileW(target.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr));
                require(bool(occupied), "Could not lock export fixture");
                try { file.commit(); } catch (std::exception const&) { rejected = true; }
                require(bytes(target) == original, "Occupied target changed on commit failure");
            }
            require(rejected, "Occupied target was silently overwritten");
            return Json{{"oldBytesPreserved", true}, {"reportedSuccess", false}};
        });
        run("after: target appearing during write is not overwritten", [&] {
            auto fresh = output / L"appearing.bin";
            std::filesystem::remove(fresh);
            bool rejected = false;
            { studio::AtomicFile file(fresh); file.write(replacement.data(), replacement.size()); rawWrite(fresh, original);
              try { file.commit(); } catch (std::exception const&) { rejected = true; } }
            require(rejected && bytes(fresh) == original, "A newly appearing file was overwritten");
            return Json{{"newcomerPreserved", true}};
        });
        run("after: externally replaced original is not overwritten", [&] {
            rawWrite(target, original);
            auto other = output / L"other-file.bin";
            bool rejected = false;
            { studio::AtomicFile file(target); file.write(replacement.data(), replacement.size());
              rawWrite(other, "another writer");
              studio::native::check(MoveFileExW(other.c_str(), target.c_str(), MOVEFILE_REPLACE_EXISTING) != FALSE, "Replace external fixture");
              try { file.commit(); } catch (std::exception const&) { rejected = true; } }
            require(rejected && bytes(target) == "another writer", "An external replacement was overwritten");
            return Json{{"externalChangePreserved", true}};
        });
        run("after: existing symbolic link is rejected without following it", [&] {
            auto linked = output / L"symlink-existing.bin";
            rawWrite(target, original);
            symbolicLink(linked, target);
            bool rejected = false;
            try { studio::atomicWrite(linked, replacement.data(), replacement.size()); }
            catch (std::exception const&) { rejected = true; }
            require(rejected && std::filesystem::is_symlink(linked) && bytes(target) == original,
                "Export followed or replaced an existing symbolic link");
            std::filesystem::remove(linked);
            return Json{{"linkPreserved", true}, {"referentPreserved", true}};
        });
        run("after: symbolic link appearing during write is preserved", [&] {
            auto linked = output / L"symlink-appearing.bin";
            std::filesystem::remove(linked);
            rawWrite(target, original);
            bool rejected = false;
            { studio::AtomicFile file(linked); file.write(replacement.data(), replacement.size()); symbolicLink(linked, target);
              try { file.commit(); } catch (std::exception const&) { rejected = true; } }
            require(rejected && std::filesystem::is_symlink(linked) && bytes(target) == original,
                "Export overwrote a symbolic link appearing during writing");
            std::filesystem::remove(linked);
            return Json{{"linkPreserved", true}, {"referentPreserved", true}};
        });
        run("after: complete commit replaces exact bytes", [&] {
            rawWrite(target, original);
            studio::atomicWrite(target, replacement.data(), replacement.size());
            require(bytes(target) == replacement, "Successful commit omitted or changed bytes");
            auto fresh = output / L"new-complete.bin";
            std::filesystem::remove(fresh);
            studio::atomicWrite(fresh, original.data(), original.size());
            require(bytes(fresh) == original, "New-file commit changed binary bytes");
            return Json{{"existingBytes", bytes(target).size()}, {"newBytes", bytes(fresh).size()}};
        });
        report["passed"] = failures == 0;
        report["failures"] = failures;
        rawWrite(output / L"NativeReliability.json", report.dump(2) + '\n');
        return failures ? 1 : 0;
    } catch (std::exception const& error) { std::cerr << error.what() << '\n'; return 2; }
      catch (winrt::hresult_error const& error) { std::cerr << winrt::to_string(error.message()) << '\n'; return 2; }
}
