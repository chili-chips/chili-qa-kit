// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
#ifndef HAL_MODEL_H
#define HAL_MODEL_H

#include "hal.h"

#define MODEL_LEN 64u

extern uint8_t model_rx[MODEL_LEN];
extern unsigned model_rx_len;
extern unsigned model_rx_pos;
extern uint8_t model_tx[MODEL_LEN];
extern unsigned model_tx_len;

#endif
