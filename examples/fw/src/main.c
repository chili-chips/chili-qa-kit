// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example: echo every received byte, upper case.

#include "uart.h"

static uint8_t to_upper(uint8_t c) {
  return (c >= (uint8_t)'a' && c <= (uint8_t)'z') ? (uint8_t)(c - 32u) : c;
}

int main(void) {
  uart_init();
  uart_puts("echo\r\n");
  for (;;) {
    uint8_t c;
    uart_poll();
    if (uart_getc(&c) != 0) {
      uart_putc(to_upper(c));
    }
  }
}
