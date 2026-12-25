// Counts what a Blood static library asks of the host, block by block.
//
// The library is linked into this program, so its calls to `malloc` and `mmap` bind to the functions
// below and not to the system's. The C library's own calls do not. The counts are therefore exactly
// Blood's, and they do not depend on what the system's statistics can see. Written for macOS.
#include <dlfcn.h>
#include <mach/mach.h>
#include <malloc/malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

typedef uint64_t u64;

typedef struct {
  int64_t blocks;    // blocks handed out and not freed
  int64_t requested; // bytes Blood asked for in those blocks
  int64_t usable;    // bytes the allocator set aside for them: its size classes
  int64_t mapped;    // bytes mapped directly and not unmapped: Blood's own slabs and tables
  int64_t zones;     // bytes in use in every malloc zone, as the system reports them
  int64_t resident;  // resident size of the process
} Live;

static Live live;
// Set to 0 before the first call into Blood to leave the heap alone, when the table below would
// disturb the resident size being measured.
static int counting = 1;

// A block's size must be known when it is freed. A header would move the block to another size class,
// which is part of what is being measured, so a table beside the heap remembers it.
enum { SLOTS = 1 << 20 };
static struct { uintptr_t at; size_t size; } *table;
static size_t slot_of(void *p) { return ((uintptr_t)p * 0x9E3779B97F4A7C15ull) >> 44; }

static void *note(void *p, size_t n) {
  if (!p || !counting) return p;
  if (!table) vm_allocate(mach_task_self(), (vm_address_t *)&table, SLOTS * sizeof *table, VM_FLAGS_ANYWHERE);
  size_t i = slot_of(p);
  while (table[i].at > 1) i = (i + 1) & (SLOTS - 1);
  table[i].at = (uintptr_t)p, table[i].size = n;
  live.blocks++, live.requested += n, live.usable += malloc_size(p);
  return p;
}

static void forget(void *p) {
  if (!p || !counting) return;
  size_t i = slot_of(p);
  while (table[i].at != (uintptr_t)p) {
    if (!table[i].at) { fprintf(stderr, "freed a block that was never handed out\n"); _exit(9); }
    i = (i + 1) & (SLOTS - 1);
  }
  live.blocks--, live.requested -= table[i].size, live.usable -= malloc_size(p);
  table[i].at = 1;
}

void *malloc(size_t n) { return note(malloc_zone_malloc(malloc_default_zone(), n), n); }
void *calloc(size_t c, size_t n) { return note(malloc_zone_calloc(malloc_default_zone(), c, n), c * n); }
void free(void *p) { forget(p); if (p) malloc_zone_free(malloc_zone_from_ptr(p), p); }
void *realloc(void *p, size_t n) { forget(p); return note(malloc_zone_realloc(malloc_default_zone(), p, n), n); }
int posix_memalign(void **out, size_t align, size_t n) {
  *out = note(malloc_zone_memalign(malloc_default_zone(), align, n), n);
  return *out ? 0 : 12;
}
void *mmap(void *at, size_t n, int prot, int flags, int fd, off_t off) {
  static void *(*real)(void *, size_t, int, int, int, off_t);
  if (!real) real = dlsym(RTLD_NEXT, "mmap");
  void *p = real(at, n, prot, flags, fd, off);
  if (p != MAP_FAILED) live.mapped += n;
  return p;
}
int munmap(void *p, size_t n) {
  static int (*real)(void *, size_t);
  if (!real) real = dlsym(RTLD_NEXT, "munmap");
  live.mapped -= n;
  return real(p, n);
}

static Live now(void) {
  Live l = live;
  vm_address_t *zones;
  unsigned count;
  if (malloc_get_all_zones(mach_task_self(), 0, &zones, &count) == KERN_SUCCESS)
    for (unsigned i = 0; i < count; i++) {
      malloc_statistics_t s = {0};
      malloc_zone_statistics((malloc_zone_t *)zones[i], &s);
      l.zones += s.size_in_use;
    }
  mach_task_basic_info_data_t info;
  mach_msg_type_number_t n = MACH_TASK_BASIC_INFO_COUNT;
  task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &n);
  l.resident = info.resident_size;
  return l;
}

// Blood keeps freed blocks for reuse, so a single freed block still looks live from here. Call this
// first when counting single events. Slopes over many steps do not need it.
static void no_cache(void) { setenv("BLOOD_RT_NOCACHE", "1", 1); }

static u64 clock_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

// Runs `f` in a process of its own, so that one measurement cannot disturb the next, and says how it
// ended if it did not end well.
static void apart(const char *name, void (*f)(void)) {
  fflush(stdout);
  pid_t pid = fork();
  if (!pid) { f(); fflush(stdout); _exit(0); }
  int s;
  waitpid(pid, &s, 0);
  if (WIFSIGNALED(s)) printf("%s: the host was killed by signal %d\n", name, WTERMSIG(s));
  else if (WEXITSTATUS(s)) printf("%s: the host exited with %d\n", name, WEXITSTATUS(s));
}

extern int32_t blood_last_trap_code(void);
extern const char *blood_last_trap_msg(void);
