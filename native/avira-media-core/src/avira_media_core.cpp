#include "avira_media_core.h"

#include <algorithm>
#include <cmath>

namespace avira::media {

int64_t frame_time_us(int64_t frame_index, int32_t frame_rate) {
  if (frame_rate <= 0 || frame_index < 0) return 0;
  return (frame_index * 1'000'000LL) / frame_rate;
}

int64_t frame_time_us_rational(int64_t frame_index, int32_t rate_num, int32_t rate_den) {
  if (rate_num <= 0 || rate_den <= 0 || frame_index < 0) return 0;
  // __int128 keeps frame_index * den * 1e6 exact for any realistic timeline.
  // Ceiling, exactly like the TS twin: the frame start is the first whole
  // microsecond belonging to the frame; truncation or round-to-nearest can
  // land below the true boundary, inside the previous frame.
  const __int128 numerator = static_cast<__int128>(frame_index) * rate_den * 1'000'000LL + (rate_num - 1);
  return static_cast<int64_t>(numerator / rate_num);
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

double cubic_bezier_easing(double x, double x1, double y1, double x2, double y2) {
  const double clamped_x = std::clamp(x, 0.0, 1.0);
  if (clamped_x == 0.0 || clamped_x == 1.0) return clamped_x;
  const auto sample_x = [&](double t) {
    return 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t;
  };
  const auto sample_y = [&](double t) {
    return 3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t;
  };
  const auto sample_derivative_x = [&](double t) {
    return 3 * (1 - t) * (1 - t) * x1 + 6 * (1 - t) * t * (x2 - x1) + 3 * t * t * (1 - x2);
  };
  double t = clamped_x;
  bool solved = false;
  for (int i = 0; i < 8; ++i) {
    const double error = sample_x(t) - clamped_x;
    if (std::abs(error) < 1e-6) { solved = true; break; }
    const double derivative = sample_derivative_x(t);
    if (std::abs(derivative) < 1e-6) break;
    t -= error / derivative;
    if (t < 0.0 || t > 1.0) break;
  }
  if (!solved) {
    double low = 0.0;
    double high = 1.0;
    t = clamped_x;
    for (int i = 0; i < 24; ++i) {
      const double value = sample_x(t);
      if (std::abs(value - clamped_x) < 1e-6) break;
      if (value < clamped_x) low = t; else high = t;
      t = (low + high) / 2;
    }
  }
  return sample_y(t);
}

ProxyDimensions fit_proxy_dimensions(int32_t source_width, int32_t source_height, int32_t max_width, int32_t max_height) {
  if (source_width <= 0 || source_height <= 0 || max_width <= 0 || max_height <= 0) return {0, 0};
  const double scale = std::min(1.0, std::min(static_cast<double>(max_width) / source_width, static_cast<double>(max_height) / source_height));
  const auto width = std::max(1, static_cast<int32_t>(std::lround(source_width * scale)));
  const auto height = std::max(1, static_cast<int32_t>(std::lround(source_height * scale)));
  return {width, height};
}

} // namespace avira::media
