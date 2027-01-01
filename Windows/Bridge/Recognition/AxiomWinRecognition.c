#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>
#include "AxiomWinRecognition.h"

typedef char *(*Recognize)(const uint8_t *,size_t,int,int,int,double,const char *);
static INIT_ONCE once = INIT_ONCE_STATIC_INIT;
static Recognize recognize = NULL;
static int module_path(WCHAR *path, DWORD capacity) {
    DWORD len = GetModuleFileNameW(NULL, path, capacity);
    if (len == 0 || len >= capacity) return 0;
    WCHAR *base = wcsrchr(path,L'\\');
    const WCHAR file[] = L"\\vision\\AxiomVision.dll";
    if (!base || (base - path) + ARRAYSIZE(file) > capacity) return 0;
    memcpy(base, file, sizeof(file));
    return 1;
}
int axiom_win_vision_installed(void) {
    WCHAR path[32768];
    if (!module_path(path, ARRAYSIZE(path))) return 0;
    DWORD attr = GetFileAttributesW(path);
    return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}
static BOOL CALLBACK start_vision(PINIT_ONCE unused, void *arg, void **state) {
    WCHAR path[32768];
    if (!module_path(path, ARRAYSIZE(path))) return FALSE;
    HMODULE module = LoadLibraryExW(path, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR |
        LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module) return FALSE;
    recognize = (Recognize)GetProcAddress(module, "axiom_vision_recognize_v1");
    if (!recognize) FreeLibrary(module);
    return recognize != NULL;
}
char *axiom_win_recognize(const uint8_t *bytes,size_t count,int drawing,int formula,
                          int max_steps,double seconds,const char *languages) {
    if (!InitOnceExecuteOnce(&once,start_vision,NULL,NULL)) return NULL;
    return recognize(bytes,count,drawing,formula,max_steps,seconds,languages);
}
void axiom_win_release_result(char *result) {
    if (result) HeapFree(GetProcessHeap(),0,result);
}
#endif
