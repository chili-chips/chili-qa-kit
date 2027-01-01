// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example: a model of the UART for the host suites: a receive queue
// the test fills, and a log of what was sent.

#include "hal_model.h"

uint8_t model_rx[MODEL_LEN];
unsigned model_rx_len;
unsigned model_rx_pos;
uint8_t model_tx[MODEL_LEN];
unsigned model_tx_len;

uint32_t hal_uart_status(void) { return (model_rx_pos < model_rx_len) ? UART_RX_VALID : 0u; }

void hal_uart_write(uint8_t b) {
  if (model_tx_len < MODEL_LEN) {
    model_tx[model_tx_len++] = b;
  }
}

uint8_t hal_uart_read(void) { return model_rx[model_rx_pos++]; }
