#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

int64_t avira_frame_time_us(int64_t frame_index, int32_t frame_rate);
double avira_interpolate_keyframes(const int64_t* times_us, const double* values, int32_t count, int64_t local_time_us, double fallback);

#ifdef __cplusplus
}
#endif
