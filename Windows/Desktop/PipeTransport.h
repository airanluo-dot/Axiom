#pragma once
#include "WinHandle.h"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <limits>
#include <memory>
#include <string>
#include <thread>
#include <vector>

namespace studio::native {
struct PipePair { Handle parent, child; };

/// Anonymous pipes cannot do overlapped I/O. The parent owns a local, one-client
/// named pipe; only its synchronous child endpoint is inherited by CreateProcess.
inline PipePair privatePipe(bool parentWrites) {
    static std::atomic<uint64_t> sequence{0};
    auto name = L"\\\\.\\pipe\\Axiom-Studio-" + std::to_wstring(GetCurrentProcessId()) + L"-" +
        std::to_wstring(GetTickCount64()) + L"-" + std::to_wstring(++sequence);
    PipePair result;
    result.parent.reset(CreateNamedPipeW(name.c_str(),
        (parentWrites ? PIPE_ACCESS_OUTBOUND : PIPE_ACCESS_INBOUND) | FILE_FLAG_OVERLAPPED | FILE_FLAG_FIRST_PIPE_INSTANCE,
        PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS, 1, 65536, 65536, 0, nullptr));
    check(static_cast<bool>(result.parent), "Create private studio pipe");
    SECURITY_ATTRIBUTES inheritance{sizeof(SECURITY_ATTRIBUTES), nullptr, TRUE};
    result.child.reset(CreateFileW(name.c_str(), parentWrites ? GENERIC_READ : GENERIC_WRITE,
        0, &inheritance, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr));
    check(static_cast<bool>(result.child), "Connect private studio pipe");
    OVERLAPPED connection{};
    Handle ready(CreateEventW(nullptr, TRUE, FALSE, nullptr));
    check(static_cast<bool>(ready), "Create pipe connection event");
    connection.hEvent = ready.get();
    if (!ConnectNamedPipe(result.parent.get(), &connection)) {
        auto code = GetLastError();
        // The client endpoint was opened above, so it has already connected.
        if (code != ERROR_PIPE_CONNECTED)
            throw std::system_error(static_cast<int>(code), std::system_category(), "Connect studio parent pipe");
    }
    return result;
}

class TransportFailure final : public std::runtime_error {
public:
    TransportFailure(std::string kind, std::string message, DWORD code = 0)
        : std::runtime_error(std::move(message)), kind(std::move(kind)), code(code) {}
    std::string kind;
    DWORD code;
};

/// A deadline covers both writing the command and reading its complete reply.
/// Buffers/OVERLAPPED storage outlive cancellation completion, including the rare
/// case where a driver is slower than the bounded cancellation grace period.
class PipeTransport final {
public:
    using Clock = std::chrono::steady_clock;
    PipeTransport(HANDLE write, HANDLE read, HANDLE child, HANDLE cancelled, size_t maximumReply)
        : write_(write), read_(read), child_(child), cancelled_(cancelled), maximumReply_(maximumReply) {}

    std::string exchange(std::string const& line, Clock::time_point deadline) {
        written_ = received_ = 0;
        attempted_ = false;
        size_t offset = 0;
        while (offset != line.size()) {
            size_t count = std::min<size_t>(65536, line.size() - offset);
            auto request = std::make_shared<Operation>(count);
            std::copy_n(line.data() + offset, count, request->bytes.data());
            auto n = transfer(write_, request, true, deadline);
            if (!n) throw TransportFailure("io", "计算进程未接收完整请求。", ERROR_WRITE_FAULT);
            offset += n;
            written_ += n;
        }
        size_t begin = 0;
        for (;;) {
            auto end = remainder_.find('\n', begin);
            if (end != std::string::npos) {
                auto result = remainder_.substr(0, end);
                remainder_.erase(0, end + 1);
                return result;
            }
            begin = remainder_.size();
            auto request = std::make_shared<Operation>(65536);
            auto n = transfer(read_, request, false, deadline);
            if (!n) exited();
            received_ += n;
            if (remainder_.size() + n > maximumReply_)
                throw TransportFailure("response_limit", "计算进程的回复超过本窗口的容量限制，原文件和当前草稿未被覆盖；可以保留恢复副本后重启。", ERROR_BUFFER_OVERFLOW);
            remainder_.append(request->bytes.data(), n);
        }
    }
    size_t written() const noexcept { return written_; }
    size_t received() const noexcept { return received_; }
    bool attempted() const noexcept { return attempted_; }

private:
    struct Operation {
        explicit Operation(size_t size) : bytes(size), event(CreateEventW(nullptr, TRUE, FALSE, nullptr)) {
            check(static_cast<bool>(event), "Create studio I/O event");
            native.hEvent = event.get();
        }
        std::vector<char> bytes;
        Handle event;
        OVERLAPPED native{};
    };
    [[noreturn]] void exited() const {
        DWORD code = 0;
        WaitForSingleObject(child_, 50);
        if (!GetExitCodeProcess(child_, &code)) code = GetLastError();
        if (code == STILL_ACTIVE)
            throw TransportFailure("stream_closed", "计算进程关闭了通信管道；草稿已保留，请恢复计算进程。", code);
        throw TransportFailure("exited", "计算进程已退出；草稿已保留，请恢复计算进程。", code);
    }
    void checkDeadline(Clock::time_point deadline) const {
        if (WaitForSingleObject(cancelled_, 0) == WAIT_OBJECT_0)
            throw TransportFailure("cancelled", "操作已取消；未确认的更改不会自动重试。", ERROR_CANCELLED);
        if (Clock::now() >= deadline)
            throw TransportFailure("timeout", "计算进程未在期限内回复；草稿已保留，可以恢复计算进程。", WAIT_TIMEOUT);
    }
    static void cancelPending(HANDLE pipe, std::shared_ptr<Operation> const& operation) {
        CancelIoEx(pipe, &operation->native);
        if (WaitForSingleObject(operation->event.get(), 1000) != WAIT_OBJECT_0) {
            // Do not free an OVERLAPPED/buffer that the kernel still owns. This
            // reaper never refers to Engine or the UI and cannot block closing.
            std::thread([operation] { WaitForSingleObject(operation->event.get(), INFINITE); }).detach();
        }
    }
    DWORD transfer(HANDLE pipe, std::shared_ptr<Operation> const& operation, bool writing, Clock::time_point deadline) {
        checkDeadline(deadline);
        DWORD count = 0;
        if (writing) attempted_ = true;
        BOOL completed = writing
            ? WriteFile(pipe, operation->bytes.data(), static_cast<DWORD>(operation->bytes.size()), &count, &operation->native)
            : ReadFile(pipe, operation->bytes.data(), static_cast<DWORD>(operation->bytes.size()), &count, &operation->native);
        if (completed) return count;
        auto code = GetLastError();
        if (code != ERROR_IO_PENDING) {
            if (code == ERROR_BROKEN_PIPE || code == ERROR_PIPE_NOT_CONNECTED || code == ERROR_NO_DATA) exited();
            throw TransportFailure("io", "计算进程管道读写失败。", code);
        }
        auto remaining = std::chrono::duration_cast<std::chrono::milliseconds>(deadline - Clock::now()).count();
        DWORD timeout = static_cast<DWORD>(std::clamp<int64_t>(remaining, 0, MAXDWORD - 1));
        HANDLE events[] = {cancelled_, operation->event.get(), child_};
        auto result = WaitForMultipleObjects(3, events, FALSE, timeout);
        if (result == WAIT_OBJECT_0 + 1) {
            if (GetOverlappedResult(pipe, &operation->native, &count, FALSE)) return count;
            code = GetLastError();
            if (code == ERROR_BROKEN_PIPE || code == ERROR_PIPE_NOT_CONNECTED || code == ERROR_NO_DATA) exited();
            throw TransportFailure("io", "计算进程管道读写失败。", code);
        }
        code = GetLastError();
        cancelPending(pipe, operation);
        if (result == WAIT_OBJECT_0)
            throw TransportFailure("cancelled", "操作已取消；未确认的更改不会自动重试。", ERROR_CANCELLED);
        if (result == WAIT_TIMEOUT)
            throw TransportFailure("timeout", "计算进程未在期限内回复；草稿已保留，可以恢复计算进程。", WAIT_TIMEOUT);
        if (result == WAIT_OBJECT_0 + 2) exited();
        throw TransportFailure("io", "等待计算进程失败。", code);
    }
    HANDLE write_, read_, child_, cancelled_;
    size_t maximumReply_;
    std::string remainder_;
    size_t written_ = 0, received_ = 0;
    bool attempted_ = false;
};
}
