#pragma once
#include "WinHandle.h"
#include <algorithm>
#include <atomic>
#include <cstdint>
#include <filesystem>
#include <optional>
#include <stdexcept>
#include <string>

namespace studio {
/// A failed/cancelled writer only removes its private temporary file. In
/// particular, it never opens the destination with CREATE_ALWAYS/TRUNCATE_EXISTING.
/// Call commit only after every encoder and stream has reported success.
class AtomicFile final {
public:
    struct Operations {
        decltype(&WriteFile) write = &WriteFile;
        decltype(&FlushFileBuffers) flush = &FlushFileBuffers;
        decltype(&CloseHandle) close = &CloseHandle;
    };
    explicit AtomicFile(std::filesystem::path destination) : AtomicFile(std::move(destination), Operations{}) {}
    // Dependency injection is used only by the standalone native failure tests;
    // production callers use the ordinary Win32 functions above.
    AtomicFile(std::filesystem::path destination, Operations operations)
        : destination_(std::filesystem::absolute(std::move(destination))), original_(inspect(destination_)), operations_(operations) {
        static std::atomic<uint64_t> sequence{0};
        for (unsigned attempt = 0; attempt != 128; ++attempt) {
            temporary_ = destination_.parent_path() / (L".axiom-export-" +
                std::to_wstring(GetCurrentProcessId()) + L"-" + std::to_wstring(GetTickCount64()) + L"-" +
                std::to_wstring(++sequence) + L".tmp");
            stream_.reset(CreateFileW(temporary_.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
                FILE_ATTRIBUTE_NORMAL | FILE_FLAG_SEQUENTIAL_SCAN, nullptr));
            if (stream_) return;
            auto code = GetLastError();
            if (code != ERROR_FILE_EXISTS && code != ERROR_ALREADY_EXISTS)
                throw std::system_error(static_cast<int>(code), std::system_category(), "Create export temporary file");
        }
        throw std::runtime_error("Cannot create a unique export temporary file");
    }
    ~AtomicFile() {
        stream_.reset();
        if (!temporary_.empty()) DeleteFileW(temporary_.c_str());
    }
    AtomicFile(AtomicFile const&) = delete;
    AtomicFile& operator=(AtomicFile const&) = delete;

    void write(void const* source, size_t size) {
        if (!stream_ || finished_) throw std::logic_error("Export writer is already closed");
        auto bytes = static_cast<char const*>(source);
        while (size) {
            DWORD written = 0;
            native::check(operations_.write(stream_.get(), bytes, static_cast<DWORD>(std::min<size_t>(size, 1024 * 1024)),
                &written, nullptr) != FALSE, "Write export temporary file");
            if (!written) throw std::runtime_error("Incomplete export write");
            bytes += written;
            size -= written;
        }
    }

    void commit() {
        if (finished_) throw std::logic_error("Export writer was already committed");
        native::check(operations_.flush(stream_.get()) != FALSE, "Flush export temporary file");
        native::check(operations_.close(stream_.release()) != FALSE, "Close export temporary file");
        finished_ = true;
        auto current = inspect(destination_);
        // Existing-file change detection is optimistic: this Win32 path rename
        // has no expected-destination-file-ID argument. Do not describe it as a
        // compare-and-swap against hostile changes after this final inspection.
        if (original_.has_value() != current.has_value() ||
            (original_ && !same(*original_, *current)))
            throw std::runtime_error("The export destination changed while writing; choose a new file name");

        // Both names are in the same directory. No COPY_ALLOWED, delete-before-
        // rename or fallback truncation: a sharing violation leaves the old bytes.
        // A destination that did not exist when chosen uses an atomic no-replace
        // rename, so a file/link appearing even after inspect is not overwritten.
        DWORD flags = MOVEFILE_WRITE_THROUGH | (original_ ? MOVEFILE_REPLACE_EXISTING : 0);
        native::check(MoveFileExW(temporary_.c_str(), destination_.c_str(), flags) != FALSE,
            "Commit export temporary file");
        temporary_.clear();
    }

private:
    static std::optional<BY_HANDLE_FILE_INFORMATION> inspect(std::filesystem::path const& path) {
        native::Handle file(CreateFileW(path.c_str(), FILE_READ_ATTRIBUTES,
            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
            FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_BACKUP_SEMANTICS, nullptr));
        if (!file) {
            auto code = GetLastError();
            if (code == ERROR_FILE_NOT_FOUND || code == ERROR_PATH_NOT_FOUND) return std::nullopt;
            throw std::system_error(static_cast<int>(code), std::system_category(), "Inspect export destination");
        }
        BY_HANDLE_FILE_INFORMATION info{};
        native::check(GetFileInformationByHandle(file.get(), &info) != FALSE, "Inspect export file identity");
        if (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT))
            throw std::runtime_error("Choose a regular file, not a directory or symbolic link");
        return info;
    }
    static bool same(BY_HANDLE_FILE_INFORMATION const& a, BY_HANDLE_FILE_INFORMATION const& b) noexcept {
        return a.dwVolumeSerialNumber == b.dwVolumeSerialNumber && a.nFileIndexHigh == b.nFileIndexHigh &&
            a.nFileIndexLow == b.nFileIndexLow && a.nFileSizeHigh == b.nFileSizeHigh && a.nFileSizeLow == b.nFileSizeLow &&
            CompareFileTime(&a.ftCreationTime, &b.ftCreationTime) == 0 &&
            CompareFileTime(&a.ftLastWriteTime, &b.ftLastWriteTime) == 0;
    }
    std::filesystem::path destination_, temporary_;
    std::optional<BY_HANDLE_FILE_INFORMATION> original_;
    native::Handle stream_;
    Operations operations_;
    bool finished_ = false;
};

inline void atomicWrite(std::filesystem::path const& path, void const* bytes, size_t size) {
    AtomicFile file(path);
    file.write(bytes, size);
    file.commit();
}
}
