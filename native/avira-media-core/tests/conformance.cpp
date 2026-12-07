// Phase 1 conformance harness for the rational frame-timing twin.
//
// The SAME vectors are asserted by the TypeScript test suite
// (tests/phase1-timeline.test.ts, frameIndexToUs) so the C++ and TS
// implementations cannot drift. This harness is a standalone pure-math test:
//   c++ -std=c++17 -I native/avira-media-core/include \
//     native/avira-media-core/src/avira_media_core.cpp \
//     native/avira-media-core/tests/conformance.cpp -o /tmp/avira-conformance
//   /tmp/avira-conformance
// It proves nothing about the native Expo module builds — the JNI/ObjC++
// bridges remain deferred (see docs/PHASE1.md).
#include "avira_media_core.h"

#include <cstdint>
#include <cstdio>

struct Vector {
  int64_t frame_index;
  int32_t rate_num;
  int32_t rate_den;
  int64_t expected_us;
};

static const Vector kVectors[] = {
    {0, 30000, 1001, 0},          {1, 30000, 1001, 33367},
    {2, 30000, 1001, 66734},      {3, 30000, 1001, 100100},
    {10, 30000, 1001, 333667},    {100, 30000, 1001, 3336667},
    {1000, 30000, 1001, 33366667}, {30000, 30000, 1001, 1001000000},
    {107892, 30000, 1001, 3599996400LL}, {1000000, 30000, 1001, 33366666667LL},
    {0, 24000, 1001, 0},          {1, 24000, 1001, 41709},
    {24, 24000, 1001, 1001000},   {1000, 24000, 1001, 41708334},
    {86386, 24000, 1001, 3603016084LL},
    {0, 60000, 1001, 0},          {1, 60000, 1001, 16684},
    {60, 60000, 1001, 1001000},   {1000, 60000, 1001, 16683334},
    {0, 30, 1, 0},                {1, 30, 1, 33334},
    {30, 30, 1, 1000000},         {90000, 30, 1, 3000000000LL},
    {0, 24, 1, 0},                {1, 24, 1, 41667},
    {24, 24, 1, 1000000},         {86400, 24, 1, 3600000000LL},
};

int main() {
  int failures = 0;
  for (const auto& vector : kVectors) {
    const int64_t actual = avira::media::frame_time_us_rational(
        vector.frame_index, vector.rate_num, vector.rate_den);
    if (actual != vector.expected_us) {
      std::printf("FAIL frame=%lld rate=%d/%d expected=%lld actual=%lld\n",
                  static_cast<long long>(vector.frame_index), vector.rate_num,
                  vector.rate_den, static_cast<long long>(vector.expected_us),
                  static_cast<long long>(actual));
      ++failures;
    }
  }
  const int total = static_cast<int>(sizeof(kVectors) / sizeof(kVectors[0]));
  std::printf("%s: %d/%d vectors passed\n", failures == 0 ? "PASS" : "FAIL",
              total - failures, total);
  return failures == 0 ? 0 : 1;
}
