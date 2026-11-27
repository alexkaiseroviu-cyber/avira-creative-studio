#include "avira_media_core.h"

#include <algorithm>

namespace avira::media {

int64_t frame_time_us(int64_t frame_index, int32_t frame_rate) {
  if (frame_rate <= 0 || frame_index < 0) return 0;
  return (frame_index * 1'000'000LL) / frame_rate;
}

double interpolate(const KeyframePoint* points, int32_t count, int64_t local_time_us, double fallback) {
  if (points == nullptr || count <= 0) return fallback;
  if (local_time_us <= points[0].time_us) return points[0].value;
  if (local_time_us >= points[count - 1].time_us) return points[count - 1].value;

  for (int32_t index = 1; index < count; ++index) {
    const auto& right = points[index];
    if (local_time_us <= right.time_us) {
      const auto& left = points[index - 1];
      const double span = static_cast<double>(right.time_us - left.time_us);
      const double progress = span <= 0.0 ? 0.0 : static_cast<double>(local_time_us - left.time_us) / span;
      return left.value + (right.value - left.value) * std::clamp(progress, 0.0, 1.0);
    }
  }
  return points[count - 1].value;
}

} // namespace avira::media
