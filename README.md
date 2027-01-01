<img src="0.doc/artwork/chili-qa-kit.logo.drawio.png" width="150" align="middle" alt="chili-qa-kit logo: QA on a guard's shield, with a chili pepper">

Industry-strength quality checks for RTL and C, on free and open-source tools. One copy of each check, vendored into every repo that uses it, with the same tool pins in CI and on your PC.

## What it checks

| Check | Tool | Pin | For |
|---|---|---|---|
| Tags: `/*LINT:OK*/` only on outputs, `unique`/`priority case` has a default, no `` `timescale `` | kit | | RTL |
| Lint | Verilator `--lint-only -Wall` | v5.054-659-g929d7281 | RTL |
| Loops, multiple drivers, undriven wires, latches | Yosys + slang | OSS CAD Suite 2026-12-17 | RTL |
| Control flops without reset; initial values | Yosys + kit | same | RTL |
| RAM mapping: LUT RAM vs block RAM by depth, read-first logic | Yosys `memory_libmap` + kit | same | RTL |
| I/O flops: every data pin on a flop that can sit in the I/O block | Yosys + kit | same | RTL |
| Strobes: ticks and enables are flop outputs | Yosys + kit | same | RTL |
| CDC, RDC, reset synchronisers, clock gating | checkrtl (Yosys plugin) | 80c03eb8 | RTL |
| SystemVerilog rules | slang `-Wextra` | OSS CAD Suite | RTL |
| Style | Verible lint | v0.0-4302-gc6b29d62 | RTL |
| Format: begin/end, alignment, wrapping, imports, macros | Verible format + kit | same | RTL |
| CDC, timing, methodology (optional module) | Vivado | your licence | RTL |
| New findings only, to GitHub code scanning | LintCrux (+ svlint) | 2.0.0 (v0.9.5) | RTL |
| Format | clang-format | 21.1.8 | C |
| Static analysis | cppcheck, clang-tidy | 2.19.0, 21.1.6 | C |
| Target build at -Os, -O1, -O2, warnings, size | your build, xPack GCC | 15.2.0-1 | C |
| Host suites, plain and ASan + UBSan | gcc | the distro's | C |
| Same results at every -O level | kit | | C |
| REUSE, CR line endings, local paths, AI credits, deny words | reuse + kit | 6.2.0 | all |
| CI pins match `pins.env`; Verilator built from its hash; downloads SHA-256 checked | kit | | all |

## Quick start

```sh
git clone https://github.com/chili-chips/chili-qa-kit
cd chili-qa-kit
bash install/install-tools.sh apt            # the apt packages missing
bash install/install-tools.sh                # every tool, then check
bash install/install-tools.sh check          # versions against the pins

git checkout v1.0.1
bash sync/qa-kit-sync.sh deploy ../my-repo   # copies qa-kit/ into it
```

Then in your repo: copy a config from [examples/](examples), commit `qa-kit/` with it, and run:

```sh
bash lint/run-lint.sh            # RTL lint, every phase
bash lint/run-format.sh --check  # RTL format
bash qa/run-fw-qa.sh             # C, lite
bash qa/run-fw-qa.sh heavy       # C, heavy
bash qa-kit/hygiene/run-hygiene.sh
```

Try the examples here first (the fw one needs `riscv-none-elf-gcc` on PATH):

```sh
QA_KIT=$PWD/qa-kit bash examples/rtl/lint/run-lint.sh
QA_KIT=$PWD/qa-kit bash examples/fw/qa/run-fw-qa.sh lite heavy
```

## Layout

| Path | What | Vendored |
|---|---|---|
| `qa-kit/lint/` | RTL lint engine (`lint-lib.sh`) and its phase helpers | yes |
| `qa-kit/format/` | RTL format engine (`format-lib.sh`) and helpers | yes |
| `qa-kit/fw/` | C QA engine (`fw-qa-lib.sh`), `clang-tidy.base` | yes |
| `qa-kit/hygiene/` | repo hygiene | yes |
| `qa-kit/ci/` | `pins.env`, `check-pins.sh`, `pin-verilator.py`, example workflows | yes |
| `qa-kit/lintcrux/` | `sarif-new-only.py` | yes |
| `qa-kit/tests/` | the kit's self-test | yes |
| `install/` | `install-tools.sh`, `packages-apt.txt` | no |
| `sync/` | `qa-kit-sync.sh`: vendor and compare | no |
| `examples/rtl`, `examples/fw` | a worked config of each kind | no |

A repo carries `qa-kit/` as a plain directory, so its CI needs nothing else. Edit the kit here, never a vendored copy.

## Per-repo config

Each engine is a bash library. A repo's script sets variables, sources the engine and calls it. The full list is in the header of each engine.

| Engine | Script | Main settings |
|---|---|---|
| lint | `run-lint.sh` | `top_rtl`, `own_rtl` (functions), `LINT_TOPS`, `LINT_RTL`, `LINT_VIEWS`, `LINT_DEFINES_<view>`, `CHIP_TOPS`, `RAM_FAMILIES`, `LINT_THIRD_PARTY`, `LINT_VLT`, `LINT_CHECKRTL_DATA`, `LINT_MODULES=vivado`, `LINT_EXTRA_PHASES`, hooks `lint_hook_<phase>` |
| format | `run-format.sh` | `ROOT`, `FILES`, `HDL`, `SLICE_OK_FILES`, `MACRO_OK_FILES`, `FORMAT_COLUMNS`, `FORMAT_INDENT`, `FORMAT_STEPS`, `FORMAT_REPORT_ONLY` |
| C | `run-fw-qa.sh` | `FW_SRCS`, `FW_CFLAGS` or `FW_COMPDB`, `FW_CPPCHECK_STD`, `FW_CPPCHECK_CXXSTD`, `FW_TIDY_ARGS`, `FW_BUILD`, `FW_NOFIT_RE`, `FW_WERROR`, `FW_SIZE_CHECKS`, `FW_LITE_OLEVELS`, `FW_HOST_SUITES`, `HOST_SRCS_<suite>`, `FW_OLEVEL_RUN`, `FW_OLEVEL_SED`, `FW_GATE_STEPS` |
| hygiene | CI env | `HYGIENE_REUSE`, `HYGIENE_EOL_OK`, `HYGIENE_PATH_OK`, `HYGIENE_PATH_RE_EXTRA`, `HYGIENE_DENY_RE` |

Run-time settings: `LINT_WORK` (keep the work directory), `VIEW=sim`, `LINT_ALLOW_SKIP=1` (a partial local run; ignored under CI), `OUT` (C outputs), `QA_KIT` (a kit elsewhere). The kit sets `FW_SUITE_OUT` for a Makefile host suite: its output folder.

## C QA: lite and heavy

| Level | Steps | When |
|---|---|---|
| lite | `format` `cppcheck` `tidy` `build` `size` `reuse` | every push and PR |
| heavy | `host` `host-san` `olevels` `interop`; `valgrind` on request | before a release, nightly, when firmware logic changes |

- **build** runs `FW_BUILD` once per level of `FW_LITE_OLEVELS` (default `Os O1 O2`), with `-Wall -Wextra` (`-Werror` with `FW_WERROR=1`). It prints time, warnings and size per level. A level that overflows the target memory is "does not fit" (the linker's region messages, or the build's own line: `FW_NOFIT_RE`): reported, a failure only if `FW_OLEVEL_REQUIRED` names it (default: `Os`, the shipped one). Keep -O1 and -O2 in lite while they add less than about a minute in CI; else set `FW_LITE_OLEVELS=Os`.
- **host** builds each host suite for the PC and runs it, hardware stubbed or modelled. **host-san** builds it again with `-fsanitize=address,undefined -fno-sanitize-recover=all`.
- **olevels** builds the host suites and the target at `O0 O1 O2 Os`, runs the suites and `FW_OLEVEL_RUN` (a short simulation or ISS run), and compares every output with the `-Os` one, after `FW_OLEVEL_SED`. Any difference fails, with a diff: that is undefined behaviour (an uninitialised read, strict aliasing) that one level shows and another hides.
- **interop** runs `FW_INTEROP` commands against a reference, e.g. a Python model of a protocol.
- **Gate or report:** `FW_GATE_STEPS="build host-san"` counts only those steps in the exit status; the others print `REPORT:` instead of `FAIL:`. `none` reports only: a new repo, until its findings are cleared. Default: every step gates.

Add a host suite:

```sh
FW_HOST_SUITES="ring uart"
HOST_SRCS_uart="tests/uart_test.c src/uart.c src/ring.c tests/stubs/hal_model.c"
HOST_CFLAGS_uart="-Isrc -Itests/stubs"
```

The test's exit status is the verdict. Keep the hardware behind a small interface (`hal.h`), so the host build links a model instead. A suite with a Makefile instead: name its directory, and the kit runs `make SANITIZE="<flags>" OPT="<level>" test`. The kit's `OUT` is unset for make (an `OUT ?=` would write into the kit's folder); `FW_SUITE_OUT` is the suite's own folder, one per suite, step and level: write outputs there, e.g. `B ?= $(or $(FW_SUITE_OUT),build)`.

## How to waive

| Check | Where | Format |
|---|---|---|
| lint phases | `run-lint-waivers.txt` next to `run-lint.sh` | `<phase> <regex>`, one per line, matched on one finding line |
| lint, an unused output pin | inline | `.PIN (/*LINT:OK*/)`; the tags phase rejects it on an input |
| Verilator | `LINT_VLT` in `run-lint.sh` | `lint_off -rule <RULE> -file "*<file>" -lines <n>` |
| checkrtl, a data register of third-party RTL | `LINT_CHECKRTL_DATA` in `run-lint.sh` | checkrtl `-data` patterns, e.g. `*.cpu.dmem_wdat`: data, not control (RTL of our own marks it `(* checkrtl_data *)`) |
| LUT RAM size | `lutram-allow.txt` | one regex per memory |
| LintCrux | `.lintcrux-baseline.json` | `lintcrux baseline set`; only new findings fail |
| RTL format | `run-format.sh` | `SLICE_OK_FILES`, `MACRO_OK_FILES` (file regexes) |
| RTL format, a rule not cleared yet | `run-format.sh` | `FORMAT_REPORT_ONLY="imports logic"` (of `ports ops imports logic macros`): reported, not failed; gate it once cleared |
| cppcheck | source | `// cppcheck-suppress <id>` above the line; vendor code: `--suppress=*:<dir>/*` in `FW_CPPCHECK_ARGS`; a `syntaxError` in an `#ifdef` configuration no build uses (a hook macro: `#include HOOK`): `-UHOOK` there |
| clang-tidy | source or `.clang-tidy` | `// NOLINTNEXTLINE(<check>)`; a rule off project-wide in `.clang-tidy` |
| clang-format | source | `// clang-format off` / `on` around a hand-aligned table |
| sanitizers | `FW_UBSAN_SUPP`, `FW_ASAN_SUPP`, `FW_LSAN_SUPP` | `<check>:<pattern>`; a reason comment right above each entry (the kit checks it) |
| -O level compare | `FW_OLEVEL_SED` | strip only what may differ by level: timestamps, addresses, cycle counts |
| CR line endings | `.gitattributes`, `HYGIENE_EOL_OK` | `-text` (or `binary`) for a file git keeps as is, e.g. a bitstream; a regex of files allowed CR (vendor documents) |
| local paths | `HYGIENE_PATH_OK` | regex of files allowed to have them (a tool's test fixture) |
| REUSE | `REUSE.toml` | annotations |

Rules:

- A waiver names the exact file and signal, as narrow as it goes, with its reason on the line above.
- A waiver is for a false finding or a third-party file, never to make a real finding pass.
- A tool bug: file it upstream, keep the detection, waive with the issue link.
- A skipped phase is a failure. `LINT_ALLOW_SKIP=1` accepts it for a partial local run only.
- A waiver that matches nothing is dead: remove it.

## CI

Copy the workflows from [qa-kit/ci/workflows/](qa-kit/ci/workflows) to `.github/workflows/` and adjust the paths:

| Workflow | Runs | Triggers |
|---|---|---|
| `hygiene.yml` | self-test, `check-pins.sh`, hygiene | push to main, PR; no paths-ignore: hygiene reads every file |
| `lint.yml` | `run-lint.sh`, `run-format.sh --check` | push to main, PR; docs ignored |
| `lintcrux.yml` | LintCrux gate, new findings to code scanning | push to main, PR; docs ignored |
| `fw-lite.yml` | C lite; report only (`FW_GATE_STEPS: none`) until its findings are cleared | push to main, PR; docs ignored |
| `fw-heavy.yml` | C heavy | firmware paths, weekly, by hand |

LintCrux writes every finding into its SARIF, the baselined ones too. `sarif-new-only.py` keeps only the new ones, so code scanning raises an alert on what the gate fails on; the full SARIF stays an artifact.

Every workflow runs on a push to main only, on a PR, and has `concurrency` with `cancel-in-progress`: private repos share a capped allowance of CI minutes. A `paths-ignore` may skip docs, never a file type a check reads (images a bench loads, `.txt` waivers; hygiene reads everything).

## Keeping tools in step

- `qa-kit/ci/pins.env` is the one list of pins. `install-tools.sh` installs from it; `check-pins.sh` fails a workflow that sets another value, runs the OSS CAD Suite's Verilator, or downloads without a SHA-256 check.
- `install-tools.sh check` compares your PC with the pins. Run it after every tool change.
- A new pin: change `pins.env`, the workflows, run the kit's self-test, bump `VERSION`, deploy.
- `qa-kit-sync.sh check <repos>` lists the repos whose copy is older or edited.

Versions: patch = a fix that cannot add findings; minor = a new rule or check (may add findings: run every repo before you deploy); major = a config change every repo must follow.

## Tips

- Pin every tool, in CI and locally, to the same version. A drifting pin makes results differ; a check one repo runs and another does not is a bug waiting.
- LintCrux: the OSS CAD Suite's bin first on PATH, LintCrux's own tools bin last, or its Verible hides the pinned one. Use the pinned Verilator there too.
- Rebuild checkrtl after every new OSS CAD Suite: the plugin is built for one Yosys.
- Wrap OSS CAD Suite tools with exec wrappers, not symlinks: its launchers find their libraries from their own path.
- Icarus Verilog from source: run `make version` after every `git pull`, or the version string stays stale.
- Never bend RTL or a bench to a tool bug: file it upstream, keep the detection, waive only with the issue link.
- Memory models start as X. Never initialise a RAM model to 0 to silence X: fix the RTL.
- Removing an initial value: use an async reset, never a sync one (sync is X until the first edge).
- I/O flops: one flop per pin, its output only to the pin buffer. A pin's input, output and enable flops must load on the same clock and enable, or the tool cannot pack them into the I/O block: one enable flop shared by 32 data pins stays in the fabric.
- CDC: clocks from different sources are asynchronous by default. Never add `set_clock_groups` only to quiet a tool.
- RAM by depth: LUT RAM up to 64 words on LUT4 parts (Gowin), up to 256 on LUT6 parts (Xilinx), block RAM above. The same mapping in every tool.
- C: start clang-tidy and cppcheck report-only, then gate. Reports on an MMIO access macro (null pointer, C-style cast): fix the macro, or turn the rule off once, project-wide.
- C: build at more than one -O level. Code that works at one level only has undefined behaviour.
- Serial scripts (pyserial on Windows): set the port timeout once, when it opens. Setting it on an open port reconfigures the port and can drop bytes of a reply in flight.
- WSL on Windows: strip CR from a script piped in from PowerShell. `sed -i` can fail on an SMB or NFS share: write through a temporary file. Files written from WSL on a share can end up owner-only: `chmod a+rwX` (or `qa-kit-sync.sh --share`), and set `core.fileMode=false`.
- CI minutes on private repos: run the checks locally first, push a ready branch, not every commit.
- Long jobs: run them in the background and wait for the exit. Never poll a log for a marker without a time limit and a check that the process still runs.
- Public repos: no local paths, no user names, no AI credits in commits or files. Keep private words in a deny-word file outside every repo: `qa-kit-sync.sh --deny <file> hygiene <repos>`.

## License

BSD-3-Clause, see [LICENSE](LICENSE). Every file carries its SPDX header or a `REUSE.toml` entry.

--------------------
#### End of Document
