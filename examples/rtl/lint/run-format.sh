#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# qa-kit example: format rtl/ in the house style (qa-kit/format/format-lib.sh).
#
# usage:  bash lint/run-format.sh            format in place
#         bash lint/run-format.sh --check    report only; exit 1 if any file differs

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
FILES=("$ROOT/rtl/blinky.sv")
HDL=("${FILES[@]}")
. "${QA_KIT:-$ROOT/qa-kit}/format/format-lib.sh" "$@"
