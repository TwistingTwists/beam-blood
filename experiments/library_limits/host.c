#include "measure.h"

u64 limit_trap(u64), limit_task(u64), limit_deep(u64);

static void both(const char *name, u64 (*f)(u64)) {
  f(0);
  int trap = blood_last_trap_code();
  u64 again = f(1);
  printf("%s: contained with code %d, next call answers %llu\n", name, trap, again);
}
static void trap(void) { both("trap", limit_trap); }
static void task(void) { both("trap in a pool task", limit_task); }
static void deep(void) {
  printf("stack: %llu frames are fine\n", limit_deep(1000));
  fflush(stdout);
  limit_deep(1000000000);
  printf("stack: contained with code %d\n", blood_last_trap_code());
}

int main(void) { apart("trap", trap); apart("task", task); apart("stack", deep); }
