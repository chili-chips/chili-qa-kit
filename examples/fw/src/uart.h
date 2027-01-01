// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
#ifndef UART_H
#define UART_H

#include <stdint.h>

void uart_init(void);
void uart_putc(uint8_t c);
void uart_puts(const char *s);
void uart_poll(void);
int uart_getc(uint8_t *c);

#endif
