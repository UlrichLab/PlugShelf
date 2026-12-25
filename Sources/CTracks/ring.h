// The memory “PlugShelf Track” (Sources/Level, in Live) writes the sound of its track into and the app reads from.
// One writer per place, any number of readers, nobody ever waits.
#ifndef PLUGSHELF_RING_H
#define PLUGSHELF_RING_H
#include <fcntl.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#define RING_PLACES 64
#define RING_FRAMES 16384u          // a third of a second at 48 kHz; a power of two
#define RING_MAGIC 0x50535431u      // "PST1"
typedef struct {
    _Atomic uint32_t pid;           // who writes here; 0 free
    _Atomic uint32_t number;        // which track, as the plugin's knob says
    _Atomic uint32_t rate;
    uint32_t spare;
    _Atomic uint64_t written;       // frames so far
    float sound[RING_FRAMES * 2];   // left and right in turns
} RingPlace;
typedef struct { _Atomic uint32_t magic; uint32_t spare[3]; RingPlace place[RING_PLACES]; } Ring;

/* Only this user's programs can open it. */
static inline Ring *ring_open(int create) {
    char name[31];
    const char *own = getenv("PLUGSHELF_RING");      // the tests use their own
    if (own) snprintf(name, sizeof name, "/%s", own); else snprintf(name, sizeof name, "/plugshelf.tracks.%u", (unsigned)getuid());
    int f = shm_open(name, create ? O_CREAT | O_RDWR : O_RDONLY, 0600);
    if (f < 0) return NULL;
    struct stat s;
    if (fstat(f, &s) == 0 && s.st_size == 0 && create) { if (ftruncate(f, sizeof(Ring)) != 0) { /* another one was faster */ } fstat(f, &s); }
    Ring *r = s.st_size >= (off_t)sizeof(Ring) ? mmap(NULL, sizeof(Ring), create ? PROT_READ | PROT_WRITE : PROT_READ, MAP_SHARED, f, 0) : MAP_FAILED;
    close(f);
    if (r == MAP_FAILED) return NULL;
    if (create) atomic_store(&r->magic, RING_MAGIC); else if (atomic_load(&r->magic) != RING_MAGIC) { munmap(r, sizeof(Ring)); return NULL; }
    return r;
}
#endif
