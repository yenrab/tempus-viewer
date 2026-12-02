/* The C layer between the Swift host and the Silica core (host-interface/v1.md section 2). Kept from the OI-13 and OI-27
   spikes, with viewer_host_stop and the result codes added. */
#ifndef VIEWER_HOST_H
#define VIEWER_HOST_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct viewer_host_result {
    int64_t tag;
    const uint8_t *text_ptr;   /* malloc'ed, freed by the Silica runtime; a null pointer with length 0 for none (2.13) */
    uint64_t text_len;
    int64_t error_code;
} viewer_host_result;

/* Called by Silica's FFI workers. */
viewer_host_result viewer_next_event(void);                          /* waits at most 250 ms; no text: no event */
viewer_host_result viewer_post(const uint8_t *text_ptr, uint64_t text_len); /* tag 0 taken, 1 no handler, 2 queue full */

/* The handler viewer_post calls, on the poster's thread. It must copy the message and return at once: 0 taken, 2 full. */
typedef int (*viewer_host_handler)(const uint8_t *, uint64_t);

/* Called by the Swift host. */
int64_t viewer_host_start_silica(void);                             /* runs Silica's main; returns when the core ends */
int viewer_host_push_event(const uint8_t *text_ptr, uint64_t text_len); /* 0, or 1 when the queue is full */
void viewer_host_set_handler(viewer_host_handler handler);
void viewer_host_stop(void);                                         /* pushes the quit event (section 8) */
uint64_t viewer_host_queue_length(void);                             /* events waiting, for tests */

#ifdef __cplusplus
}
#endif
#endif
