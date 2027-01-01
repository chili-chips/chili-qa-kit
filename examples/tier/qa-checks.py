# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# qa-kit example: the check list of the tier runner (qa-kit/tier/qa.py), for
# this kit's examples/. A repo keeps its own at qa-checks.py, next to qa-kit/,
# with its own paths (lint/run-lint.sh, qa/run-fw-qa.sh, ...):
#   python3 qa-kit/tier/qa.py fast --checks examples/tier/qa-checks.py
#   python3 qa-kit/tier/qa.py doctor --checks examples/tier/qa-checks.py
# checks(tier, out): the checks in run order; full starts with fast. out is
# the result folder: quote it (shlex.quote) in every command.

import shlex

import qa
from qa import Check

KIT = 'QA_KIT="$PWD/qa-kit"'      # the examples use the kit of this checkout
LINT_TOOLS = ("verilator", "yosys", "yosys-config", "slang", "verible-verilog-lint")
FW_TOOLS = ("riscv-none-elf-gcc", "cppcheck", "clang-tidy", "clang-format")

# tools of the repo's own, for the doctor (examples: a vendor tool installed
# on Windows, found from WSL; optional, so they are listed, not counted)
DOCTOR = [
    {"name": "gw_sh", "commands": ("gw_sh", "gw_sh.exe"), "search": ("{win}/Gowin/Gowin_V*/IDE/bin",),
     "kind": "path", "path_re": r"Gowin_V([\d.]+)_x64", "want": "1.9.12.04",
     "probe": {"stdin": "puts QA_OK\nexit\n", "expect": r"^QA_OK$"}, "optional": True},
    {"name": "wavecrux", "commands": ("wavecrux", "wavecrux_pro.exe"), "env": "WAVECRUX",
     "search": ("{win}/Program Files/WaveCrux",), "kind": "exe", "want": "2.0.0", "optional": True},
]


def checks(tier, out):
    q = shlex.quote(str(out))
    fast = [
        Check("kit-selftest", "bash qa-kit/tests/run-tests.sh", ("git", "flock"),
              (r"^PASS=\d+ FAIL=0 ",), (r"^FAIL ",), timeout=900),
        Check("check-list", "python3 qa-kit/tier/qa.py list --checks examples/tier/qa-checks.py", ("python3",),
              (r"^list: 0 problem",), (r"^problem: ",), timeout=120),
        Check("hygiene", "HYGIENE_PATH_OK='^$' bash qa-kit/hygiene/run-hygiene.sh", ("git", "reuse"),
              timeout=600, **qa.HYGIENE),
        Check("pins", "bash qa-kit/ci/check-pins.sh", (), timeout=120, **qa.PINS),
        Check("format", f"{KIT} bash examples/rtl/lint/run-format.sh --check",
              ("verible-verilog-format", "verible-verilog-syntax"), timeout=600, **qa.FORMAT),
        Check("fw-lite", f"OUT={q}/fw-lite {KIT} bash examples/fw/qa/run-fw-qa.sh lite", FW_TOOLS,
              own=qa.fw("lite"), timeout=1800),
    ]
    if tier == "fast":
        return fast
    return fast + [
        # every phase; checkrtl needs its plugin (CHECKRTL=<checkrtl.so>, or Yosys' plugins folder)
        Check("lint", f"{KIT} bash examples/rtl/lint/run-lint.sh", LINT_TOOLS, own=qa.lint(),
              probe='[ -n "${CHECKRTL:-}" ] || test -f "$(yosys-config --datdir)/plugins/checkrtl.so"',
              probe_reason="checkrtl plugin not installed (CHECKRTL=<checkrtl.so>)", timeout=1800),
        Check("fw-heavy", f"OUT={q}/fw-heavy {KIT} bash examples/fw/qa/run-fw-qa.sh heavy",
              ("riscv-none-elf-gcc", "gcc"), own=qa.fw("host", "host-san", "olevels"), heavy=True, timeout=3600),
    ]
