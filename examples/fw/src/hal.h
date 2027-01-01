// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example: the hardware the firmware logic sees. The target build
// implements it on the registers (hal_mmio.c); the host suites on a model
// (tests/stubs/hal_model.c).

#ifndef HAL_H
#define HAL_H

#include <stdint.h>

#define UART_TX_FULL 0x1u
#define UART_RX_VALID 0x2u

uint32_t hal_uart_status(void);
void hal_uart_write(uint8_t b);
uint8_t hal_uart_read(void);

#endif
