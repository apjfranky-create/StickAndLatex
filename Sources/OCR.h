#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
// Returns the length, -2 for timeout, -1 for model error.
int recognize_tokens(const char *directory, float *rgb, int32_t *result, int capacity);
#ifdef __cplusplus
}
#endif
