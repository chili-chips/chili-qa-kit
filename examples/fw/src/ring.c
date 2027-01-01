// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
#include "ring.h"

void ring_init(ring_t *r) {
  r->head = 0;
  r->count = 0;
}

// 1: stored, 0: full (the byte is dropped)
int ring_put(ring_t *r, uint8_t b) {
  if (r->count == RING_SIZE) {
    return 0;
  }
  r->buf[r->head] = b;
  r->head = (uint8_t)((r->head + 1u) % RING_SIZE);
  r->count++;
  return 1;
}

// 1: a byte in *b, 0: empty
int ring_get(ring_t *r, uint8_t *b) {
  if (r->count == 0u) {
    return 0;
  }
  *b = r->buf[(r->head + RING_SIZE - r->count) % RING_SIZE];
  r->count--;
  return 1;
}
