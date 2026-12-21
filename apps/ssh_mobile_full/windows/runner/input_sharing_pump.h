#ifndef RUNNER_INPUT_SHARING_PUMP_H_
#define RUNNER_INPUT_SHARING_PUMP_H_

namespace input_sharing {

constexpr bool UsesRawMotion(int phase) { return phase == 4 || phase == 5; }

// A full batch must check the timer, then resume without waiting for a
// *new* message. The queue may already contain more input.
template <typename DispatchOne>
bool DispatchBatch(DispatchOne next) {
  for (int i = 0; i < 16; ++i) {
    if (!next()) return false;
  }
  return true;
}

}  // namespace input_sharing

#endif
