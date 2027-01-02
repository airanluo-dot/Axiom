#pragma once
#include <windows.h>
#include <system_error>
#include <utility>

namespace studio::native {
inline void check(bool success, char const* operation) {
    if (!success) throw std::system_error(static_cast<int>(GetLastError()), std::system_category(), operation);
}

class Handle final {
public:
    Handle() noexcept = default;
    explicit Handle(HANDLE value) noexcept : value_(value) {}
    ~Handle() { reset(); }
    Handle(Handle const&) = delete;
    Handle& operator=(Handle const&) = delete;
    Handle(Handle&& other) noexcept : value_(other.release()) {}
    Handle& operator=(Handle&& other) noexcept {
        if (this != &other) reset(other.release());
        return *this;
    }
    explicit operator bool() const noexcept { return value_ && value_ != INVALID_HANDLE_VALUE; }
    HANDLE get() const noexcept { return value_; }
    HANDLE release() noexcept { return std::exchange(value_, nullptr); }
    void reset(HANDLE next = nullptr) noexcept {
        auto previous = std::exchange(value_, next);
        if (previous && previous != INVALID_HANDLE_VALUE) CloseHandle(previous);
    }
    void closeChecked() {
        auto previous = release();
        if (previous && previous != INVALID_HANDLE_VALUE) check(CloseHandle(previous) != FALSE, "CloseHandle");
    }
private:
    HANDLE value_ = nullptr;
};
}
