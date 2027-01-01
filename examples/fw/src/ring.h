// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example: a byte ring buffer (pure logic: the host suites test it).

#ifndef RING_H
#define RING_H

#include <stdint.h>

#define RING_SIZE 16u

typedef struct {
  uint8_t buf[RING_SIZE];
  uint8_t head;  // next write
  uint8_t count; // bytes held
} ring_t;

void ring_init(ring_t *r);
int ring_put(ring_t *r, uint8_t b);
int ring_get(ring_t *r, uint8_t *b);

#endif
