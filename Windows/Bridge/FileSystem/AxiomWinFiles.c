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
