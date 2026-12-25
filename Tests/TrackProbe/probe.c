#define TRACK 1
#pragma clang diagnostic ignored "-Wunused-function"
#include "../../Sources/Level/level.c"
#include "include/probe.h"

typedef struct { void *comp, *proc, *ctrl; } Probe;
typedef struct { void **vt; unsigned char data[256]; int32_t n, at; } Mem;
static tresult m_read(void *s, void *d, int32_t n, int32_t *got) { Mem *m = s; if (n > m->n - m->at) n = m->n - m->at; memcpy(d, m->data + m->at, (size_t)n); m->at += n; if (got) *got = n; return kResultOk; }
static tresult m_write(void *s, void *d, int32_t n, int32_t *put) { Mem *m = s; memcpy(m->data + m->n, d, (size_t)n); m->n += n; if (put) *put = n; return kResultOk; }
static void *vMem[] = { NULL, NULL, NULL, m_read, m_write };

void *probe_new(double rate) {
    void *f = GetPluginFactory(); ClassInfo c; Probe *p = calloc(1, sizeof *p);
    if (((int32_t (*)(void *))VT(f)[4])(f) != 1 || ((tresult (*)(void *, int32_t, ClassInfo *))VT(f)[5])(f, 0, &c) != kResultOk || strcmp(c.name, "PlugShelf Track")) return NULL;
    if (((tresult (*)(void *, const uint8_t *, const uint8_t *, void **))VT(f)[6])(f, c.cid, IID_IComponent, &p->comp) != kResultOk) return NULL;
    ((tresult (*)(void *, const uint8_t *, void **))VT(p->comp)[0])(p->comp, IID_IAudioProcessor, &p->proc);
    ((tresult (*)(void *, const uint8_t *, void **))VT(p->comp)[0])(p->comp, IID_IEditController, &p->ctrl);
    Setup u = { 0, 0, 4096, rate };
    ((tresult (*)(void *, Setup *))VT(p->proc)[7])(p->proc, &u);
    return p;
}
void probe_play(void *v, const float *l, const float *r, float *ol, float *orr, int n) {
    Probe *p = v; float *in[2] = { (float *)l, (float *)r }, *out[2] = { ol, orr };
    Bus a = { 2, 0, in }, b = { 2, 0, out }; ProcessData d = { 0, 0, n, 1, 1, &a, &b, NULL, NULL, NULL, NULL, NULL };
    ((tresult (*)(void *, ProcessData *))VT(p->proc)[9])(p->proc, &d);
}
double probe_number(void *v) { Probe *p = v; return rint(((double (*)(void *, uint32_t))VT(p->ctrl)[14])(p->ctrl, 1) * 9999); }
void probe_number_set(void *v, double n) { Probe *p = v; ((tresult (*)(void *, uint32_t, double))VT(p->ctrl)[15])(p->ctrl, 1, n / 9999); }
int probe_copy(void *a, void *b) {
    Mem m = { vMem, { 0 }, 0, 0 };
    return ((tresult (*)(void *, void *))VT(((Probe *)a)->comp)[13])(((Probe *)a)->comp, &m) == kResultOk && ((tresult (*)(void *, void *))VT(((Probe *)b)->comp)[12])(((Probe *)b)->comp, &m) == kResultOk;
}
void probe_free(void *v) { Probe *p = v; for (int i = 0; i < 3; i++) { void *o = i == 0 ? p->proc : i == 1 ? p->ctrl : p->comp; ((uint32_t (*)(void *))VT(o)[2])(o); } free(p); }
