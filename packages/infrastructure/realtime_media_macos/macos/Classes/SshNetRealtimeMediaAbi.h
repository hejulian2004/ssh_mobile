// C ABI structs matching native/network_core/include/ssh_net_sdk.h for same-runtime FFI calls.
#ifndef SSH_NET_REALTIME_MEDIA_ABI_H_
#define SSH_NET_REALTIME_MEDIA_ABI_H_

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SshNetRealtimeMediaFrameMetadata {
  uint64_t sequence;
  uint64_t timestamp;
  uint32_t width;
  uint32_t height;
  uint8_t keyframe;
} SshNetRealtimeMediaFrameMetadata;

typedef struct SshNetRealtimeMediaStats {
  uint64_t enqueued;
  uint64_t dequeued;
  uint64_t dropped;
  uint64_t keyframe_requests;
  uint64_t packets_sent;
  uint64_t packets_received;
  uint64_t packets_lost;
  uint64_t frames_recovered;
  uint64_t jitter_ms;
  uint64_t rtt_ms;
  uint32_t queue_depth;
  uint32_t queue_capacity;
} SshNetRealtimeMediaStats;

_Static_assert(sizeof(SshNetRealtimeMediaFrameMetadata) == 32,
               "SshNetRealtimeMediaFrameMetadata must remain 32 bytes.");
_Static_assert(sizeof(SshNetRealtimeMediaStats) == 88,
               "SshNetRealtimeMediaStats must remain 88 bytes.");

#ifdef __cplusplus
}
#endif

#endif  // SSH_NET_REALTIME_MEDIA_ABI_H_
