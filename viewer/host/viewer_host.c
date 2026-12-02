/* The C layer (host-interface/v1.md section 2). One FIFO queue of events from the host to Silica, bounded at
   EVENTS_MAX (HI-9); commands from Silica go straight to the host's handler, which keeps its own bounded queue. */
#include "viewer_host.h"
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>

/* Silica's entry is the assembler symbol `main` (no leading underscore), so it does not clash with the C `_main`. */
extern int64_t silica_entry(void) __asm__("main");

#define EVENTS_MAX 10000

typedef struct node { uint8_t *p; uint64_t n; struct node *next; } node;
static node *head, *tail;
static uint64_t count;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;
static viewer_host_handler handler;

void viewer_host_set_handler(viewer_host_handler h) { handler = h; }

int viewer_host_push_event(const uint8_t *p, uint64_t n) {
    node *e = malloc(sizeof *e);
    if (!e) return 1;
    e->p = malloc(n ? n : 1);
    if (!e->p) { free(e); return 1; }
    memcpy(e->p, p, n); e->n = n; e->next = 0;
    pthread_mutex_lock(&mu);
    if (count >= EVENTS_MAX) { pthread_mutex_unlock(&mu); free(e->p); free(e); return 1; }
    if (tail) tail->next = e; else head = e;
    tail = e;
    count++;
    pthread_cond_signal(&cv);
    pthread_mutex_unlock(&mu);
    return 0;
}

uint64_t viewer_host_queue_length(void) {
    pthread_mutex_lock(&mu);
    uint64_t n = count;
    pthread_mutex_unlock(&mu);
    return n;
}

/* Waits at most 250 ms, so the poller comes back to its mailbox regularly (OI-27: it must see a kick after a restart). */
viewer_host_result viewer_next_event(void) {
    viewer_host_result r = {0, 0, 0, 0};
    struct timeval now; gettimeofday(&now, 0);
    struct timespec until = { now.tv_sec, (long)now.tv_usec * 1000 + 250000000L };
    if (until.tv_nsec >= 1000000000L) { until.tv_sec += 1; until.tv_nsec -= 1000000000L; }
    pthread_mutex_lock(&mu);
    while (!head) { if (pthread_cond_timedwait(&cv, &mu, &until) != 0) break; }
    node *e = head;
    if (e) { head = e->next; if (!head) tail = 0; count--; }
    pthread_mutex_unlock(&mu);
    if (!e) return r;
    r.text_ptr = e->p; r.text_len = e->n;   /* the Silica runtime takes this buffer and frees it (2.13) */
    free(e);
    return r;
}

viewer_host_result viewer_post(const uint8_t *p, uint64_t n) {
    viewer_host_result r = {0, 0, 0, 0};
    if (!handler) { r.tag = 1; r.error_code = 1; return r; }
    int rc = handler(p, n);
    if (rc != 0) { r.tag = 2; r.error_code = 2; }
    return r;
}

/* {quit, #{}} */
static const uint8_t quit_event[] = {131, 104, 2, 119, 4, 'q', 'u', 'i', 't', 116, 0, 0, 0, 0};

void viewer_host_stop(void) {
    /* the queue may be full; the quit must still arrive, so it is retried briefly */
    for (int i = 0; i < 200 && viewer_host_push_event(quit_event, sizeof quit_event) != 0; i++) {
        struct timespec t = {0, 10000000L};
        nanosleep(&t, 0);
    }
}

int64_t viewer_host_start_silica(void) { return silica_entry(); }
