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
/**
 * Phase 1: rational frame timing. Frame rate is num/den frames per second
 * (e.g. 30000/1001 for 29.97). Returns frame_index * den * 1'000'000 / num
 * taken as the first whole microsecond of the frame (ceiling) — the
 * exact twin of the TypeScript
 * `frameIndexToUs` in features/timeline/model.ts; both are conformance
 * tested against the same vectors (tests/conformance.cpp).
 */
int64_t frame_time_us_rational(int64_t frame_index, int32_t rate_num, int32_t rate_den);
double interpolate(const KeyframePoint* points, int32_t count, int64_t local_time_us, double fallback);
/**
 * Cubic Bézier easing twin of `cubicBezierEasing` in
 * features/timeline/model.ts: endpoints (0,0)/(1,1), control points
 * (x1,y1)/(x2,y2); solves the curve parameter for x with the same
 * Newton + bisection strategy so TS and C++ cannot drift (conformance
 * vectors in tests/conformance.cpp).
 */
double cubic_bezier_easing(double x, double x1, double y1, double x2, double y2);
ProxyDimensions fit_proxy_dimensions(int32_t source_width, int32_t source_height, int32_t max_width, int32_t max_height);

} // namespace avira::media
