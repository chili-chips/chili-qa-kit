# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# qa-kit example: the target build (riscv-none-elf-gcc). run-fw-qa.sh calls it
# per level: make -f fw.mk BLD=<dir> OPT=<level> XCFLAGS=<warnings>
CROSS   ?= riscv-none-elf-
OPT     ?= -Os
BLD     ?= build/fw
XCFLAGS ?= -Wall -Wextra
# -fno-tree-loop-distribute-patterns: no memset/memcpy calls (no libc here)
CFLAGS   = -march=rv32i_zicsr -mabi=ilp32 -std=gnu11 $(OPT) -ffreestanding -nostdlib \
           -fno-tree-loop-distribute-patterns $(XCFLAGS) -Isrc
# one RAM for code and data, by design
LDFLAGS  = -T link.ld -Wl,--no-warn-rwx-segments
SRCS     = src/start.c src/main.c src/uart.c src/ring.c src/hal_mmio.c

$(BLD)/fw.elf: $(SRCS) $(wildcard src/*.h) link.ld
	@mkdir -p $(BLD)
	$(CROSS)gcc $(CFLAGS) $(LDFLAGS) $(SRCS) -o $@
