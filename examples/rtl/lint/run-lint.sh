#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# qa-kit example: the lint of rtl/ (qa-kit/lint/lint-lib.sh does the work;
# this file is the repo's configuration of it).
#
# usage:  bash lint/run-lint.sh [phase ...]    default: every phase
#         QA_KIT=<chili-qa-kit>/qa-kit bash lint/run-lint.sh   a kit elsewhere

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
. "${QA_KIT:-$REPO/qa-kit}/lint/lint-lib.sh"

LINT_RTL=rtl
LINT_VIEWS=chip
LINT_TOPS=${LINT_TOPS-blinky}
CHIP_TOPS=blinky

# the files of a top, in compile order; our own RTL
top_rtl() { echo "$1/blinky.sv"; }
own_rtl() { echo "$1/blinky.sv"; }

lint_main "$@"
