#ifndef PLUGSHELF_TRACKS_H
#define PLUGSHELF_TRACKS_H
#include <stdint.h>
/// Reading side of the sound “PlugShelf Track” sends from Live. 1 when there is something to read from.
int tracks_open(void);
int tracks_places(void);
/// Who writes at this place; 0 when nobody does (or no longer).
int tracks_at(int place, uint32_t *number, uint32_t *rate, uint64_t *written);
/// Copies `n` frames from frame `from` on, left and right in turns. 0 when they have already been written over.
int tracks_read(int place, uint64_t from, float *out, int n);
#endif
