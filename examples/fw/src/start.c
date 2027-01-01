// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example: the reset entry: stack, zeroed .bss, main.

#include <stdint.h>

extern int main(void);
extern uint32_t __bss_start[];
extern uint32_t __bss_end[];

void crt_init(void);
void _start(void) __attribute__((naked, section(".init")));

void _start(void) { __asm__ volatile("la sp, __stack_top\n\tj crt_init"); }

void crt_init(void) {
  // the two linker symbols bound one section: a false finding
  // cppcheck-suppress comparePointers
  for (uint32_t *p = __bss_start; p < __bss_end; p++) {
    *p = 0;
  }
  (void)main();
  for (;;) {
  }
}
