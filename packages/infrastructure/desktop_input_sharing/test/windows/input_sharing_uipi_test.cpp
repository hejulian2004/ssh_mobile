#include <cassert>

#include "../../windows/input_sharing_uipi.h"

int main() {
  using input_sharing::ElevatedForegroundNotifier;

  ElevatedForegroundNotifier notifier(60000);

  // Inactive session never notifies.
  assert(!notifier.Update(false, true, 1000));
  assert(!notifier.Update(false, false, 2000));

  // First rising edge while active notifies once.
  assert(!notifier.Update(true, false, 3000));
  assert(notifier.Update(true, true, 4000));

  // Staying on the elevated window does not repeat.
  assert(!notifier.Update(true, true, 5000));
  assert(!notifier.Update(true, true, 100000));

  // Leaving and re-entering within cooldown is suppressed.
  assert(!notifier.Update(true, false, 10000));
  assert(!notifier.Update(true, true, 20000));

  // Leaving and re-entering after cooldown notifies again.
  assert(!notifier.Update(true, false, 65000));
  assert(notifier.Update(true, true, 66000));

  // Session becoming inactive clears rising-edge latch.
  assert(!notifier.Update(false, true, 130000));
  assert(notifier.Update(true, true, 131000));

  // Reset clears cooldown history too.
  notifier.Reset();
  assert(notifier.Update(true, true, 132000));
  return 0;
}
