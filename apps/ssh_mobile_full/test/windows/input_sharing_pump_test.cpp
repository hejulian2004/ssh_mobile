#include "../../windows/runner/input_sharing_pump.h"

#include <cassert>

int main() {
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
