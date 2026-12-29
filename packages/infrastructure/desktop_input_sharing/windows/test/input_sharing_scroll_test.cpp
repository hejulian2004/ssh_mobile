// Exercise two-contact panning without injecting input into a user's desktop.
#include "../../windows/runner/input_sharing_scroll.h"

#include <cassert>
#include <vector>

namespace {
struct Sample {
  int x, y;
  uint32_t time;
  bool contact;
};

struct Pad {
  std::vector<Sample> samples;
  int fail_at = -1;

  /// A failed injection must not cause a second copy of successful movement.
  bool Frame(int x, int y, uint32_t time, bool contact) {
    if (static_cast<int>(samples.size()) == fail_at) return false;
    samples.push_back({x, y, time, contact});
    return true;
  }
};

/// Slow and fast samples, momentum and reversals share one uninterrupted gesture.
void CheckPan() {
  input_sharing::ScrollGesture gesture;
  Pad pad;
  assert(!gesture.Push(0, 120, 1, pad));
  assert(!gesture.Push(120, 0, 2, pad));
  assert(!gesture.Push(0, 0, 3, pad));
  assert(pad.samples.empty());
  assert(gesture.Push(0, -1, 10, pad));
  assert(pad.samples.size() == 2);
  assert(pad.samples[0].y > pad.samples[1].y);
  assert(gesture.Push(0, -120, 18, pad));
  assert(gesture.Push(1, -3, 18, pad));
  assert(gesture.Push(-1, 124, 26, pad));
  assert(pad.samples.back().x == pad.samples.front().x);
  assert(pad.samples.back().y == pad.samples.front().y);
  for (size_t i = 1; i < pad.samples.size(); ++i) {
    assert(pad.samples[i].contact);
    assert(pad.samples[i].time > pad.samples[i - 1].time);
  }
  gesture.Tick(40, pad);
  assert(pad.samples.size() == 5);
  gesture.Tick(65, pad);
  assert(pad.samples.size() == 6 && pad.samples.back().contact);
  gesture.Tick(100, pad);
  assert(pad.samples.size() == 7 && !pad.samples.back().contact);
  gesture.Finish(pad);
  assert(pad.samples.size() == 7);
  assert(!gesture.Push(0, 120, 120, pad));
  assert(gesture.Push(0, 12, 200, pad));
  assert(pad.samples.back().time == 9);
  assert(gesture.Push(0, -7, 232, pad));
  assert(pad.samples.back().time > pad.samples[pad.samples.size() - 2].time);
  gesture.Finish(pad);
}

/// Recenter long pans within the virtual surface and release before a click.
void CheckBounds() {
  input_sharing::ScrollGesture gesture;
  Pad pad;
  for (int i = 0; i < 20; ++i) {
    assert(gesture.Push(4096, -4096, 10 + 8 * i, pad));
  }
  gesture.Finish(pad);
  assert(!pad.samples.back().contact);
  int ends = 0;
  for (const auto& sample : pad.samples) {
    if (!sample.contact) ++ends;
    assert(sample.x > 2000 && sample.x < input_sharing::ScrollGesture::extent - 2000);
    assert(sample.y > 0 && sample.y < input_sharing::ScrollGesture::extent);
  }
  assert(ends > 1);
  assert(!gesture.Push(0, -4097, 400, pad));
  assert(!gesture.Push(4097, 1, 401, pad));
  assert(gesture.Push(0, 4, 404, pad));
  assert(gesture.Push(0, 3, 600, pad));
  gesture.Finish(pad);
  assert(!pad.samples.back().contact);
}

/// Reject unsupported devices or broken frames and return to the wheel path.
void CheckFailures() {
  for (int failure : {0, 1, 2, 3}) {
    Pad pad;
    pad.fail_at = failure;
    input_sharing::ScrollGesture gesture;
    assert(gesture.Push(0, 3, 0, pad) == (failure >= 2));
    gesture.Tick(40, pad);
    gesture.Tick(90, pad);
    assert(!gesture.Push(0, 3, 140, pad));
  }
}
}  // namespace

/// Run each portable regression as a standalone executable.
int main() {
  CheckPan();
  CheckBounds();
  CheckFailures();
}
