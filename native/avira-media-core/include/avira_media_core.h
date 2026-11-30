#pragma once

#include <cstdint>

namespace avira::media {

struct KeyframePoint {
  int64_t time_us;
  double value;
};

struct ProxyDimensions {
  int32_t width;
  int32_t height;
};

int64_t frame_time_us(int64_t frame_index, int32_t frame_rate);
double interpolate(const KeyframePoint* points, int32_t count, int64_t local_time_us, double fallback);
ProxyDimensions fit_proxy_dimensions(int32_t source_width, int32_t source_height, int32_t max_width, int32_t max_height);

} // namespace avira::media
