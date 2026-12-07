#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

int64_t avira_frame_time_us(int64_t frame_index, int32_t frame_rate);
int64_t avira_frame_time_us_rational(int64_t frame_index, int32_t rate_num, int32_t rate_den);
double avira_interpolate_keyframes(const int64_t* times_us, const double* values, int32_t count, int64_t local_time_us, double fallback);
double avira_cubic_bezier_easing(double x, double x1, double y1, double x2, double y2);
void avira_fit_proxy_dimensions(int32_t source_width, int32_t source_height, int32_t max_width, int32_t max_height, int32_t* output_width, int32_t* output_height);

#ifdef __cplusplus
}
#endif
