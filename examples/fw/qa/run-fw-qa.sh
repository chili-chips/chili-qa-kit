#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# qa-kit example: the firmware QA of src/ (qa-kit/fw/fw-qa-lib.sh does the
# work; this file is the repo's configuration of it).
#
# usage:  bash qa/run-fw-qa.sh           lite: format cppcheck tidy build size reuse
#         bash qa/run-fw-qa.sh heavy     host suites plain and ASan+UBSan, -O levels
#         QA_KIT=<chili-qa-kit>/qa-kit bash qa/run-fw-qa.sh   a kit elsewhere

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
. "${QA_KIT:-$REPO/qa-kit}/fw/fw-qa-lib.sh"

# lite: the static checks on our target sources
FW_SRCS="src/start.c src/main.c src/uart.c src/ring.c src/hal_mmio.c"
FW_CFLAGS="-Isrc"
FW_TIDY_ARGS="-march=rv32i_zicsr -mabi=ilp32 -std=gnu11 -ffreestanding"
FW_SYSROOT_GCC_ARGS="-march=rv32i_zicsr -mabi=ilp32"
FW_CPPCHECK_ARGS="--platform=unix32"

# the target build, per level (lite: Os O1 O2; heavy: O0 too); warnings fail
FW_BUILD='make -s -f fw.mk BLD="$FW_BLD" OPT="$FW_OPT" XCFLAGS="$FW_WARN"'
FW_WERROR=1
FW_OLEVEL_ELF=fw.elf
FW_SIZE=riscv-none-elf-size
FW_SIZE_CHECKS="${OUT:-$REPO/build/qa}/build-Os/fw.elf 3072 512"

# heavy: the host suites, the hardware modelled (tests/stubs)
FW_HOST_SUITES="ring uart"
HOST_SRCS_ring="tests/ring_test.c src/ring.c"
HOST_CFLAGS_ring="-Isrc"
HOST_SRCS_uart="tests/uart_test.c src/uart.c src/ring.c tests/stubs/hal_model.c"
HOST_CFLAGS_uart="-Isrc -Itests/stubs"
# a short target run per level, compared with -Os (needs a simulator or ISS):
# FW_OLEVEL_RUN='my-iss --max-cycles 100000 "$FW_BLD/fw.elf"'
# FW_OLEVEL_SED='s/cycles=[0-9]+/cycles=N/'

fw_main "$@"
