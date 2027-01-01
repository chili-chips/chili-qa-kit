// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example: a polled UART with a receive ring.

#include "uart.h"

#include "hal.h"
#include "ring.h"

static ring_t rx;

void uart_init(void) { ring_init(&rx); }

void uart_putc(uint8_t c) {
  while ((hal_uart_status() & UART_TX_FULL) != 0u) {
  }
  hal_uart_write(c);
}

void uart_puts(const char *s) {
  while (*s != '\0') {
    uart_putc((uint8_t)*s);
    s++;
  }
}

// moves every byte the UART holds into the ring; a full ring drops them
void uart_poll(void) {
  while ((hal_uart_status() & UART_RX_VALID) != 0u) {
    (void)ring_put(&rx, hal_uart_read());
  }
}

int uart_getc(uint8_t *c) { return ring_get(&rx, c); }
