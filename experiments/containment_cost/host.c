#include "measure.h"

typedef u64 Step(u64, u64);
Step cost_leaf, cost_guarded, cost_failure;

enum { RUNS = 15 };

static int up(const void *a, const void *b) { double x = *(double *)a, y = *(double *)b; return (x > y) - (x < y); }

static double best(const char *name, Step *volatile step, u64 zero, int64_t n) {
  double t[RUNS];
  for (int r = 0; r < RUNS; r++) {
    u64 from = clock_ns();
    for (int64_t i = 0; i < n; i++) step(i, zero);
    t[r] = (double)(clock_ns() - from) / n;
  }
  qsort(t, RUNS, sizeof *t, up);
  printf("#   %-34s best %6.2f ns, median %6.2f ns, worst %6.2f ns over %d runs of %lld\n", name, t[0], t[RUNS / 2], t[RUNS - 1], RUNS, n);
  return t[0];
}

int main(void) {
  double leaf = best("call without a boundary", cost_leaf, 1, 5000000);
  double guarded = best("call with a boundary", cost_guarded, 1, 2000000);
  best("typed failure behind a boundary", cost_failure, 0, 2000000);
  double trap = best("contained trap", cost_guarded, 0, 200000);
  printf("a boundary costs something: %s\n", guarded > leaf ? "yes" : "no");
  printf("a contained trap costs more than ten calls: %s\n", trap > 10 * guarded ? "yes" : "no");
}
