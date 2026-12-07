#include "avira_media_c_api.h"
#include "avira_media_core.h"

#include <vector>

extern "C" int64_t avira_frame_time_us(int64_t frame_index, int32_t frame_rate) {
  return avira::media::frame_time_us(frame_index, frame_rate);
}

extern "C" int64_t avira_frame_time_us_rational(int64_t frame_index, int32_t rate_num, int32_t rate_den) {
  return avira::media::frame_time_us_rational(frame_index, rate_num, rate_den);
}

extern "C" double avira_interpolate_keyframes(const int64_t* times_us, const double* values, int32_t count, int64_t local_time_us, double fallback) {
  if (times_us == nullptr || values == nullptr || count <= 0) return fallback;
  std::vector<avira::media::KeyframePoint> points;
  points.reserve(static_cast<size_t>(count));
  for (int32_t index = 0; index < count; ++index) points.push_back({ times_us[index], values[index] });
  return avira::media::interpolate(points.data(), count, local_time_us, fallback);
}

extern "C" double avira_cubic_bezier_easing(double x, double x1, double y1, double x2, double y2) {
  return avira::media::cubic_bezier_easing(x, x1, y1, x2, y2);
}

extern "C" void avira_fit_proxy_dimensions(int32_t source_width, int32_t source_height, int32_t max_width, int32_t max_height, int32_t* output_width, int32_t* output_height) {
  if (output_width == nullptr || output_height == nullptr) return;
  const auto dimensions = avira::media::fit_proxy_dimensions(source_width, source_height, max_width, max_height);
  *output_width = dimensions.width;
  *output_height = dimensions.height;
}
