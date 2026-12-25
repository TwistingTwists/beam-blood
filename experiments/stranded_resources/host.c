#include "measure.h"
#include <fcntl.h>

u64 held_value(u64), held_share(u64, u64), held_owners(u64), held_release(u64);
u64 held_mutex(void), held_lock(u64, u64), held_file(u64);

static void share(void) {
  no_cache();
  held_release(held_value(1024));
  Live a = now();
  u64 h = held_value(1024);
  held_share(h, 1);
  printf("share: %llu owner after a good call", held_owners(h));
  for (int i = 0; i < 3; i++) held_share(h, 0);
  printf(", %llu after 3 traps", held_owners(h));
  held_release(h);
  Live b = now();
  printf(", %lld blocks and %lld B live once the host has let go\n", b.blocks - a.blocks, b.requested - a.requested);
}

static void lock(void) {
  u64 h = held_mutex();
  u64 good = held_lock(h, 1);
  held_lock(h, 0);
  int first = blood_last_trap_code();
  held_lock(h, 1);
  printf("lock: good call answers %llu, trap %d, next good call traps with %d\n", good, first, blood_last_trap_code());
}

static int descriptors(void) {
  int n = 0;
  for (int fd = 0; fd < 256; fd++) n += fcntl(fd, F_GETFD) != -1;
  return n;
}

static void file(void) {
  held_file(1);
  int a = descriptors();
  held_file(1);
  int b = descriptors(), was_open[256];
  for (int fd = 0; fd < 256; fd++) was_open[fd] = fcntl(fd, F_GETFD) != -1;
  for (int i = 0; i < 5; i++) held_file(0);
  printf("file: %d descriptors left open by a good call, %d by 5 traps", b - a, descriptors() - b);
  // The host can still close them if it knows which ones they are.
  for (int fd = 3; fd < 256; fd++) if (!was_open[fd]) close(fd);
  printf(", %d once the host has closed them by number\n", descriptors() - b);
}

int main(void) { apart("share", share); apart("lock", lock); apart("file", file); }
