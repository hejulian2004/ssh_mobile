// Cross-platform C++17 synthetic unit tests for Windows standalone display
// window aspect-ratio geometry and WM_CLOSE deduplication/teardown safety.
#include "../../windows/windows_standalone_window_logic.h"

#include <chrono>
#include <cstdlib>
#include <iostream>
#include <thread>

using realtime_media_windows::AspectFitRect;
using realtime_media_windows::ComputeAspectFitRect;
using realtime_media_windows::StandaloneWindowCloseGate;
using realtime_media_windows::StandaloneWindowIdentity;
using realtime_media_windows::StandaloneWindowStartupCoordinator;

namespace {

void Check(bool condition, const char* message) {
  if (!condition) {
    std::cerr << "FAIL: " << message << "\n";
    std::exit(1);
  }
}

void TestAspectFitRect() {
  // Exact match 16:9 -> 16:9
  const auto exact = ComputeAspectFitRect(1280, 720, 2560, 1440);
  Check(exact.x == 0 && exact.y == 0 && exact.width == 1280 &&
            exact.height == 720,
        "2K 16:9 fits 1280x720 with zero bars");

  // Ultrawide client -> centered pillarbox
  const auto pillar = ComputeAspectFitRect(2560, 1000, 1600, 1000);
  Check(pillar.width == 1600 && pillar.height == 1000 && pillar.x == 480 &&
            pillar.y == 0,
        "16:10 frame in ultrawide client is horizontally centered");

  // Tall/portrait client -> centered letterbox
  const auto letter = ComputeAspectFitRect(1000, 1200, 2000, 1000);
  Check(letter.width == 1000 && letter.height == 500 && letter.x == 0 &&
            letter.y == 350,
        "2:1 frame in tall client is vertically centered");

  // Portrait window inside landscape client
  const auto portrait = ComputeAspectFitRect(1280, 720, 900, 1440);
  Check(portrait.width == 450 && portrait.height == 720 && portrait.x == 415 &&
            portrait.y == 0,
        "Portrait frame preserves aspect ratio in landscape window");

  // Minimized or invalid dimensions -> empty
  Check(ComputeAspectFitRect(0, 0, 1920, 1080).empty(),
        "Minimized window returns empty rect");
  Check(ComputeAspectFitRect(1280, 0, 1920, 1080).empty(),
        "Zero height returns empty rect");
  Check(ComputeAspectFitRect(1280, 720, 0, 1080).empty(),
        "Zero frame width returns empty rect");
  Check(ComputeAspectFitRect(-10, 720, 1920, 1080).empty(),
        "Negative client width returns empty rect");

  // Extreme large values must not overflow 32-bit multiplication.
  const auto huge = ComputeAspectFitRect(100000, 50000, 100000, 100000);
  Check(huge.width == 50000 && huge.height == 50000 && huge.x == 25000 &&
            huge.y == 0,
        "Large dimensions compute without 32-bit overflow");
}

void TestCloseGate() {
  StandaloneWindowCloseGate gate;
  StandaloneWindowIdentity emitted{};

  // Unbound gate never emits.
  Check(!gate.TryEmitClose(&emitted), "Unbound gate rejects WM_CLOSE");

  // Bind valid session identity -> emits exactly once.
  StandaloneWindowIdentity id1{101, "op-1", "rt-1", 5};
  gate.Bind(id1);
  Check(gate.TryEmitClose(&emitted), "First WM_CLOSE emits bound identity");
  Check(emitted.owner_id == 101 && emitted.operation_id == "op-1" &&
            emitted.realtime_id == "rt-1" && emitted.generation == 5,
        "Emitted identity matches bound owner/operation/realtime/generation");

  // Duplicate WM_CLOSE is deduplicated.
  Check(!gate.TryEmitClose(&emitted), "Duplicate WM_CLOSE is suppressed");

  // Programmatic teardown (Clear) before WM_CLOSE suppresses close notification.
  StandaloneWindowIdentity id2{202, "op-2", "rt-2", 6};
  gate.Bind(id2);
  gate.Clear();
  Check(!gate.TryEmitClose(&emitted),
        "WM_CLOSE after programmatic Clear is suppressed");

  // Re-binding a new generation allows a fresh close notification.
  StandaloneWindowIdentity id3{303, "op-3", "rt-3", 7};
  gate.Bind(id3);
  Check(gate.TryEmitClose(&emitted), "New generation binding emits once");
  Check(emitted.owner_id == 303 && emitted.generation == 7,
        "New generation identity matches");
}

void TestStartupCoordinatorTimeoutAndCancel() {
  // 1. Timeout cancels startup; late UI thread Complete(true) is rejected.
  StandaloneWindowStartupCoordinator timeout_coord;
  const bool ready_on_timeout =
      timeout_coord.WaitForReady(std::chrono::milliseconds(15));
  Check(!ready_on_timeout, "WaitForReady must return false on timeout");
  Check(timeout_coord.IsCancelled(), "Timeout must mark startup cancelled");
  Check(!timeout_coord.Complete(true),
        "Late UI thread Complete(true) after timeout must return false");

  // 2. Explicit Cancel() wakes waiter immediately and rejects late Complete.
  StandaloneWindowStartupCoordinator cancel_coord;
  std::thread canceller([&cancel_coord] {
    std::this_thread::sleep_for(std::chrono::milliseconds(10));
    cancel_coord.Cancel();
  });
  Check(!cancel_coord.WaitForReady(std::chrono::milliseconds(500)),
        "Cancel() wakes WaitForReady with false");
  canceller.join();
  Check(!cancel_coord.Complete(true),
        "Complete(true) after Cancel() must return false");

  // 3. Normal startup completes before timeout and is accepted.
  StandaloneWindowStartupCoordinator ok_coord;
  bool ui_accepted = false;
  std::thread ui([&ok_coord, &ui_accepted] {
    std::this_thread::sleep_for(std::chrono::milliseconds(5));
    ui_accepted = ok_coord.Complete(true);
  });
  Check(ok_coord.WaitForReady(std::chrono::milliseconds(500)),
        "Normal Complete(true) wakes WaitForReady with true");
  ui.join();
  Check(ui_accepted, "Normal UI thread Complete(true) is accepted");
}

}  // namespace

int main() {
  TestAspectFitRect();
  TestCloseGate();
  TestStartupCoordinatorTimeoutAndCancel();
  std::cout << "PASS: All Windows standalone window C++17 logic tests passed.\n";
  return 0;
}
