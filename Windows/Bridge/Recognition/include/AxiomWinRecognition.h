#pragma once
#include <stdint.h>
#include <stddef.h>
#ifdef _WIN32
int axiom_win_vision_installed(void);
char *axiom_win_recognize(const uint8_t *bytes, size_t count, int drawing, int formula,
                          int max_steps, double seconds, const char *languages);
void axiom_win_release_result(char *result);
#endif
