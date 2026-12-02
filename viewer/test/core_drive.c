/* A host with no window, for tests of the core (host-interface/v1.md 10.3). It starts the Silica core on a thread, reads
   events from stdin (one hex line each; a line "wait N" waits N ms; "quit" calls viewer_host_stop) and writes each command
   the core posts to stdout as one hex line. When the core ends it prints "exit <code>" and returns. */
#include "viewer_host.h"
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static pthread_mutex_t out_mu = PTHREAD_MUTEX_INITIALIZER;

static int on_command(const uint8_t *p, uint64_t n) {
    pthread_mutex_lock(&out_mu);
    for (uint64_t i = 0; i < n; i++) printf("%02x", p[i]);
    printf("\n");
    fflush(stdout);
    pthread_mutex_unlock(&out_mu);
    return 0;
}

static void *core_thread(void *arg) {
    (void)arg;
    int64_t code = viewer_host_start_silica();
    pthread_mutex_lock(&out_mu);
    printf("exit %lld\n", (long long)code);
    fflush(stdout);
    pthread_mutex_unlock(&out_mu);
    exit(0);
    return 0;
}

static int hexval(int c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    return -1;
}

int main(void) {
    viewer_host_set_handler(on_command);
    pthread_t t;
    pthread_create(&t, 0, core_thread, 0);
    static char line[4 * 1024 * 1024];
    static uint8_t buf[2 * 1024 * 1024];
    while (fgets(line, sizeof line, stdin)) {
        size_t len = strcspn(line, "\r\n");
        line[len] = 0;
        if (strncmp(line, "wait ", 5) == 0) { usleep((useconds_t)atoi(line + 5) * 1000); continue; }
        if (strcmp(line, "quit") == 0) { viewer_host_stop(); continue; }
        size_t n = 0;
        for (size_t i = 0; i + 1 < len; i += 2) buf[n++] = (uint8_t)(hexval(line[i]) * 16 + hexval(line[i + 1]));
        if (viewer_host_push_event(buf, n) != 0) fprintf(stderr, "queue full\n");
    }
    /* stdin ended without quit: give the core 5 s to stop on its own */
    sleep(5);
    printf("exit timeout\n");
    return 1;
}
