#pragma once
#include <stdint.h>
#include <stddef.h>
#ifdef _WIN32
// Returns either encoded bytes (status zero) or diagnostic UTF-8 (non-zero).
int axiom_win_render(const uint8_t *state, size_t count, int pdf, uint8_t **data, size_t *length);
void axiom_win_render_release(uint8_t *data);
#endif
