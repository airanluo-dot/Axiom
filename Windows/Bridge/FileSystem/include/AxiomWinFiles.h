#pragma once
#include <stdint.h>
#if defined(_WIN32)
// Returns an opaque lock owned by this module. The path is null-terminated UTF-16.
void *axiom_win_lock(const uint16_t *path);
void axiom_win_unlock(void *file);
#endif
