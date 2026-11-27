#pragma once

#include <cstdint>

namespace avira::media {

struct KeyframePoint {
  int64_t time_us;
  double value;
};

int64_t frame_time_us(int64_t frame_index, int32_t frame_rate);
double interpolate(const KeyframePoint* points, int32_t count, int64_t local_time_us, double fallback);

} // namespace avira::media
