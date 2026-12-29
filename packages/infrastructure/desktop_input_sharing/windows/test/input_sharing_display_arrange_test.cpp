// Unit tests for pure Windows display-origin validation invariants.
#include "../input_sharing_display_arrange.h"

#include <cstdlib>
#include <iostream>

using input_sharing::DisplayGeometry;
using input_sharing::DisplayOriginTarget;
using input_sharing::ValidateDisplayOrigins;

/// Fails the test process immediately when [condition] is false.
static void Require(bool condition, const char* message) {
  if (!condition) {
    std::cerr << "FAIL: " << message << std::endl;
    std::exit(1);
  }
}

/// Exercises ID parity, primary anchoring, overlap, gap, and 3-display chains.
int main() {
  const DisplayGeometry primary{"primary", 0, 0, 1920, 1080, true};
  const DisplayGeometry ext1{"ext1", 1920, 0, 2560, 1440, false};
  const DisplayGeometry ext2{"ext2", 4480, 0, 1920, 1080, false};

  Require(
      ValidateDisplayOrigins({primary, ext1}, {{"primary", 0, 0}, {"ext1", -2560, 0}}) == "ok",
      "left placement should pass");
  Require(
      ValidateDisplayOrigins({primary, ext1, ext2},
                             {{"primary", 0, 0}, {"ext1", 0, -1440}, {"ext2", 2560, -1440}}) == "ok",
      "three-display L shape should pass");
  Require(
      ValidateDisplayOrigins({primary, ext1}, {{"primary", 10, 0}, {"ext1", 1930, 0}}) == "invalid",
      "moved primary must be rejected");
  Require(
      ValidateDisplayOrigins({primary, ext1}, {{"primary", 0, 0}, {"ext1", 1000, 0}}) == "invalid",
      "overlap must be rejected");
  Require(
      ValidateDisplayOrigins({primary, ext1}, {{"primary", 0, 0}, {"ext1", 1921, 0}}) == "invalid",
      "floating gap must be rejected");
  Require(
      ValidateDisplayOrigins({primary, ext1}, {{"primary", 0, 0}, {"unknown", 1920, 0}}) == "stale",
      "unknown display ID must report stale");
  Require(
      ValidateDisplayOrigins({primary, ext1}, {{"primary", 0, 0}, {"primary", 1920, 0}}) == "invalid",
      "duplicate ID must be rejected");
  Require(
      ValidateDisplayOrigins({primary, ext1}, {{"primary", 0, 0}}) == "stale",
      "missing display ID must report stale");
  return 0;
}
