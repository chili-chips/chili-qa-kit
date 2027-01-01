/* SPDX-FileCopyrightText: 2026 Chili.CHIPS */
/* SPDX-License-Identifier: BSD-3-Clause */
/* qa-kit example: 4 KB of RAM for code, data and stack */
MEMORY { RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 4K }
SECTIONS {
  .text : { *(.init) *(.text*) *(.rodata*) *(.srodata*) } > RAM
  .data : { *(.data*) *(.sdata*) } > RAM
  .bss : { __bss_start = .; *(.bss*) *(.sbss*) *(COMMON) . = ALIGN(4); __bss_end = .; } > RAM
  __stack_top = ORIGIN(RAM) + LENGTH(RAM);
}
