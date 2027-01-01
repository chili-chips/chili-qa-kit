// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example host suite: the ring buffer. Exit status: failed checks.

#include <stdio.h>

#include "ring.h"

static int fails;

static void check(int ok, const char *what) {
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fails += !ok;
}

int main(void) {
  ring_t r;
  uint8_t b = 0;
  unsigned i;

  ring_init(&r);
  check(ring_get(&r, &b) == 0, "empty ring gives nothing");
  for (i = 0; i < RING_SIZE; i++) {
    (void)ring_put(&r, (uint8_t)i);
  }
  check(ring_put(&r, 99) == 0, "a full ring refuses a byte");
  check(ring_get(&r, &b) == 1 && b == 0, "first in, first out");
  for (i = 0; i < 5u; i++) {
    (void)ring_put(&r, (uint8_t)(100u + i));
  }
  for (i = 0; i < RING_SIZE; i++) {
    (void)ring_get(&r, &b);
  }
  check(b == 100, "order kept across the wrap");
  return fails;
}
