#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "AxiomWinFiles.h"

void *axiom_win_lock(const uint16_t *path) {
    if (!path || !*path) return NULL;
    const WCHAR *native = (const WCHAR *)path;
    // Foundation may return a POSIX path with a slash preceding the drive.
    if (native[0] == L'/' && native[1] && native[2] == L':') native++;
    HANDLE file = CreateFileW(native, GENERIC_READ | GENERIC_WRITE,
        FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_ALWAYS,
        FILE_ATTRIBUTE_HIDDEN | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (file == INVALID_HANDLE_VALUE) return NULL;
    FILE_ATTRIBUTE_TAG_INFO info;
    OVERLAPPED offset = {0};
    if (!GetFileInformationByHandleEx(file, FileAttributeTagInfo, &info, sizeof(info)) ||
        (info.FileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
        !LockFileEx(file, LOCKFILE_EXCLUSIVE_LOCK, 0, MAXDWORD, MAXDWORD, &offset)) {
        CloseHandle(file);
        return NULL;
    }
    return file;
}

void axiom_win_unlock(void *file) {
    if (!file) return;
    OVERLAPPED offset = {0};
    UnlockFileEx((HANDLE)file, 0, MAXDWORD, MAXDWORD, &offset);
    CloseHandle((HANDLE)file);
}
#endif

#if defined(_WIN32)
#include <wchar.h>
#include <stdlib.h>

uint32_t axiom_win_path(const uint16_t *path, uint16_t *output, uint32_t capacity,
                        int preserve_name) {
    if (!path || !*path || !output || capacity < 8 || capacity > 32768) return 0;
    const WCHAR *input = (const WCHAR *)path;
    if (input[0] == L'/' && input[1] && input[2] == L':') input++;
    WCHAR *full = calloc(capacity, sizeof(WCHAR));
    WCHAR *result = (WCHAR *)output;
    DWORD written = 0;
    if (!full) return 0;
    DWORD length = GetFullPathNameW(input, capacity, full, NULL);
    if (!length || length >= capacity || length < 3 ||
        (full[1] == L':' ? full[2] != L'\\' : wcsncmp(full, L"\\\\", 2)) ||
        !wcsncmp(full, L"\\\\?\\", 4) || !wcsncmp(full, L"\\\\.\\", 4) ||
        wcschr(full + 2, L':')) goto done;
    while (length > 3 && full[length - 1] == L'\\') full[--length] = 0;
    DWORD end = length;
    for (;;) {
        WCHAR next = full[end];
        full[end] = 0;
        if (!preserve_name || end != length) {
            HANDLE file = CreateFileW(full, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                NULL, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
            if (file != INVALID_HANDLE_VALUE) {
                DWORD n = GetFinalPathNameByHandleW(file, result, capacity, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
                CloseHandle(file);
                if (n < 7 || n >= capacity || wcsncmp(result, L"\\\\?\\", 4)) goto done;
                if (!wcsncmp(result, L"\\\\?\\UNC\\", 8)) {
                    memmove(result + 2, result + 8, (n - 7) * sizeof(WCHAR));
                    n -= 6;
                } else if (result[5] == L':') {
                    memmove(result, result + 4, (n - 3) * sizeof(WCHAR));
                    n -= 4;
                } else goto done;
                full[end] = next;
                if (end < length && result[n - 1] == L'\\' && full[end] == L'\\') ++end;
                if (n + length - end >= capacity) goto done;
                memcpy(result + n, full + end, (length - end + 1) * sizeof(WCHAR));
                written = n + length - end;
                goto done;
            }
            DWORD error = GetLastError();
            if (error != ERROR_PATH_NOT_FOUND && error != ERROR_FILE_NOT_FOUND) goto done;
            // Never mistake an inaccessible or broken link for a new file.
            if (GetFileAttributesW(full) != INVALID_FILE_ATTRIBUTES) goto done;
        }
        full[end] = next;
        if (end <= 3) goto done;
        while (end > 3 && full[--end] != L'\\') {}
        if (end == 3 && full[1] != L':') goto done;
    }
done:
    free(full);
    return written;
}
#endif
