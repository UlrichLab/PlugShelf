#include "include/tracks.h"
#include "ring.h"
#include <errno.h>
#include <signal.h>
#include <string.h>

static Ring *_Atomic g_ring;

int tracks_open(void) {
    if (!atomic_load(&g_ring)) { Ring *r = ring_open(0), *none = NULL; if (r && !atomic_compare_exchange_strong(&g_ring, &none, r)) munmap(r, sizeof *r); }
    return atomic_load(&g_ring) != NULL;
}
int tracks_places(void) { return RING_PLACES; }
int tracks_at(int i, uint32_t *number, uint32_t *rate, uint64_t *written) {
    Ring *r = atomic_load(&g_ring);
    if (!r || i < 0 || i >= RING_PLACES) return 0;
    RingPlace *p = &r->place[i];
    uint32_t pid = atomic_load(&p->pid);
    if (!pid || (kill((pid_t)pid, 0) != 0 && errno == ESRCH)) return 0;       // Live was ended by force
    *number = atomic_load(&p->number); *rate = atomic_load(&p->rate); *written = atomic_load_explicit(&p->written, memory_order_acquire);
    return 1;
}
int tracks_read(int i, uint64_t from, float *out, int n) {
    Ring *r = atomic_load(&g_ring);
    if (!r || i < 0 || i >= RING_PLACES || n < 0 || n > (int)RING_FRAMES) return 0;
    RingPlace *p = &r->place[i];
    for (int k = 0; k < n;) {
        uint32_t at = (uint32_t)((from + (uint64_t)k) % RING_FRAMES), m = RING_FRAMES - at;
        if (m > (uint32_t)(n - k)) m = (uint32_t)(n - k);
        memcpy(out + 2 * k, p->sound + 2 * at, m * 2 * sizeof(float));
        k += (int)m;
    }
    atomic_thread_fence(memory_order_acquire);
    // a block may be on its way in right now: keep clear of it
    return atomic_load(&p->written) + 4096 <= from + RING_FRAMES;
}
