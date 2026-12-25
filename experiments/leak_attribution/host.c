#include "measure.h"

typedef u64 Step(u64, u64);
Step leak_failure, leak_owned, leak_two_owned, leak_finished, leak_arena, leak_nothing;
u64 leak_heap_allocs(void), leak_heap_bytes(void);

// The control: the host itself loses a block of the size Blood asks for, with no trap and no Blood.
static void *volatile lost;
static u64 plain(u64 bytes, u64 zero) { return (u64)memset(lost = malloc(bytes), 1, bytes); }

static struct { const char *name; Step *step; u64 bytes; int64_t n; } v;

static Live after(int64_t n) {
  for (int64_t i = 0; i < n; i++) {
    v.step(v.bytes, 0);
    if ((blood_last_trap_code() != 0) != (v.step != leak_failure && v.step != plain)) { printf("unexpected ending\n"); _exit(1); }
  }
  return now();
}

#define PER(field) ((double)(b.field - a.field) / v.n), ((double)(c.field - b.field) / (3 * v.n))
static int same(double x, double y) { return x - y < 0.01 && y - x < 0.01; }

// The loss per step over n steps and over the next 3n. If the two agree the loss is a rate and not a
// one-off cost, and the rate is what is printed.
static void count(void) {
  v.step(v.bytes, 1), v.step(v.bytes, 0);
  u64 allocs = leak_heap_allocs(), bytes = leak_heap_bytes();
  Live a = now(), b = after(v.n), c = after(3 * v.n);
  double blocks[] = {PER(blocks)}, requested[] = {PER(requested)}, usable[] = {PER(usable)}, mapped[] = {PER(mapped)}, zones[] = {PER(zones)};
  if (!same(blocks[0], blocks[1]) || !same(requested[0], requested[1]) || !same(mapped[0], mapped[1])) printf("not a constant rate: ");
  printf("%s, %llu B: %g blocks, %g B from malloc, %.0f B from mmap\n", v.name, v.bytes, blocks[1], requested[1], mapped[1]);
  printf("#   set aside by malloc %.0f, reported by its zones %.1f, Blood's own counters: heap_allocs %.2f, heap_bytes %.0f\n", usable[1], zones[1],
         (double)(leak_heap_allocs() - allocs) / (4 * v.n), (double)(leak_heap_bytes() - bytes) / (4 * v.n));
}

static void resident(void) {
  counting = 0;
  v.step(v.bytes, 1), v.step(v.bytes, 0);
  Live a = now(), b = after(v.n), c = after(3 * v.n);
  double r[] = {PER(resident)};
  printf("#   resident %.0f over the first %lld steps, %.0f over the next %lld\n", r[0], v.n, r[1], 3 * v.n);
}

static void measure(const char *name, Step *step, u64 bytes, int64_t n) {
  v.name = name, v.step = step, v.bytes = bytes, v.n = n;
  apart(name, count);
  apart(name, resident);
}

int main(void) {
  measure("failure", leak_failure, 8192, 1000);
  measure("failure", leak_failure, 65536, 250);
  measure("trap, owns nothing", leak_nothing, 0, 50000);
  // 63 slabs of 500 blocks to a chunk, so these counts fill whole chunks.
  measure("trap, owns", leak_owned, 24, 63 * 500 * 2);
  measure("trap, owns", leak_owned, 64, 50000);
  measure("trap, owns", leak_owned, 1024, 10000);
  measure("trap, owns", leak_owned, 8192, 2000);
  measure("trap, owns", leak_owned, 65536, 250);
  measure("trap, owns two of", leak_two_owned, 8192, 1000);
  measure("trap, had finished with", leak_finished, 8192, 2000);
  measure("trap, had in the arena", leak_arena, 8192, 2000);
  measure("no trap, lost by the host", plain, 1032, 10000);
  measure("no trap, lost by the host", plain, 8200, 2000);
  measure("no trap, lost by the host", plain, 65544, 250);
}
