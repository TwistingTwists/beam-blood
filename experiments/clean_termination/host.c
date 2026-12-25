#include "measure.h"

u64 clean_spawn(void), clean_send(u64, u64), clean_step(u64), clean_end(u64);

static void life(int messages, int left) {
  int failures = 0;
  u64 h = clean_spawn();
  for (int i = 0; i < messages; i++) clean_send(h, 1024);
  for (int i = left; i < messages; i++) failures += clean_step(h) == 2;
  clean_end(h);
  printf("%d messages, %d failures, %d never read: ", messages, failures, left);
}

int main(void) {
  no_cache();
  clean_end(clean_spawn());
  for (int messages = 100; messages <= 10000; messages *= 10) {
    Live a = now();
    life(messages, messages / 10);
    Live b = now();
    printf("%lld blocks, %lld B still live\n", b.blocks - a.blocks, b.requested - a.requested);
  }
}
