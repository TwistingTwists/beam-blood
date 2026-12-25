#include "measure.h"

u64 out_new(u64), out_closed(u64, u64), out_open(u64, u64), out_free(u64), out_refill(u64);

static void cycles(const char *name, u64 (*step)(u64, u64), int refill, int64_t n) {
  Live a = now();
  int64_t traps = 0, freed = 0;
  for (int64_t i = 0; i < n; i++) {
    u64 h = out_new(8192);
    step(h, 0);
    traps += blood_last_trap_code() != 0;
    if (refill) out_refill(h);
    freed += out_free(h);
  }
  Live b = now();
  printf("%s, %lld traps: %lld handles freed, %g blocks and %g B lost per trap\n", name, traps, freed,
         (double)(b.blocks - a.blocks) / n, (double)(b.requested - a.requested) / n);
}

// Handles come from a table of fixed size. One that is taken for good is one fewer for everyone.
static void exhaust(void) {
  int64_t n = 0;
  for (; n < 100000; n++) {
    u64 h = out_new(8);
    if (blood_last_trap_code()) break;
    out_open(h, 0);
  }
  printf("handles that could be made and lost before making one trapped: %lld\n", n);
}

static void all(void) {
  no_cache();
  out_free(out_new(8192));
  for (int64_t n = 100; n <= 1000; n *= 10) {
    cycles("buffer closed", out_closed, 0, n);
    cycles("buffer open", out_open, 0, n);
    cycles("buffer open, handle refilled", out_open, 1, n);
  }
}

int main(void) { apart("cycles", all); apart("exhaust", exhaust); }
