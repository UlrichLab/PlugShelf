#include <stdint.h>
/// Plays sound through the real “PlugShelf Track” plugin, the way a host does.
void *probe_new(double rate);
void probe_play(void *p, const float *l, const float *r, float *outL, float *outR, int n);
double probe_number(void *p);
void probe_number_set(void *p, double n);
/// Saves its state and gives it to the other one.
int probe_copy(void *from, void *to);
void probe_free(void *p);
