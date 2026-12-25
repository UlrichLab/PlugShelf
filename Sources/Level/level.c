// PlugShelf Level – two small VST3 effects that keep a rack as loud as what goes into it.
// "PlugShelf Level In" sits before the first effect and measures. "PlugShelf Level Out" sits behind the last one,
// measures too and turns the difference back. Both live in the same process, so they share a table.
// Built with -DTRACK it is another plugin, “PlugShelf Track”: the sound goes through untouched, and a copy goes to the app's analyzer.
// Written against the published VST3 ABI (C++ vtables, non-COM UID byte order), like Sources/CPlugHost.

#include <errno.h>
#include <math.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

typedef int32_t tresult;
enum { kResultOk = 0, kResultFalse = 1, kInvalidArgument = 2, kNotImplemented = 3, kNoInterface = -1 };
#define UIDB(x) (uint8_t)(((uint32_t)(x)) >> 24), (uint8_t)(((uint32_t)(x)) >> 16), (uint8_t)(((uint32_t)(x)) >> 8), (uint8_t)(x)
#define UID(a, b, c, d) { UIDB(a), UIDB(b), UIDB(c), UIDB(d) }
static const uint8_t IID_FUnknown[16] = UID(0x00000000, 0x00000000, 0xC0000000, 0x00000046);
static const uint8_t IID_IPluginBase[16] = UID(0x22888DDB, 0x156E45AE, 0x8358B348, 0x08190625);
static const uint8_t IID_IComponent[16] = UID(0xE831FF31, 0xF2D54301, 0x928EBBEE, 0x25697802);
static const uint8_t IID_IEditController[16] = UID(0xDCD7BBE3, 0x7742448D, 0xA874AACC, 0x979C759E);
static const uint8_t IID_IAudioProcessor[16] = UID(0x42043F99, 0xB7DA453C, 0xA569E79D, 0x9AAEC33D);
static const uint8_t IID_IPluginFactory[16] = UID(0x7A4D811C, 0x52114A1F, 0xAED9D2EE, 0x0B43BF9F);
static const uint8_t IID_IPluginFactory2[16] = UID(0x0007B650, 0xF24B4C0B, 0xA464EDB9, 0xF00B2ABB);
// The two classes. Never change these: racks name the plugins by them.
static const uint8_t CID_IN[16] = UID(0x504C5547, 0x53484C46, 0x4C45564C, 0x00000001);
static const uint8_t CID_OUT[16] = UID(0x504C5547, 0x53484C46, 0x4C45564C, 0x00000002);
#ifdef TRACK
#include "../CTracks/ring.h"
static const uint8_t CID_TRACK[16] = UID(0x504C5547, 0x53484C46, 0x54524143, 0x00000001);
#define MAX_NUMBER 9999.0
#endif

static int same(const void *a, const uint8_t *b) { return memcmp(a, b, 16) == 0; }
#define VT(o) (*(void ***)(o))

enum { P_ON = 1, P_TRIM = 2, P_LINK = 3 };
#define TRIM_RANGE 12.0
#define MAX_UP 18.0f
#define MAX_DOWN -48.0f
#define MAX_LINK 16777215.0

/* ------------------------------------------------------------- what In tells Out */

#define SLOTS 1024
typedef struct {
    _Atomic uint32_t used;        // 0 free
    _Atomic uint32_t link;        // the rack's number, the same in both halves
    _Atomic uint32_t turn;        // odd while the two below are being written
    _Atomic uint64_t count;       // samples measured so far
    _Atomic double sum;           // and their weighted energy
} Slot;
static Slot g_slots[SLOTS];

// Copies of a rack carry the same number. A track is worked off front to back on one thread, so the last In
// with the right number seen by this thread is the one that belongs to this Out.
#define SEEN 8
static _Thread_local struct { uint32_t link; int slot; } t_seen[SEEN];
static _Thread_local unsigned t_at;

static int slot_take(void) {
    for (int i = 0; i < SLOTS; i++) {
        uint32_t z = 0;
        if (atomic_compare_exchange_strong(&g_slots[i].used, &z, 1)) {
            atomic_store(&g_slots[i].link, 0); atomic_store(&g_slots[i].turn, 0);
            atomic_store(&g_slots[i].count, 0); atomic_store(&g_slots[i].sum, 0);
            return i;
        }
    }
    return -1;
}

/* ------------------------------------------------------------- loudness (ITU-R BS.1770 weighting) */

typedef struct { double b0, b1, b2, a1, a2; } Biquad;
typedef struct { Biquad s1, s2; double z[2][4]; int ready; } Meter;

static void meter_setup(Meter *m, double rate) {
    memset(m, 0, sizeof *m);
    double f0 = 1681.974450955533, G = 3.999843853973347, Q = 0.7071752369554196;
    double K = tan(M_PI * f0 / rate), Vh = pow(10, G / 20), Vb = pow(Vh, 0.4996667741545416), a0 = 1 + K / Q + K * K;
    m->s1 = (Biquad){ (Vh + Vb * K / Q + K * K) / a0, 2 * (K * K - Vh) / a0, (Vh - Vb * K / Q + K * K) / a0, 2 * (K * K - 1) / a0, (1 - K / Q + K * K) / a0 };
    f0 = 38.13547087602444; Q = 0.5003270373238773; K = tan(M_PI * f0 / rate); a0 = 1 + K / Q + K * K;
    m->s2 = (Biquad){ 1, -2, 1, 2 * (K * K - 1) / a0, (1 - K / Q + K * K) / a0 };
    m->ready = 1;
}
static inline double run(const Biquad *q, double *z, double x) {
    double y = q->b0 * x + z[0];
    z[0] = q->b1 * x - q->a1 * y + z[1];
    z[1] = q->b2 * x - q->a2 * y;
    return y;
}
/* The weighted energy of a block, summed up. */
static double meter_block(Meter *m, const float *l, const float *r, int n) {
    double sum = 0;
    for (int i = 0; i < n; i++) {
        double x = isfinite(l[i]) ? l[i] : 0, y = isfinite(r[i]) ? r[i] : 0;
        double a = run(&m->s2, m->z[0] + 2, run(&m->s1, m->z[0], x)), b = run(&m->s2, m->z[1] + 2, run(&m->s1, m->z[1], y));
        sum += a * a + b * b;
    }
    for (int c = 0; c < 2; c++) for (int k = 0; k < 4; k++) if (fabs(m->z[c][k]) < 1e-20 || !isfinite(m->z[c][k])) m->z[c][k] = 0;
    return isfinite(sum) ? sum : 0;
}

/* ------------------------------------------------------------- the effect */

typedef struct {
    void **vComp, **vProc, **vCtrl;          // the three faces; each starts with its vtable
    _Atomic int refs;
    int out;                                 // 0 = In, 1 = Out
    int channels;
    double rate;
    _Atomic float on, trim, gain;            // on 0/1, trim and gain in dB
    _Atomic uint32_t link;
    Meter m;
    int slot;                                // In: its place in the table
    int bound, streak; int cand;             // Out: the In it listens to
    uint64_t seenCount; double seenSum;      // Out: how far it has read the In
    double inE, outE, heard;                 // Out: running energies, and the seconds heard so far
    double now;                              // Out: the gain in use, as a factor
    float peak;                              // Out: highest level lately, before the gain
#ifdef TRACK
    _Atomic uint32_t number;                 // which track; the script in Live reads it
    RingPlace *place;
#endif
} Level;

#define FROM_PROC(p) ((Level *)((char *)(p) - offsetof(Level, vProc)))
#define FROM_CTRL(p) ((Level *)((char *)(p) - offsetof(Level, vCtrl)))
#include <stddef.h>

static tresult lv_qi(Level *l, const uint8_t *iid, void **o) {
    if (!o) return kInvalidArgument;
    if (same(iid, IID_FUnknown) || same(iid, IID_IPluginBase) || same(iid, IID_IComponent)) *o = &l->vComp;
    else if (same(iid, IID_IAudioProcessor)) *o = &l->vProc;
    else if (same(iid, IID_IEditController)) *o = &l->vCtrl;
    else { *o = NULL; return kNoInterface; }
    atomic_fetch_add(&l->refs, 1);
    return kResultOk;
}
static uint32_t lv_release(Level *l) {
    int n = atomic_fetch_sub(&l->refs, 1) - 1;
    if (n > 0) return (uint32_t)n;
    if (l->slot >= 0) atomic_store(&g_slots[l->slot].used, 0);
#ifdef TRACK
    if (l->place) atomic_store(&l->place->pid, 0);
#endif
    free(l);
    return 0;
}
static tresult c_qi(void *s, const uint8_t *i, void **o) { return lv_qi((Level *)s, i, o); }
static tresult p_qi(void *s, const uint8_t *i, void **o) { return lv_qi(FROM_PROC(s), i, o); }
static tresult e_qi(void *s, const uint8_t *i, void **o) { return lv_qi(FROM_CTRL(s), i, o); }
static uint32_t c_add(void *s) { return (uint32_t)atomic_fetch_add(&((Level *)s)->refs, 1) + 1; }
static uint32_t p_add(void *s) { return (uint32_t)atomic_fetch_add(&FROM_PROC(s)->refs, 1) + 1; }
static uint32_t e_add(void *s) { return (uint32_t)atomic_fetch_add(&FROM_CTRL(s)->refs, 1) + 1; }
static uint32_t c_rel(void *s) { return lv_release((Level *)s); }
static uint32_t p_rel(void *s) { return lv_release(FROM_PROC(s)); }
static uint32_t e_rel(void *s) { return lv_release(FROM_CTRL(s)); }

static tresult ok1(void *s, void *a) { (void)s; (void)a; return kResultOk; }
static tresult ok0(void *s) { (void)s; return kResultOk; }

static void put16(uint16_t *d, const char *s) { int i = 0; for (; s[i] && i < 127; i++) d[i] = (uint16_t)(unsigned char)s[i]; d[i] = 0; }

/* IComponent */
typedef struct { int32_t mediaType, direction, channelCount; uint16_t name[128]; int32_t busType; uint32_t flags; } BusInfo;
static tresult c_ctrlId(void *s, uint8_t *cid) { (void)s; (void)cid; return kNotImplemented; }   // one object is both halves
static tresult c_ioMode(void *s, int32_t m) { (void)s; (void)m; return kNotImplemented; }
static int32_t c_busCount(void *s, int32_t media, int32_t dir) { (void)s; (void)dir; return media == 0 ? 1 : 0; }
static tresult c_busInfo(void *s, int32_t media, int32_t dir, int32_t i, BusInfo *b) {
    if (media != 0 || i != 0 || !b) return kInvalidArgument;
    memset(b, 0, sizeof *b);
    b->direction = dir; b->channelCount = ((Level *)s)->channels; b->flags = 1;
    put16(b->name, dir ? "Output" : "Input");
    return kResultOk;
}
static tresult c_routing(void *s, void *a, void *b) { (void)s; (void)a; (void)b; return kNotImplemented; }
static tresult c_bus(void *s, int32_t m, int32_t d, int32_t i, uint8_t on) { (void)s; (void)d; (void)on; return m == 0 && i == 0 ? kResultOk : kInvalidArgument; }
static tresult c_active(void *s, uint8_t on) { (void)s; (void)on; return kResultOk; }

#ifdef TRACK
/* ------------------------------------------------------------- PlugShelf Track */

static Ring *g_ring;
static pthread_once_t g_once = PTHREAD_ONCE_INIT;
static void ring_begin(void) { g_ring = ring_open(1); }
static void number_set(Level *l, uint32_t n) { atomic_store(&l->number, n); if (l->place) atomic_store(&l->place->number, n); }
/* A place to write to. Those of a Live that was ended by force are taken over. */
static void place_take(Level *l) {
    pthread_once(&g_once, ring_begin);
    for (int i = 0; g_ring && i < RING_PLACES; i++) {
        RingPlace *p = &g_ring->place[i];
        uint32_t pid = atomic_load(&p->pid);
        if (pid && (pid == (uint32_t)getpid() || kill((pid_t)pid, 0) == 0 || errno != ESRCH)) continue;
        if (!atomic_compare_exchange_strong(&p->pid, &pid, (uint32_t)getpid())) continue;
        memset(p->sound, 0, sizeof p->sound);                        // and all of it is in memory before sound comes
        atomic_store(&p->rate, 0); atomic_store(&p->number, 0); atomic_store(&p->written, 0);
        l->place = p;
        return;
    }
}
static void place_write(Level *l, const float *a, const float *b, int n) {
    RingPlace *p = l->place;
    if (!p) return;
    uint64_t w = atomic_load_explicit(&p->written, memory_order_relaxed);
    for (int i = 0; i < n; i++) { uint32_t k = (uint32_t)((w + (uint64_t)i) % RING_FRAMES); p->sound[2 * k] = a[i]; p->sound[2 * k + 1] = b[i]; }
    atomic_store_explicit(&p->written, w + (uint64_t)n, memory_order_release);
}
typedef struct { char tag[4]; uint32_t version, number; } TrackState;
static tresult c_setState(void *s, void *stream) {
    TrackState st; int32_t got = 0;
    if (!stream) return kInvalidArgument;
    ((tresult (*)(void *, void *, int32_t, int32_t *))VT(stream)[3])(stream, &st, sizeof st, &got);
    if (got != (int32_t)sizeof st || memcmp(st.tag, "PSTR", 4) != 0 || st.number > MAX_NUMBER) return kResultFalse;
    number_set((Level *)s, st.number);
    return kResultOk;
}
static tresult c_getState(void *s, void *stream) {
    if (!stream) return kInvalidArgument;
    TrackState st = { { 'P', 'S', 'T', 'R' }, 1, atomic_load(&((Level *)s)->number) };
    int32_t put = 0;
    return ((tresult (*)(void *, void *, int32_t, int32_t *))VT(stream)[4])(stream, &st, sizeof st, &put);
}
#else
typedef struct { char tag[4]; uint32_t version, link; float on, trim, gain; } State;
static tresult c_setState(void *s, void *stream) {
    Level *l = (Level *)s;
    State st; int32_t got = 0;
    if (!stream) return kInvalidArgument;
    ((tresult (*)(void *, void *, int32_t, int32_t *))VT(stream)[3])(stream, &st, sizeof st, &got);
    if (got != (int32_t)sizeof st || memcmp(st.tag, "PSLV", 4) != 0) return kResultFalse;
    atomic_store(&l->link, st.link);
    if (l->slot >= 0) atomic_store(&g_slots[l->slot].link, st.link);
    atomic_store(&l->on, st.on >= 0.5f ? 1.f : 0.f);
    if (isfinite(st.trim)) atomic_store(&l->trim, fminf(TRIM_RANGE, fmaxf(-TRIM_RANGE, st.trim)));
    if (isfinite(st.gain)) atomic_store(&l->gain, fminf(MAX_UP, fmaxf(MAX_DOWN, st.gain)));
    return kResultOk;
}
static tresult c_getState(void *s, void *stream) {
    Level *l = (Level *)s;
    if (!stream) return kInvalidArgument;
    State st = { { 'P', 'S', 'L', 'V' }, 1, atomic_load(&l->link), atomic_load(&l->on), atomic_load(&l->trim), atomic_load(&l->gain) };
    int32_t put = 0;
    return ((tresult (*)(void *, void *, int32_t, int32_t *))VT(stream)[4])(stream, &st, sizeof st, &put);
}
#endif

/* IAudioProcessor */
typedef struct { int32_t channels; uint64_t silence; float **buf; } Bus;
typedef struct { int32_t mode, size, n, nIn, nOut; Bus *in, *out; void *pin, *pout, *ein, *eout, *ctx; } ProcessData;
typedef struct { int32_t mode, size, max; double rate; } Setup;

static tresult p_setArr(void *s, uint64_t *in, int32_t nIn, uint64_t *out, int32_t nOut) {
    if (nIn != 1 || nOut != 1 || in[0] != out[0]) return kResultFalse;
    int c = __builtin_popcountll(in[0]);
    if (c != 1 && c != 2) return kResultFalse;
    FROM_PROC(s)->channels = c;
    return kResultOk;
}
static tresult p_getArr(void *s, int32_t dir, int32_t i, uint64_t *arr) {
    (void)dir;
    if (i != 0 || !arr) return kInvalidArgument;
    *arr = FROM_PROC(s)->channels == 1 ? 1ull << 19 : 3;      // mono, or left and right
    return kResultOk;
}
static tresult p_can(void *s, int32_t size) { (void)s; return size == 0 ? kResultOk : kResultFalse; }
static uint32_t p_zero(void *s) { (void)s; return 0; }
static tresult p_setup(void *s, Setup *u) {
    Level *l = FROM_PROC(s);
    if (!u || u->size != 0 || !(u->rate > 1000)) return kResultFalse;
    l->rate = u->rate;
#ifdef TRACK
    if (l->place) atomic_store(&l->place->rate, (uint32_t)lrint(u->rate));
#endif
    meter_setup(&l->m, u->rate);
    // the gain found so far stays: playing from the start again sounds the same
    l->now = pow(10, (atomic_load(&l->on) >= .5f ? atomic_load(&l->gain) + atomic_load(&l->trim) : 0) / 20);
    return kResultOk;
}
static tresult p_processing(void *s, uint8_t on) { (void)s; (void)on; return kResultOk; }

static void set_param(Level *l, uint32_t id, double v) {
    if (!isfinite(v)) return;
    v = fmin(1, fmax(0, v));
#ifdef TRACK
    if (id == P_ON) number_set(l, (uint32_t)lrint(v * MAX_NUMBER));
    return;
#endif
    if (id == P_ON) atomic_store(&l->on, v >= .5 ? 1.f : 0.f);
    else if (id == P_TRIM) atomic_store(&l->trim, (float)((v * 2 - 1) * TRIM_RANGE));
    else if (id == P_LINK) {
        uint32_t n = (uint32_t)lrint(v * MAX_LINK);
        atomic_store(&l->link, n);
        if (l->slot >= 0) atomic_store(&g_slots[l->slot].link, n);
    }
}

/* ------------------------------------------------------------- the control */

// As loud as the input, all the time: what came in and what goes out are compared for every block, before the block goes
// out, over about the last 0.4 seconds (the "momentary" loudness of a meter). Shorter, and the gain would pump with a beat.
#define WINDOW 0.2            // time constant; as long as a 0.4 s window
#define T_DOWN 0.01
#define T_UP 0.03

static void follow(Level *l, double e, int n) {
    if (l->bound < 0) return;
    Slot *t = &g_slots[l->bound];
    uint64_t count = 0; double sum = 0; uint32_t a, b; int tries = 0;
    do { a = atomic_load(&t->turn); count = atomic_load(&t->count); sum = atomic_load(&t->sum); b = atomic_load(&t->turn); } while ((a != b || a & 1) && ++tries < 8);
    if (tries >= 8) return;
    uint64_t got = count - l->seenCount; double in = sum - l->seenSum;
    int first = l->seenCount == 0 || count < l->seenCount;
    l->seenCount = count; l->seenSum = sum;
    if (first || got == 0 || got > l->rate || in < 0) return;           // the In stands still, or was away
    in /= got; e /= n;
    if (in < 2e-6 || e < 1e-9) return;                                  // neither a pause nor the tail of a reverb counts
    double s = n / l->rate;
    l->heard = fmin(l->heard + s, 60);
    double k = fmax(1 - exp(-s / WINDOW), s / l->heard);                // settles fast in the beginning
    l->inE += (in - l->inE) * k; l->outE += (e - l->outE) * k;
    if (l->heard < 0.03 || l->outE <= 0) return;
    atomic_store(&l->gain, (float)fmin(MAX_UP, fmax(MAX_DOWN, 10 * log10(l->inE / l->outE))));
}

/* Which In belongs to this Out? */
static void find_partner(Level *l) {
    uint32_t link = atomic_load(&l->link);
    int c = -1;
    for (unsigned k = 0; k < SEEN && c < 0; k++) {
        unsigned i = (t_at - 1 - k) % SEEN;
        if (t_seen[i].link == link && link && atomic_load(&g_slots[t_seen[i].slot].used) && atomic_load(&g_slots[t_seen[i].slot].link) == link) c = t_seen[i].slot;
    }
    if (c < 0 && l->bound < 0 && link) {       // worked off on different threads: fine as long as there is only one
        int n = 0, only = -1;
        for (int i = 0; i < SLOTS; i++) if (atomic_load_explicit(&g_slots[i].used, memory_order_relaxed) && atomic_load(&g_slots[i].link) == link) { n++; only = i; }
        if (n == 1) c = only;
    }
    if (l->bound >= 0 && (!atomic_load(&g_slots[l->bound].used) || atomic_load(&g_slots[l->bound].link) != link)) { l->bound = -1; l->streak = 0; }
    if (c < 0 || c == l->bound) { l->streak = 0; return; }
    if (c != l->cand) { l->cand = c; l->streak = 0; }
    if (l->bound < 0 || ++l->streak > 64) { l->bound = c; l->streak = 0; l->heard = 0; l->seenCount = 0; }
}

static tresult p_process(void *s, ProcessData *d) {
    Level *l = FROM_PROC(s);
    if (!d) return kInvalidArgument;
    if (d->pin) {                                                       // knobs moved: the last value counts
        int32_t n = ((int32_t (*)(void *))VT(d->pin)[3])(d->pin);
        for (int32_t i = 0; i < n; i++) {
            void *q = ((void *(*)(void *, int32_t))VT(d->pin)[4])(d->pin, i);
            if (!q) continue;
            uint32_t id = ((uint32_t (*)(void *))VT(q)[3])(q);
            int32_t pts = ((int32_t (*)(void *))VT(q)[4])(q), off; double v;
            if (pts > 0 && ((tresult (*)(void *, int32_t, int32_t *, double *))VT(q)[5])(q, pts - 1, &off, &v) == kResultOk) set_param(l, id, v);
        }
    }
    if (d->n <= 0 || d->nIn < 1 || d->nOut < 1 || !d->in || !d->out || !d->in[0].buf || !d->out[0].buf) return kResultOk;
    if (d->size != 0 || !l->m.ready) return kResultFalse;
    int ci = d->in[0].channels, co = d->out[0].channels, n = d->n;
    if (ci < 1 || co < 1) return kResultOk;
    float *il = d->in[0].buf[0], *ir = ci > 1 ? d->in[0].buf[1] : il;
    if (!il || !ir) return kResultOk;
    d->out[0].silence = d->in[0].silence;
#ifdef TRACK
    place_write(l, il, ir, n);
    for (int c = 0; c < co; c++) { float *o = d->out[0].buf[c], *x = c == 0 ? il : ir; if (o && o != x) memmove(o, x, (size_t)n * sizeof(float)); }
    return kResultOk;
#endif

    if (!l->out) {
        double e = meter_block(&l->m, il, ir, n);
        if (l->slot >= 0) {
            Slot *t = &g_slots[l->slot];
            atomic_fetch_add(&t->turn, 1);
            atomic_store(&t->sum, atomic_load(&t->sum) + e);
            atomic_fetch_add(&t->count, (uint64_t)n);
            atomic_fetch_add(&t->turn, 1);
            t_seen[t_at % SEEN].link = atomic_load(&l->link); t_seen[t_at % SEEN].slot = l->slot; t_at++;
        }
        for (int c = 0; c < co; c++) { float *o = d->out[0].buf[c], *x = c == 0 ? il : ir; if (o && o != x) memmove(o, x, (size_t)n * sizeof(float)); }
        return kResultOk;
    }

    find_partner(l);
    int on = atomic_load(&l->on) >= .5f;
    double trim = atomic_load(&l->trim);
    follow(l, meter_block(&l->m, il, ir, n), n);
    double want = pow(10, (on ? atomic_load(&l->gain) + trim : 0) / 20);
    double step = 1 - exp(-1 / (l->rate * (want < l->now ? T_DOWN : T_UP)));
    l->peak *= (float)exp(-n / (l->rate * 3));
    float *ol = d->out[0].buf[0], *orr = co > 1 ? d->out[0].buf[1] : NULL;
    for (int i = 0; i < n; i++) {
        float a = il[i], b = ir[i];                                     // copies first: input and output may be the same memory
        if (isfinite(a) && isfinite(b)) l->peak = fmaxf(l->peak, fmaxf(fabsf(a), fabsf(b)));
        l->now += (want - l->now) * step;
        double g = l->now;
        // never turned up into clipping
        if (g > 1 && l->peak * g > 0.966) g = fmax(1, 0.966 / l->peak);
        if (ol) ol[i] = (float)(a * g);
        if (orr) orr[i] = (float)(b * g);
    }
    return kResultOk;
}

/* IEditController */
typedef struct { uint32_t id; uint16_t title[128], shortTitle[128], units[128]; int32_t steps; double def; int32_t unit, flags; } ParamInfo;
#ifdef TRACK
// One value, the number the app tells the tracks apart by. Not hidden: the script in Live has to see it.
static int32_t e_count(void *s) { (void)s; return 1; }
static tresult e_info(void *s, int32_t i, ParamInfo *p) {
    (void)s;
    if (!p || i != 0) return kInvalidArgument;
    memset(p, 0, sizeof *p);
    p->id = P_ON; p->flags = 1; put16(p->title, "PlugShelf Number"); put16(p->shortTitle, "Number");
    return kResultOk;
}
static double e_plain(void *s, uint32_t id, double v) { (void)s; (void)id; return rint(v * MAX_NUMBER); }
static double e_norm(void *s, uint32_t id, double p) { (void)s; (void)id; return p / MAX_NUMBER; }
static tresult e_text(void *s, uint32_t id, double v, uint16_t *o) { char b[32]; snprintf(b, sizeof b, "%.0f", e_plain(s, id, v)); put16(o, b); return kResultOk; }
static tresult e_value(void *s, uint32_t id, uint16_t *t, double *v) {
    char b[32]; int i = 0;
    for (; t[i] && i < 31; i++) b[i] = t[i] < 128 ? (char)t[i] : ' ';
    b[i] = 0; *v = fmin(1, fmax(0, e_norm(s, id, atof(b))));
    return kResultOk;
}
static double e_get(void *s, uint32_t id) { return id == P_ON ? atomic_load(&FROM_CTRL(s)->number) / MAX_NUMBER : 0; }
static tresult e_set(void *s, uint32_t id, double v) { if (id != P_ON) return kInvalidArgument; set_param(FROM_CTRL(s), id, v); return kResultOk; }
#else
static int32_t e_count(void *s) { return FROM_CTRL(s)->out ? 3 : 1; }
static tresult e_info(void *s, int32_t i, ParamInfo *p) {
    Level *l = FROM_CTRL(s);
    if (!p || i < 0 || i >= e_count(s)) return kInvalidArgument;
    memset(p, 0, sizeof *p);
    int which = l->out ? (int[]){ P_ON, P_TRIM, P_LINK }[i] : P_LINK;
    p->id = (uint32_t)which;
    const char *t = which == P_ON ? "Auto Gain" : which == P_TRIM ? "Trim" : "Link";
    put16(p->title, t); put16(p->shortTitle, t);
    if (which == P_TRIM) put16(p->units, "dB");
    p->steps = which == P_ON ? 1 : 0;
    p->def = which == P_ON ? 1 : which == P_TRIM ? .5 : 0;
    p->flags = which == P_LINK ? 2 | 16 : 1;                       // the rack's number is not for turning: read-only, hidden
    return kResultOk;
}
static double e_plain(void *s, uint32_t id, double v) { (void)s; return id == P_TRIM ? (v * 2 - 1) * TRIM_RANGE : id == P_LINK ? rint(v * MAX_LINK) : v; }
static double e_norm(void *s, uint32_t id, double p) { (void)s; return id == P_TRIM ? (p / TRIM_RANGE + 1) / 2 : id == P_LINK ? p / MAX_LINK : p; }
static tresult e_text(void *s, uint32_t id, double v, uint16_t *o) {
    char b[64];
    if (id == P_ON) snprintf(b, sizeof b, "%s", v >= .5 ? "On" : "Off");
    else if (id == P_TRIM) snprintf(b, sizeof b, "%.1f", e_plain(s, id, v));
    else snprintf(b, sizeof b, "%.0f", e_plain(s, id, v));
    put16(o, b);
    return kResultOk;
}
static tresult e_value(void *s, uint32_t id, uint16_t *t, double *v) {
    char b[64]; int i = 0;
    for (; t[i] && i < 63; i++) b[i] = t[i] < 128 ? (char)t[i] : ' ';
    b[i] = 0;
    if (id == P_ON) *v = (b[0] == 'O' || b[0] == 'o') ? (b[1] == 'n' || b[1] == 'N') : atof(b) >= .5;
    else *v = fmin(1, fmax(0, e_norm(s, id, atof(b))));
    return kResultOk;
}
static double e_get(void *s, uint32_t id) {
    Level *l = FROM_CTRL(s);
    return id == P_ON ? atomic_load(&l->on) : id == P_TRIM ? e_norm(s, id, atomic_load(&l->trim)) : id == P_LINK ? atomic_load(&l->link) / MAX_LINK : 0;
}
static tresult e_set(void *s, uint32_t id, double v) { if (id != P_ON && id != P_TRIM && id != P_LINK) return kInvalidArgument; set_param(FROM_CTRL(s), id, v); return kResultOk; }
#endif
static void *e_view(void *s, const char *n) { (void)s; (void)n; return NULL; }       // Live shows the two knobs itself

static void *vComp[] = { c_qi, c_add, c_rel, ok1, ok0, c_ctrlId, c_ioMode, c_busCount, c_busInfo, c_routing, c_bus, c_active, c_setState, c_getState };
static void *vProc[] = { p_qi, p_add, p_rel, p_setArr, p_getArr, p_can, p_zero, p_setup, p_processing, p_process, p_zero };
static void *vCtrl[] = { e_qi, e_add, e_rel, ok1, ok0, ok1, ok1, ok1, e_count, e_info, e_text, e_value, e_plain, e_norm, e_get, e_set, ok1, e_view };

static Level *level_new(int out) {
    Level *l = calloc(1, sizeof *l);
    if (!l) return NULL;
    l->vComp = vComp; l->vProc = vProc; l->vCtrl = vCtrl;
    atomic_store(&l->refs, 1);
    l->out = out; l->channels = 2; l->now = 1; l->bound = l->cand = -1; l->slot = out ? -1 : slot_take();
    atomic_store(&l->on, 1.f);
#ifdef TRACK
    place_take(l); number_set(l, 1 + arc4random_uniform((uint32_t)MAX_NUMBER));
#endif
    return l;
}

/* ------------------------------------------------------------- factory */

typedef struct { char vendor[64], url[256], email[128]; int32_t flags; } FactoryInfo;
typedef struct { uint8_t cid[16]; int32_t card; char category[32], name[64]; } ClassInfo;
typedef struct { uint8_t cid[16]; int32_t card; char category[32], name[64]; uint32_t flags; char sub[128], vendor[64], version[64], sdk[64]; } ClassInfo2;
static tresult f_qi(void *s, const uint8_t *iid, void **o) {
    if (same(iid, IID_FUnknown) || same(iid, IID_IPluginFactory) || same(iid, IID_IPluginFactory2)) { *o = s; return kResultOk; }
    *o = NULL; return kNoInterface;
}
static uint32_t f_ref(void *s) { (void)s; return 1; }
static tresult f_info(void *s, FactoryInfo *i) {
    (void)s; memset(i, 0, sizeof *i);
    strcpy(i->vendor, "PlugShelf"); strcpy(i->url, "https://github.com/UlrichLab/PlugShelf"); i->flags = 16;      // names are Unicode
    return kResultOk;
}
#ifdef TRACK
static int32_t f_count(void *s) { (void)s; return 1; }
static tresult f_class(void *s, int32_t i, ClassInfo *c) {
    (void)s;
    if (i != 0) return kInvalidArgument;
    memset(c, 0, sizeof *c);
    memcpy(c->cid, CID_TRACK, 16); c->card = 0x7FFFFFFF;
    strcpy(c->category, "Audio Module Class"); strcpy(c->name, "PlugShelf Track");
    return kResultOk;
}
#else
static int32_t f_count(void *s) { (void)s; return 2; }
static tresult f_class(void *s, int32_t i, ClassInfo *c) {
    (void)s;
    if (i < 0 || i > 1) return kInvalidArgument;
    memset(c, 0, sizeof *c);
    memcpy(c->cid, i ? CID_OUT : CID_IN, 16); c->card = 0x7FFFFFFF;
    strcpy(c->category, "Audio Module Class"); strcpy(c->name, i ? "PlugShelf Level Out" : "PlugShelf Level In");
    return kResultOk;
}
#endif
static tresult f_class2(void *s, int32_t i, ClassInfo2 *c) {
    ClassInfo a;
    if (f_class(s, i, &a) != kResultOk) return kInvalidArgument;
    memset(c, 0, sizeof *c);
    memcpy(c->cid, a.cid, 16); c->card = a.card; strcpy(c->category, a.category); strcpy(c->name, a.name);
    strcpy(c->sub, "Fx|Tools"); strcpy(c->vendor, "PlugShelf"); strcpy(c->version, "1.1.0"); strcpy(c->sdk, "VST 3.7");
    return kResultOk;
}
static tresult f_create(void *s, const uint8_t *cid, const uint8_t *iid, void **o) {
    (void)s;
    if (!cid || !iid || !o) return kInvalidArgument;
    *o = NULL;
#ifdef TRACK
    int out = 1;                                                       // no place in the table of Auto Gain
    if (!same(cid, CID_TRACK)) return kNoInterface;
#else
    int out = same(cid, CID_OUT);
    if (!out && !same(cid, CID_IN)) return kNoInterface;
#endif
    Level *l = level_new(out);
    if (!l) return kResultFalse;
    tresult r = lv_qi(l, iid, o);
    lv_release(l);
    return r;
}
static void *vFactory[] = { f_qi, f_ref, f_ref, f_info, f_count, f_class, f_create, f_class2 };
static struct { void **vt; } g_factory = { vFactory };

#define EXPORT __attribute__((visibility("default")))
EXPORT void *GetPluginFactory(void) { return &g_factory; }
EXPORT unsigned char bundleEntry(void *b) { (void)b; return 1; }
EXPORT unsigned char bundleExit(void) { return 1; }
