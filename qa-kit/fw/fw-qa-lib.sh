# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# qa-kit firmware QA engine: the static checks of run-fw-qa.sh, one copy for
# every repo with C/C++. The repo's run-fw-qa.sh sets the configuration,
# defines its own steps (do_build, do_host, ...), sources this file and calls
# fw_main "$@". Kit steps:
#   cppcheck  cppcheck on FW_SRCS (or FW_COMPDB), our code only
#   tidy      clang-tidy on FW_SRCS (or FW_COMPDB), the repo's .clang-tidy
#             (qa-kit/fw/clang-tidy.base is the common set); any warning fails
#   format    clang-format: FW_FORMAT=gate checks FW_FORMAT_FILES whole,
#             FW_FORMAT=report reports the lines changed since BASE (a code
#             base whose hand-aligned tables clang-format would undo)
#   size      FW_SIZE_CHECKS: "<elf> <max text> <max data+bss>" per line,
#             bytes (riscv-none-elf-size / arm-none-eabi-size: FW_SIZE)
#   reuse     reuse lint, when the repo has REUSE.toml
#
# Configuration:
#   REPO                the repository
#   FW_SRCS             our sources (paths relative to FW_DIR)
#   FW_DIR              where they are (default REPO)
#   FW_CFLAGS           compile flags for the analysers: -D, -I, -isystem
#   FW_COMPDB           a compile_commands.json instead of FW_SRCS/FW_CFLAGS
#   FW_TIDY_TARGET      clang target (default riscv32-unknown-elf) and
#   FW_TIDY_ARGS        its extra arguments (-march=... -mabi=...)
#   FW_SYSROOT_GCC      cross gcc whose include dirs clang-tidy gets
#                       (default riscv-none-elf-gcc)
#   FW_SYSROOT_GCC_ARGS its -march/-mcpu flags (the multilib)
#   FW_SYSINC_DROP      include dirs left out, a regex (default gcc's own
#                       include and include-fixed: clang has its own)
#   FW_CPPCHECK_STD     cppcheck --std (default c99; c++11 for C built as C++)
#   FW_CPPCHECK_ARGS    extra cppcheck arguments (--platform, -D, suppressions
#                       of vendor paths: --suppress=*:<dir>/*)
#   FW_FORMAT           gate (default) or report
#   FW_FORMAT_FILES     the files of the format gate (default FW_SRCS)
#   FW_STEPS            the default steps (default: the kit's and the repo's
#                       do_* functions in FW_STEPS order)
#   OUT                 outputs (default REPO/build/qa)
# Pinned tools: cppcheck 2.19.0, clang-tidy 21.1.6, clang-format 21.1.8,
# reuse 6.2.0 (qa-kit/ci/pins.env). Exit code: number of failed steps.

KIT_FW=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

fw_fails=""; fw_nfail=0
fail() { fw_fails="$fw_fails${fw_fails:+;} $1"; fw_nfail=$((fw_nfail + 1)); echo "FAIL: $1"; }

# the version a tool must have (pins.env), or a FAIL: another version reports
# other findings
fw_pin() {  # $1 tool, $2 its --version line pattern
  local v
  v=$("$1" --version 2>&1 | head -3)
  printf '%s\n' "$v" | grep -q -- "$2" || { fail "$1: need $2, found: $(printf '%s' "$v" | head -1)"; return 1; }
  printf '%s\n' "$v" | head -1
}

fw_sysinc() {  # the cross compiler's include directories, as -isystem args
  local gcc=${FW_SYSROOT_GCC:-riscv-none-elf-gcc}
  command -v "$gcc" >/dev/null || return 0
  echo | "$gcc" ${FW_SYSROOT_GCC_ARGS:-} -E -Wp,-v - 2>&1 |
    sed -n 's/^ \(\/.*include[^ ]*\)$/\1/p' | grep -v -E "${FW_SYSINC_DROP:-/lib/gcc/[^/]+/[^/]+/include(-fixed)?$}" | sed 's/^/-isystem /' | tr '\n' ' '
}

# one cppcheck run, FAIL as $1 (a repo with several builds calls it per build
# with its FW_SRCS/FW_CFLAGS: do_cppcheck() { for c in A B; do FW_CFLAGS=... fw_cppcheck "cppcheck $c"; done; })
fw_cppcheck() {
  local label=${1:-cppcheck} tag src
  tag=${label// /-}
  if [ -n "${FW_COMPDB:-}" ]; then src="--project=$FW_COMPDB"; else src="${FW_CFLAGS:-} ${FW_SRCS:-}"; fi
  [ -n "${src// /}" ] || { fail "$label: no FW_SRCS or FW_COMPDB"; return; }
  mkdir -p "$OUT/$tag"
  # off everywhere: variableScope (declarations at the top of a block, house
  # style) and the const hints (vendor calls take non-const handles)
  # shellcheck disable=SC2086
  (cd "${FW_DIR:-$REPO}" && cppcheck -q -j"$(nproc)" --std="${FW_CPPCHECK_STD:-c99}" --inline-suppr --error-exitcode=1 \
    --enable=warning,style,performance,portability \
    --suppress=missingIncludeSystem --suppress=variableScope --suppress=constParameterPointer \
    --suppress=constVariablePointer --suppress=constVariable \
    --cppcheck-build-dir="$OUT/$tag" ${FW_CPPCHECK_ARGS:-} \
    --template='{file}:{line}: {severity}: {message} [{id}]' $src) 2>&1 | tee "$OUT/$tag.txt"
  [ "${PIPESTATUS[0]}" -eq 0 ] || fail "$label"
}

do_cppcheck() {
  fw_pin cppcheck "Cppcheck ${CPPCHECK_VERSION:-2.19.0}" || return
  fw_cppcheck cppcheck
}

# one clang-tidy run, FAIL as $1 (per build, as fw_cppcheck)
fw_tidy() {
  local label=${1:-tidy} tag rc
  tag=${label// /-}
  if [ -n "${FW_COMPDB:-}" ]; then
    # shellcheck disable=SC2046
    (cd "${FW_DIR:-$REPO}" && clang-tidy -quiet -p "$(dirname "$FW_COMPDB")" \
      --extra-arg-before=--target="${FW_TIDY_TARGET:-riscv32-unknown-elf}" \
      $(for a in $(fw_sysinc); do [ "$a" = -isystem ] && continue; echo "--extra-arg=-isystem$a"; done) \
      ${FW_SRCS:-$(python3 -c 'import json,sys; print(" ".join(e["file"] for e in json.load(open(sys.argv[1]))))' "$FW_COMPDB")}) \
      > "$OUT/$tag.txt" 2>&1
    rc=$?
  else
    [ -n "${FW_SRCS:-}" ] || { fail "$label: no FW_SRCS"; return; }
    # shellcheck disable=SC2086
    (cd "${FW_DIR:-$REPO}" && clang-tidy -quiet $FW_SRCS -- --target="${FW_TIDY_TARGET:-riscv32-unknown-elf}" \
      ${FW_TIDY_ARGS:-} ${FW_CFLAGS:-} $(fw_sysinc)) > "$OUT/$tag.txt" 2>&1
    rc=$?
  fi
  grep -v ' warnings\? generated\.$' "$OUT/$tag.txt"
  [ $rc -eq 0 ] && ! grep -q -E ': (warning|error):' "$OUT/$tag.txt" || fail "$label"
}

do_tidy() {
  fw_pin clang-tidy "version ${CLANG_TIDY_VERSION:-21.1.6}" >/dev/null || return
  fw_tidy tidy
}

do_format() {
  fw_pin clang-format "version ${CLANG_FORMAT_VERSION:-21.1.8}" || return
  local f n
  if [ "${FW_FORMAT:-gate}" = report ]; then
    # shellcheck disable=SC2086
    (cd "${FW_DIR:-$REPO}" && git clang-format --binary "$(command -v clang-format)" --diff "${BASE:-HEAD}" -- \
      ${FW_FORMAT_FILES:-$FW_SRCS}) > "$OUT/format.diff" 2>/dev/null
    n=$(grep -c '^-[^-]' "$OUT/format.diff")
    echo "format: $n changed lines differ from .clang-format since ${BASE:-HEAD} (report only, $OUT/format.diff)"
    return
  fi
  : > "$OUT/format.diff"
  for f in ${FW_FORMAT_FILES:-$FW_SRCS}; do
    (cd "${FW_DIR:-$REPO}" && clang-format "$f" | diff -u "$f" -) >> "$OUT/format.diff"
  done
  if [ -s "$OUT/format.diff" ]; then
    n=$(grep -c '^+++ ' "$OUT/format.diff")
    cat "$OUT/format.diff"; fail "format ($n file(s) differ from .clang-format)"
  else echo "ok   the files match .clang-format"; fi
}

do_size() {
  [ -n "${FW_SIZE_CHECKS:-}" ] || { echo "size: no FW_SIZE_CHECKS"; return; }
  local elf text data line t d b
  while read -r elf text data; do
    [ -n "$elf" ] || continue
    [ -f "$elf" ] || { fail "size: no $elf (build first)"; continue; }
    line=$("${FW_SIZE:-riscv-none-elf-size}" "$elf" | tail -1) || { fail "size: $elf"; continue; }
    read -r t d b _ <<< "$line"
    printf '%-40s text %6d (max %s)  data+bss %6d (max %s)\n' "${elf##*/}" "$t" "$text" $((d + b)) "$data"
    [ "$t" -le "$text" ] && [ $((d + b)) -le "$data" ] || fail "size: ${elf##*/} over budget"
  done <<< "$FW_SIZE_CHECKS"
}

do_reuse() {
  if [ ! -f "$REPO/REUSE.toml" ]; then echo "reuse: skipped, no REUSE.toml"; return; fi
  (cd "$REPO" && reuse lint -q) || { (cd "$REPO" && reuse lint | tail -20); fail reuse; }
}

fw_main() {
  set -u
  : "${OUT:=$REPO/build/qa}"
  mkdir -p "$OUT"
  local s
  for s in ${@:-${FW_STEPS:-cppcheck tidy format reuse}}; do
    declare -F "do_$s" >/dev/null || { fail "unknown step $s"; continue; }
    printf '\n== %s\n' "$s"
    "do_$s"
  done
  echo
  if [ -n "$fw_fails" ]; then echo "FW QA failed:$fw_fails"; else echo "FW QA passed"; fi
  exit "$fw_nfail"
}

# -----------------------------------------------------------------------------
# qa-kit: shared QA scripts of the Chili.CHIPS repos (see qa-kit/VERSION).
# Edit it in github.com/chili-chips/chili-qa-kit, never in a vendored copy;
# its sync/qa-kit-sync.sh deploys it.
# -----------------------------------------------------------------------------
