#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <wchar.h>
#include "AxiomWinCanvas.h"

typedef int (*Render)(const uint8_t *,size_t,int,uint8_t **,size_t *);
static INIT_ONCE once = INIT_ONCE_STATIC_INIT;
static Render render = NULL;
static BOOL CALLBACK load_renderer(PINIT_ONCE unused, void *argument, void **output) {
    WCHAR path[32768];
    DWORD size = GetModuleFileNameW(NULL,path,ARRAYSIZE(path));
    if (!size || size >= ARRAYSIZE(path)) return FALSE;
    WCHAR *suffix = wcsrchr(path,L'\\');
    const WCHAR module[] = L"\\AxiomRender.dll";
    if (!suffix || (suffix-path)+ARRAYSIZE(module)>ARRAYSIZE(path)) return FALSE;
    memcpy(suffix,module,sizeof(module));
    HMODULE image = LoadLibraryExW(path,NULL,LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR|LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!image) return FALSE;
    render = (Render)GetProcAddress(image,"axiom_render_v1");
    if (!render) FreeLibrary(image);
    return render != NULL;
}
int axiom_win_render(const uint8_t *state,size_t count,int pdf,uint8_t **data,size_t *length) {
    if (!InitOnceExecuteOnce(&once,load_renderer,NULL,NULL)) return -1;
    return render(state,count,pdf,data,length);
}
void axiom_win_render_release(uint8_t *data) {
    if (data) HeapFree(GetProcessHeap(),0,data);
}
#endif
