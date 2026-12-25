#include "measure.h"

u64 torn_message(u64), torn_drop(u64);
u64 torn_transfer(u64 *, size_t, u64 *, size_t, u64);
u64 torn_noted(u64 *, size_t, u64 *, size_t, u64 *, size_t, u64);
u64 torn_pair(u64, u64), torn_pair_transfer(u64, u64), torn_pair_count(u64), torn_pair_free(u64);

enum { W = 16 };
static u64 a[W], b[W], note_word[1];
static Live start;

static void open_boxes(void) {
  no_cache();
  torn_drop(torn_message(1024));
  start = now();
  for (int i = 1; i <= 10; i++) a[i] = torn_message(1024);
  a[0] = 10;
}

static void close_boxes(void) {
  for (u64 i = 1; i <= a[0]; i++) torn_drop(a[i]);
  for (u64 i = 1; i <= b[0]; i++) torn_drop(b[i]);
  Live end = now();
  printf("  both mailboxes emptied: %lld blocks, %lld B still live\n", end.blocks - start.blocks, end.requested - start.requested);
}

static void say(const char *what, u64 answer) {
  int trap = blood_last_trap_code();
  printf("  %s: answer %llu, trap %d, messages %llu\n", what, answer, trap, a[0] + b[0]);
}

static void torn(void) {
  printf("in memory the host owns:\n");
  open_boxes();
  say("good call", torn_transfer(a, W, b, W, 1));
  say("trapped call", torn_transfer(a, W, b, W, 0));
  say("next call", torn_transfer(a, W, b, W, 1));
  close_boxes();
}

static void noted(void) {
  printf("with a note:\n");
  open_boxes();
  say("trapped call", torn_noted(a, W, b, W, note_word, 1, 0));
  say("next call", torn_noted(a, W, b, W, note_word, 1, 1));
  b[++b[0]] = note_word[0], note_word[0] = 0;
  say("after repair", torn_noted(a, W, b, W, note_word, 1, 1));
  close_boxes();
}

static void owned(void) {
  no_cache();
  printf("in one value Blood owns:\n");
  torn_pair_free(torn_pair(1, 8));
  Live s = now();
  u64 h = torn_pair(10, 1024);
  torn_pair_transfer(h, 1);
  Live before = now();
  printf("  before: %llu messages in %lld blocks, %lld B\n", torn_pair_count(h), before.blocks - s.blocks, before.requested - s.requested);
  torn_pair_transfer(h, 0);
  int trap = blood_last_trap_code();
  u64 count = torn_pair_count(h), freed = torn_pair_free(h);
  Live e = now();
  printf("  after trap %d: count %llu, freed %llu, %lld blocks, %lld B still live\n", trap, count, freed, e.blocks - s.blocks, e.requested - s.requested);
}

int main(void) { apart("torn", torn); apart("noted", noted); apart("owned", owned); }
