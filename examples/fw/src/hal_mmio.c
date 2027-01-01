// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example: the UART registers. One access macro for every register:
// a report on it (a cast, a fixed address) is fixed here once.

#include "hal.h"

#define UART_BASE 0x10000000u
#define REG32(off) (*(volatile uint32_t *)(uintptr_t)(UART_BASE + (off)))
#define UART_DATA REG32(0x0u)
#define UART_STATUS REG32(0x4u)

uint32_t hal_uart_status(void) { return UART_STATUS; }

void hal_uart_write(uint8_t b) { UART_DATA = b; }

uint8_t hal_uart_read(void) { return (uint8_t)(UART_DATA & 0xffu); }
