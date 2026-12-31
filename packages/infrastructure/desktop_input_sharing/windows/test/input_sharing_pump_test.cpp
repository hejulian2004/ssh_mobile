// Checks desktop handoff, cursor parking and scheduling without a live desktop.
#include "../../windows/runner/input_sharing_pump.h"

#include <cassert>
#include <future>
#include <thread>

/// A visible pointer over another window needs repair even inside the popup rect.
static void CheckCursorHandoff() {
  using input_sharing::CursorAction;
  using input_sharing::CursorParking;
  using input_sharing::ParkCandidatePoint;
  using input_sharing::ParkCoordinate;
  assert(ParkCoordinate(0, 0, 1920) == 32);
  assert(ParkCoordinate(1919, 0, 1920) == 1887);
  assert(ParkCoordinate(1079, 0, 1040) == 1007);
  assert(ParkCoordinate(-1920, -1920, 0) == -1888);
  assert(ParkCoordinate(-1, -1920, 0) == -33);
  assert(ParkCoordinate(500, 0, 1080) == 500);
  assert(ParkCoordinate(90, 80, 100) == 90);
  // Crossing down across the taskbar tries near-edge first, then work-area center
  // and upper safe corners on repair so taskbar/overlays cannot keep it visible.
  assert((ParkCandidatePoint(960, 1079, 0, 0, 1920, 1040, 0) == std::array<int, 2>{960, 1007}));
  assert((ParkCandidatePoint(960, 1079, 0, 0, 1920, 1040, 1) == std::array<int, 2>{960, 520}));
  assert((ParkCandidatePoint(960, 1079, 0, 0, 1920, 1040, 2) == std::array<int, 2>{32, 32}));
  assert((ParkCandidatePoint(960, 1079, 0, 0, 1920, 1040, 3) == std::array<int, 2>{1887, 32}));
  CursorParking parking;
  int reads = 0;
  bool hidden = false;
  // Simulate the OS taking the cursor back while the same peer still owns focus.
  const auto check = [&] { ++reads; return hidden; };
  assert(parking.Update(4, 1, check) == CursorAction::None);
  assert(parking.Update(5, 2, check) == CursorAction::Park);
  assert(parking.active());
  assert(parking.repair_attempts() == 0);
  for (int i = 3; i < 102; ++i) {
    assert(parking.Update(5, i, check) == CursorAction::None);
  }
  assert(reads == 0);
  assert(parking.Update(5, 102, check) == CursorAction::Repair);
  assert(parking.repair_attempts() == 1);
  hidden = true;
  assert(parking.Update(5, 202, check) == CursorAction::None);
  assert(reads == 2);
  for (int phase : {6, 3, 7, 1, -2, -1}) {
    assert(parking.Update(phase, 203, check) == CursorAction::Restore);
    assert(!parking.active());
    assert(parking.repair_attempts() == 0);
    assert(parking.Update(phase, 204, check) == CursorAction::None);
    assert(parking.Update(5, 205, check) == CursorAction::Park);
  }
  assert(reads == 2);
}

/// Exercise the portable Windows input contracts under both Clang and MSVC.
int main() {
  // Only consume the release if the physical down had been swallowed.
  input_sharing::DragPress press;
  assert(!press.Release() && !press.Held());
  assert(!press.Claim());
  press.Suppress();
  assert(press.Release() && !press.Claim());
  press.Suppress();
  assert(press.Held() && press.Claim());
  assert(press.Complete(true));
  assert(!press.Release());
  // An up racing SendInput is suppressed and MUST be balanced on the pump.
  press.Suppress();
  assert(press.Claim() && press.Release());
  assert(!press.Complete(true));
  press.Suppress();
  assert(press.Claim() && press.Complete(false));
  assert(press.Release());
  CheckCursorHandoff();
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

  // A pump stall should not hold the mouse worker or erase short bursts.
  input_sharing::MotionBucket outgoing;
  outgoing.Pump(start, 5);
  outgoing.Move(start, 5);
  outgoing.Move(start + 25ms, 5);
  outgoing.Pump(start + 205ms, 5);
  outgoing.Pump(start + 300ms, 8);
  outgoing.Move(start + 305ms, 8);
  outgoing.Pump(start + 309ms, 8);
  outgoing.timing.Hook(500, 504);
  outgoing.timing.Raw(505, 510);
  outgoing.timing.Capture(8);
  outgoing.Measure(input_sharing::Stage::Status, start, start + 10ms);
  outgoing.Measure(input_sharing::Stage::Report, start, start + 5ms);
  outgoing.Measure(input_sharing::Stage::Desktop, start, start + 23ms);
  outgoing.Measure(input_sharing::Stage::Dispatch, start, start + 44ms);
  outgoing.Measure(input_sharing::Stage::Action, start, start + 9ms);
  const std::array<int32_t, 15> expected = {3, 25, 1, 205, 214, 1, 0, 5, 4, 8, 10, 5, 23, 44, 9};
  assert(outgoing.Take() == expected);
  const std::array<int32_t, 15> empty{};
  assert(outgoing.Take() == empty);

  // Pause the pump while a separate writer reports a burst. Draining
  // counters must not discard any samples or block on a pump tick.
  std::promise<void> started;
  std::promise<void> resume;
  auto gate = resume.get_future();
  std::thread pump([&] {
    outgoing.Pump(start, 9);
    started.set_value();
    gate.wait();
    outgoing.Pump(start + 208ms, 9);
  });
  started.get_future().wait();
  std::thread mouse([&] {
    for (int i = 0; i < 208; ++i) {
      outgoing.Move(start + i * 1ms, 9);
      outgoing.timing.Hook(400 + i, 401 + i, 9);
      outgoing.Measure(input_sharing::Stage::Status, start, start + 2ms);
    }
  });
  mouse.join();
  const auto burst = outgoing.Take();
  assert(burst[0] == 208 && burst[1] == 1 && burst[3] == 0);
  assert(burst[5] == 208 && burst[6] == 1 && burst[10] == 2);
  resume.set_value();
  pump.join();
  assert(outgoing.Take()[3] == 208);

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
