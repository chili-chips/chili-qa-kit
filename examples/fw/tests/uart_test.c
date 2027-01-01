// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example host suite: uart.c on the UART model. Exit status: failed
// checks.

#include <stdio.h>
#include <string.h>

#include "hal_model.h"
#include "uart.h"

static int fails;

static void check(int ok, const char *what) {
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fails += !ok;
}

int main(void) {
  uint8_t c = 0;
  unsigned i;

  uart_init();
  uart_puts("hi");
  check(model_tx_len == 2u && memcmp(model_tx, "hi", 2) == 0, "puts sends every byte");

  for (i = 0; i < 20u; i++) {
    model_rx[i] = (uint8_t)('a' + i);
  }
  model_rx_len = 20u;
  uart_poll();
  check(model_rx_pos == 20u, "poll drains the UART");
  check(uart_getc(&c) == 1 && c == 'a', "the first byte comes first");
  for (i = 1; i < 16u; i++) {
    (void)uart_getc(&c);
  }
  check(uart_getc(&c) == 0, "a full ring dropped the rest");
  return fails;
}
