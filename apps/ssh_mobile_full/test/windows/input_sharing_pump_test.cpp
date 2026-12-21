#include "../../windows/runner/input_sharing_pump.h"

#include <cassert>

int main() {
  // A lost timer wake must not leave a ready queue waiting indefinitely.
  // A normal message wake must not schedule an extra pump.
  using namespace std::chrono_literals;
  const auto start = std::chrono::steady_clock::time_point{};
  for (const int hz : {125, 250, 500, 1000}) {
    input_sharing::PumpDeadline deadline(hz);
    deadline.Arm(start, true);
    assert(deadline.Remaining(start) == 8);
    assert(deadline.Remaining(start + 7500us) == 1);
    assert(deadline.Remaining(start + 8ms) == 0);
    assert(deadline.Remaining(start + 210ms) == 0);
    deadline.Arm(start + 210ms, false);
    assert(deadline.Remaining(start + 210ms) == 1000u / hz);
    assert(deadline.Remaining(start + 218ms) == 0);
  }

  // Windows stamps are 32-bit uptime milliseconds. A wrap is not a stall.
  input_sharing::DispatchTiming timing;
  timing.Hook(0xfffffff8u, 0xfffffffeu);
  timing.Hook(0, 3);
  timing.Raw(0xfffffff8u, 5);
  timing.Capture(21);
  timing.Capture(1);
  auto stats = timing.Take();
  assert(stats[0] == 2 && stats[1] == 8);
  assert(stats[2] == 13 && stats[3] == 6 && stats[4] == 21);

  // Retain inter-event deltas over a report boundary, never over a handoff.
  timing.Hook(124, 125);
  timing.Hook(300, 301);
  timing.Raw(500, 499);
  stats = timing.Take();
  assert(stats[0] == 2 && stats[1] == 124 && stats[2] == 0);
  timing.Reset();
  timing.Hook(330, 330);
  stats = timing.Take();
  assert(stats[0] == 1 && stats[1] == 0 && stats[3] == 0 && stats[4] == 0);

  // A continuously ready queue must yield to the timer without waiting for
  // new messages or discarding the remainder of the burst.
  int pending = 8192;
  int checks = 0;
  for (;;) {
    const int before = pending;
    const bool busy = input_sharing::DispatchBatch([&] {
      if (pending == 0) return false;
      --pending;
      return true;
    });
    assert(before - pending <= 16);
    if (!busy) break;
    assert(pending < before);
    ++checks;
  }
  assert(pending == 0 && checks >= 512);

  // A quit or empty queue ends the batch immediately.
  int calls = 0;
  const bool busy = input_sharing::DispatchBatch([&] { return ++calls != 3; });
  assert(!busy && calls == 3);

  // Only raw input supplies motion during crossing and remote control.
  for (int phase = -2; phase <= 7; ++phase) {
    assert(input_sharing::UsesRawMotion(phase) == (phase == 4 || phase == 5));
  }
}
