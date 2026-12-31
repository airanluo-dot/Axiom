#pragma once
#include <stdint.h>
#if defined(_WIN32)
// Returns an opaque lock owned by this module. The path is null-terminated UTF-16.
void *axiom_win_lock(const uint16_t *path);
void axiom_win_unlock(void *file);
#endif

#if defined(_WIN32)
// Return the length of the canonical UTF-16 path, or zero on failure.
// Existing parent directories (including junctions) are resolved by the OS.
uint32_t axiom_win_path(const uint16_t *path, uint16_t *output, uint32_t capacity,
                        int preserve_name);
#endif
