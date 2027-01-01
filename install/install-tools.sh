#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# install-tools.sh: installs every tool qa-kit needs, at the versions of
# qa-kit/ci/pins.env (the same pins CI uses), for one user, no sudo. Ubuntu
# 24.04 or later, also in WSL. Safe to run again: a tool already at its pin is
# kept (FORCE=1 installs it again). Every download is SHA-256 checked; a
# source build checks out its pinned commit.
#
# usage:  bash install/install-tools.sh                 every tool step, then check
#         bash install/install-tools.sh verilator lint  some steps
#         bash install/install-tools.sh check           versions against the pins
#         bash install/install-tools.sh apt             the apt packages missing
#         bash install/install-tools.sh apt-install     install them (sudo, shown first)
#         bash install/install-tools.sh verify [name]   download and check the SHA-256s only
#         DRY_RUN=1 bash install/install-tools.sh       what would be installed
#
# Where (environment): PREFIX (default ~/.local: bin/ gets the commands, and
# Verilator installs there), OPT (default ~/opt: one directory per tool), DL
# (default $OPT/dl: downloads), JOBS (default nproc), SUITE_TOOLS (the OSS CAD
# Suite commands wrapped into $PREFIX/bin). Put $PREFIX/bin on PATH, and
# $OPT/xpack-*/bin for the firmware toolchains.
#
# OSS CAD Suite commands get exec wrappers, not symlinks: its launchers find
# their libraries from their own path, a link breaks them. A command in
# $PREFIX/bin that this script did not make is kept (FORCE=1 replaces it).

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
PINS=$HERE/../qa-kit/ci/pins.env
[ -f "$PINS" ] || { echo "install-tools.sh: no $PINS" >&2; exit 2; }
# shellcheck source=../qa-kit/ci/pins.env
. "$PINS"

PREFIX=${PREFIX:-$HOME/.local}
BIN=$PREFIX/bin
OPT=${OPT:-$HOME/opt}
DL=${DL:-$OPT/dl}
JOBS=${JOBS:-$(nproc 2>/dev/null || echo 2)}
FORCE=${FORCE:-}
DRY_RUN=${DRY_RUN:-}
SUITE=$OPT/oss-cad-suite-${OSS_CAD_SUITE_VERSION//-/}
SUITE_TOOLS=${SUITE_TOOLS:-yosys yosys-abc yosys-config yosys-filterlib yosys-smtbmc yosys-witness slang ghdl sby}
XPACK_DIR=$OPT/xpack-riscv-none-elf-gcc-$XPACK_VERSION
ARMGCC_DIR=$OPT/xpack-arm-none-eabi-gcc-$ARMGCC_VERSION
PY=$OPT/qa-kit-python
MARK="chili-qa-kit install-tools.sh"
export PATH=$BIN:$XPACK_DIR/bin:$ARMGCC_DIR/bin:$PATH

STEPS="python oss-cad-suite verilator checkrtl iverilog verible lintcrux janushdl sv2v riscv-gcc arm-gcc cppcheck"

say() { printf '\n== %s\n' "$*"; }
die() { echo "install-tools.sh: $*" >&2; exit 1; }
# a step has work to do: under DRY_RUN only say what
todo() { if [ -n "$DRY_RUN" ]; then echo "would: $*"; return 1; fi; echo "-- $*"; }
uptodate() { [ -z "$FORCE" ] && "$@" > /dev/null 2>&1; }
need() {
  local t
  for t; do command -v "$t" > /dev/null || die "$t not found: install the apt packages first (install-tools.sh apt)"; done
}

# ---- downloads: name -> URL, SHA-256, file --------------------------------------
dl_url() {
  case $1 in
    oss-cad-suite) echo "https://github.com/YosysHQ/oss-cad-suite-build/releases/download/$OSS_CAD_SUITE_VERSION/oss-cad-suite-linux-x64-${OSS_CAD_SUITE_VERSION//-/}.tgz" ;;
    verible) echo "https://github.com/chipsalliance/verible/releases/download/$VERIBLE_VERSION/verible-$VERIBLE_VERSION-linux-static-x86_64.tar.gz" ;;
    svlint) echo "https://github.com/dalance/svlint/releases/download/$SVLINT_VERSION/svlint-$SVLINT_VERSION-x86_64-lnx.zip" ;;
    lintcrux) echo "https://updates.lintcrux.app/$LINTCRUX_VERSION/lintcrux-cli-$LINTCRUX_VERSION-linux-x64.tar.gz" ;;
    janushdl) echo "https://que.no/janushdl/downloads/janushdl-$JANUSHDL_VERSION-linux-x86_64.tar.gz" ;;
    sv2v) echo "https://github.com/zachjs/sv2v/releases/download/$SV2V_VERSION/sv2v-Linux.zip" ;;
    riscv-gcc) echo "https://github.com/xpack-dev-tools/riscv-none-elf-gcc-xpack/releases/download/v$XPACK_VERSION/xpack-riscv-none-elf-gcc-$XPACK_VERSION-linux-x64.tar.gz" ;;
    arm-gcc) echo "https://github.com/xpack-dev-tools/arm-none-eabi-gcc-xpack/releases/download/v$ARMGCC_VERSION/xpack-arm-none-eabi-gcc-$ARMGCC_VERSION-linux-x64.tar.gz" ;;
    cppcheck) echo "https://github.com/cppcheck-opensource/cppcheck/archive/refs/tags/$CPPCHECK_VERSION.tar.gz" ;;
    *) return 1 ;;
  esac
}
dl_sha() {
  case $1 in
    oss-cad-suite) echo "$OSS_CAD_SUITE_SHA256" ;; verible) echo "$VERIBLE_SHA256" ;;
    svlint) echo "$SVLINT_SHA256" ;; lintcrux) echo "$LINTCRUX_SHA256" ;;
    janushdl) echo "$JANUSHDL_SHA256" ;; sv2v) echo "$SV2V_SHA256" ;;
    riscv-gcc) echo "$XPACK_SHA256" ;; arm-gcc) echo "$ARMGCC_SHA256" ;;
    cppcheck) echo "$CPPCHECK_SHA256" ;;
  esac
}
DOWNLOADS="oss-cad-suite verible svlint lintcrux janushdl sv2v riscv-gcc arm-gcc cppcheck"
dl_file() { local u; u=$(dl_url "$1") || return 1; echo "$1-${u##*/}"; }

# fetch NAME [DIR]: the download in DIR (default DL), its SHA-256 checked; a
# file that fails the check is removed. Prints the path.
fetch() {
  local d=${2:-$DL} f url sha
  url=$(dl_url "$1") || die "no download $1"
  sha=$(dl_sha "$1"); f=$d/$(dl_file "$1")
  mkdir -p "$d"
  if [ ! -f "$f" ]; then
    curl -fsSL --retry 3 --retry-all-errors -o "$f.part" "$url" || { rm -f "$f.part"; echo "download failed: $url" >&2; return 1; }
    mv "$f.part" "$f"
  fi
  if ! echo "$sha  $f" | sha256sum -c --quiet - > /dev/null 2>&1; then
    echo "SHA-256 mismatch: $f (want $sha, got $(sha256sum "$f" | cut -d' ' -f1)); removed" >&2
    rm -f "$f"; return 1
  fi
  echo "$f"
}

# ---- commands in BIN ---------------------------------------------------------
# ours: missing, a link into OPT, or a wrapper this script (or an earlier
# setup of the same kind) wrote
ours() {
  [ -e "$1" ] || [ -L "$1" ] || return 0
  if [ -L "$1" ]; then case $(readlink "$1") in "$OPT"/*|"$PY"/*) return 0 ;; esac; fi
  [ -f "$1" ] && [ "$(stat -c %s "$1")" -lt 1024 ] && grep -q -E "$MARK|exec .*/(oss-cad-suite|iverilog)[^/]*/bin/" "$1"
}
put() {  # $1 kind (link|wrap), $2 target, $3 name (default basename)
  local w=$BIN/${3:-${2##*/}}
  mkdir -p "$BIN"
  if ! ours "$w" && [ -z "$FORCE" ]; then echo "kept $w: not made by this script (FORCE=1 replaces it)"; return 0; fi
  rm -f "$w"
  if [ "$1" = link ]; then ln -s "$2" "$w"
  else printf '#!/bin/sh\n# %s\nexec "%s" "$@"\n' "$MARK" "$2" > "$w" && chmod +x "$w"; fi
}

# ---- steps -----------------------------------------------------------------------
# clang-format, clang-tidy, reuse, PeakRDL: pinned, in one venv
py_ok() {
  clang-format --version | grep -q "version $CLANG_FORMAT_VERSION" &&
    clang-tidy --version | grep -q "version $CLANG_TIDY_VERSION" &&
    reuse --version | grep -q "version $REUSE_VERSION" &&
    peakrdl --version | grep -q "$PEAKRDL_VERSION" &&
    [ "$(rdl_version)" = "$SYSTEMRDL_COMPILER_VERSION" ]
}
rdl_version() {  # systemrdl-compiler, in the Python peakrdl runs on
  local p
  p=$(head -1 "$(command -v peakrdl)" 2>/dev/null | sed -n 's/^#! *//p')
  ${p:-python3} -c 'import systemrdl; print(systemrdl.__version__)' 2>/dev/null
}
step_python() {
  say "clang-format $CLANG_FORMAT_VERSION, clang-tidy $CLANG_TIDY_VERSION, reuse $REUSE_VERSION, PeakRDL $PEAKRDL_VERSION"
  uptodate py_ok && { echo "ok, at the pins"; return; }
  todo "venv $PY with the pinned packages" || return 0
  need python3
  [ -x "$PY/bin/pip" ] || python3 -m venv "$PY" || die "python3 -m venv failed (apt: python3-venv)"
  "$PY/bin/pip" install -q --upgrade "clang-format==$CLANG_FORMAT_VERSION" "clang-tidy==$CLANG_TIDY_VERSION" \
    "reuse==$REUSE_VERSION" "peakrdl==$PEAKRDL_VERSION" "systemrdl-compiler==$SYSTEMRDL_COMPILER_VERSION"
  local t
  for t in clang-format clang-tidy reuse peakrdl; do put link "$PY/bin/$t"; done
}

step_oss_cad_suite() {
  say "OSS CAD Suite $OSS_CAD_SUITE_VERSION"
  if [ -x "$SUITE/bin/yosys" ] && [ -z "$FORCE" ]; then
    echo "ok, $SUITE"
  elif todo "download and unpack into $SUITE"; then
    need curl sha256sum tar
    local f t
    f=$(fetch oss-cad-suite) || return 1
    t=$(mktemp -d "$OPT/.suite.XXXXXX")
    tar -xzf "$f" -C "$t" && rm -rf "$SUITE" && mv "$t/oss-cad-suite" "$SUITE" && rm -rf "$t"
    echo "a new suite: run the checkrtl step again (the plugin is built for one Yosys)"
  else return 0; fi
  [ -n "$DRY_RUN" ] && return 0
  local t
  for t in $SUITE_TOOLS; do
    [ -x "$SUITE/bin/$t" ] && put wrap "$SUITE/bin/$t"
  done
  echo "wrapped into $BIN: $SUITE_TOOLS"
}

step_verilator() {
  say "Verilator $VERILATOR_REV (from the hash, not the suite's)"
  uptodate eval 'verilator --version | grep -q -- "$VERILATOR_REV"' && { echo "ok, $(command -v verilator)"; return; }
  todo "build $VERILATOR_SHA into $PREFIX" || return 0
  need git autoconf make g++ flex bison
  local S=$OPT/src/verilator
  [ -d "$S/.git" ] || git clone -q --filter=blob:none https://github.com/verilator/verilator.git "$S" || return 1
  git -C "$S" fetch -q --tags origin && git -C "$S" checkout -q "$VERILATOR_SHA" || return 1
  (unset VERILATOR_ROOT; cd "$S" && autoconf && ./configure -q --prefix="$PREFIX" > /dev/null &&
    make -j"$JOBS" > make.out 2>&1 && make install > install.out 2>&1) || { tail -20 "$S/make.out"; return 1; }
  "$PREFIX/bin/verilator" --version
}

# checkrtl (chipsalliance/uhdm2rtlil), a Yosys plugin built for the suite's
# Yosys: again after every new suite. One .so per suite, linked into its
# plugins directory, so "yosys -m checkrtl" finds it
checkrtl_want() { echo "checkrtl $CHECKRTL_SHA for $("$SUITE/bin/yosys" -V)"; }
step_checkrtl() {
  say "checkrtl $CHECKRTL_SHA for OSS CAD Suite $OSS_CAD_SUITE_VERSION"
  [ -x "$SUITE/bin/yosys" ] || { echo "no suite at $SUITE: run the oss-cad-suite step first"; [ -n "$DRY_RUN" ]; return; }
  local D=$OPT/checkrtl-$CHECKRTL_SHA/${SUITE##*/}
  uptodate eval '[ "$(cat "$D/VERSION")" = "$(checkrtl_want)" ] && [ -e "$SUITE/share/yosys/plugins/checkrtl.so" ]' &&
    { echo "ok, $D"; return; }
  todo "build into $D" || return 0
  need git cmake g++
  local S=$OPT/src/uhdm2rtlil O
  [ -d "$S/.git" ] || git clone -q --filter=blob:none https://github.com/chipsalliance/uhdm2rtlil.git "$S" || return 1
  git -C "$S" cat-file -e "$CHECKRTL_SHA^{commit}" 2> /dev/null || git -C "$S" fetch -q origin
  git -C "$S" checkout -q "$CHECKRTL_SHA" || return 1
  rm -rf "$D"; O=$D/obj; mkdir -p "$O"
  (cd "$S/src/plugins/checkrtl" &&
    cmake -DSRC="$PWD/models" -DOUT="$O/models_builtin.inc" -P models_embed.cmake > /dev/null &&
    cp -r models "$D/checkrtl_models" &&
    cmake -DYOSYS="$SUITE/bin/yosys" -DOUT="$O/yosys_built_for.inc" -P version_guard.cmake > /dev/null &&
    printf '%s\n' ./*.cc checks/*.cc | CXXFLAGS="$("$SUITE/bin/yosys-config" --cxxflags) -O2 -I$O" \
      xargs -P "$JOBS" -I{} sh -c 'g++ $CXXFLAGS -c "$1" -o "$0/$(basename "$1" .cc).o"' "$O" {} > "$D/make.out" 2>&1 &&
    g++ -shared -o "$D/checkrtl.so" "$O"/*.o) || { tail -20 "$D/make.out" 2> /dev/null; return 1; }
  rm -rf "$O"
  checkrtl_want > "$D/VERSION"
  mkdir -p "$SUITE/share/yosys/plugins"
  ln -sfn "$D/checkrtl.so" "$SUITE/share/yosys/plugins/checkrtl.so"
  "$SUITE/bin/yosys" -m checkrtl -p 'help checkrtl' | grep -q 'checkrtl \[' || { echo "checkrtl does not load"; return 1; }
  cat "$D/VERSION"
}

step_iverilog() {
  say "Icarus Verilog $IVERILOG_REV"
  local S=$OPT/src/iverilog P=$OPT/iverilog-$IVERILOG_REV t
  if uptodate eval 'iverilog -V 2>&1 | head -1 | grep -q -- "g${IVERILOG_REV:0:7}"'; then
    echo "ok, $(command -v iverilog)"; return
  elif todo "build $IVERILOG_REV into $P"; then
    need git autoconf gperf make g++ flex bison
    [ -d "$S/.git" ] || git clone -q --filter=blob:none https://github.com/steveicarus/iverilog.git "$S" || return 1
    git -C "$S" fetch -q origin && git -C "$S" checkout -q "$IVERILOG_REV" || return 1
    # make version after every checkout, or the version string stays stale
    (cd "$S" && sh autoconf.sh > /dev/null 2>&1 && ./configure -q --prefix="$P" > /dev/null &&
      make version > /dev/null && make -j"$JOBS" > make.out 2>&1 && make install > install.out 2>&1) ||
      { tail -20 "$S/make.out"; return 1; }
  else return 0; fi
  for t in iverilog vvp iverilog-vpi; do put wrap "$P/bin/$t"; done
  "$P/bin/iverilog" -V 2>&1 | head -1
}

step_verible() {
  say "Verible $VERIBLE_VERSION"
  local D=$OPT/verible-$VERIBLE_VERSION f t
  if uptodate eval 'verible-verilog-lint --version | grep -q -- "$VERIBLE_VERSION"'; then
    echo "ok, $(command -v verible-verilog-lint)"; return
  elif todo "download into $D"; then
    need curl sha256sum tar
    f=$(fetch verible) || return 1
    rm -rf "$D"; tar -xzf "$f" -C "$OPT" || return 1
  else return 0; fi
  for t in "$D"/bin/*; do put link "$t"; done
}

# LintCrux and the tools it runs beside the suite's: svlint and its own
# Verible lint, in one bin/ that goes LAST on PATH
step_lintcrux() {
  say "LintCrux $LINTCRUX_VERSION, svlint $SVLINT_VERSION"
  local T=$OPT/lintcrux-tools/bin f w
  if uptodate eval 'lintcrux --version | grep -q -- "$LINTCRUX_VERSION" &&
      svlint --version | grep -q -- "$SVLINT_VERSION"'; then
    echo "ok, $(command -v lintcrux)"; return
  elif todo "download into $T"; then
    need curl sha256sum tar unzip
    mkdir -p "$T"
    f=$(fetch lintcrux) || return 1; tar -xzf "$f" -C "$T" ./lintcrux || return 1
    f=$(fetch svlint) || return 1; unzip -q -j -o "$f" bin/svlint -d "$T" || return 1
    f=$(fetch verible) || return 1
    w=$(mktemp -d); tar -xzf "$f" -C "$w" && cp "$w/verible-$VERIBLE_VERSION/bin/verible-verilog-lint" "$T/"; rm -rf "$w"
    chmod +x "$T"/*
  else return 0; fi
  put link "$T/lintcrux"; put link "$T/svlint"
  echo "PATH for LintCrux runs: the OSS CAD Suite first, $T last"
}

step_janushdl() {
  say "JanusHDL $JANUSHDL_VERSION"
  local D=$OPT/janushdl-$JANUSHDL_VERSION-linux-x86_64 f t
  if uptodate eval 'jhdl --version | grep -q -- "$JANUSHDL_VERSION"'; then
    echo "ok, $(command -v jhdl)"; return
  elif todo "download into $D"; then
    need curl sha256sum tar
    f=$(fetch janushdl) || return 1
    rm -rf "$D"; tar -xzf "$f" -C "$OPT" || return 1
  else return 0; fi
  for t in jhdl jhdlw jhdl-lsp; do [ -x "$D/bin/$t" ] && put link "$D/bin/$t"; done
  return 0
}

step_sv2v() {
  say "sv2v $SV2V_VERSION"
  local D=$OPT/sv2v-$SV2V_VERSION f
  if uptodate eval 'sv2v --version | grep -q -- "$SV2V_VERSION"'; then
    echo "ok, $(command -v sv2v)"; return
  elif todo "download into $D"; then
    need curl sha256sum unzip
    f=$(fetch sv2v) || return 1
    mkdir -p "$D" && unzip -q -j -o "$f" sv2v-Linux/sv2v -d "$D" && chmod +x "$D/sv2v" || return 1
  else return 0; fi
  put link "$D/sv2v"
}

xpack_step() {  # $1 download name, $2 dir, $3 gcc
  local f
  if uptodate test -x "$2/bin/$3"; then echo "ok, $2"
  elif todo "download into $2"; then
    need curl sha256sum tar
    f=$(fetch "$1") || return 1
    tar -xzf "$f" -C "$OPT" || return 1
  else return 0; fi
  echo "PATH: $2/bin"
}
step_riscv_gcc() { say "xPack riscv-none-elf-gcc $XPACK_VERSION"; xpack_step riscv-gcc "$XPACK_DIR" riscv-none-elf-gcc; }
step_arm_gcc() { say "xPack arm-none-eabi-gcc $ARMGCC_VERSION"; xpack_step arm-gcc "$ARMGCC_DIR" arm-none-eabi-gcc; }

step_cppcheck() {
  say "cppcheck $CPPCHECK_VERSION"
  local D=$OPT/cppcheck-$CPPCHECK_VERSION f w
  uptodate eval 'cppcheck --version | grep -q "Cppcheck $CPPCHECK_VERSION"' && { echo "ok, $(command -v cppcheck)"; return; }
  todo "build into $D" || return 0
  need curl sha256sum tar cmake g++
  f=$(fetch cppcheck) || return 1
  w=$(mktemp -d)
  (tar -xzf "$f" -C "$w" &&
    cmake -S "$w/cppcheck-$CPPCHECK_VERSION" -B "$w/build" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$D" -DFILESDIR="$D/share/cppcheck" > /dev/null &&
    cmake --build "$w/build" -j"$JOBS" > "$w/make.out" 2>&1 && cmake --install "$w/build" > /dev/null) ||
    { tail -20 "$w/make.out"; rm -rf "$w"; return 1; }
  rm -rf "$w"
  put link "$D/bin/cppcheck"
}

# ---- apt (the root part: listed, or installed with sudo on request) ----------------
apt_list() {  # $1 required|optional
  awk -v want="$1" '/^\[optional\]/ { sect = "optional"; next }
       { sub(/#.*/, ""); gsub(/[ \t]/, "") }
       NF && (sect ? sect : "required") == want' "$HERE/packages-apt.txt"
}
apt_missing() {
  local p
  for p in $(apt_list "$1"); do
    dpkg-query -W -f '${Status}' "$p" 2> /dev/null | grep -q 'install ok installed' || echo "$p"
  done
}
step_apt() {
  say "apt packages (install/packages-apt.txt)"
  command -v dpkg-query > /dev/null || { echo "not a Debian/Ubuntu system: install the equivalents of install/packages-apt.txt"; return 0; }
  local req opt
  req=$(apt_missing required | tr '\n' ' '); opt=$(apt_missing optional | tr '\n' ' ')
  [ -n "${req// /}" ] && echo "missing: $req" || echo "required: all installed"
  [ -n "${opt// /}" ] && echo "optional, missing: $opt" || echo "optional: all installed"
  [ -n "${req// /}" ] && echo "install with:  sudo apt-get install -y $req  (or: install-tools.sh apt-install)"
  [ -n "${opt// /}" ] && echo "the optional ones too:  WITH_OPTIONAL=1 install-tools.sh apt-install"
  return 0
}
step_apt_install() {
  say "apt-get install (sudo)"
  local pk
  pk=$(apt_missing required | tr '\n' ' ')
  [ -n "${WITH_OPTIONAL:-}" ] && pk="$pk $(apt_missing optional | tr '\n' ' ')"
  [ -n "${pk// /}" ] || { echo "nothing to install"; return 0; }
  echo "running: sudo apt-get install -y $pk"
  todo "sudo apt-get install" || return 0
  # shellcheck disable=SC2086
  sudo apt-get update -q && sudo apt-get install -y $pk
}

# ---- verify: every download against its SHA-256, in a temporary directory ----------
step_verify() {
  say "downloads against their SHA-256"
  local d n bad=0
  d=$(mktemp -d)
  for n in ${VERIFY:-$DOWNLOADS}; do
    if fetch "$n" "$d" > /dev/null; then echo "ok   $n"; else echo "FAIL $n"; bad=$((bad + 1)); fi
    rm -f "$d"/*
  done
  rm -rf "$d"
  return $bad
}

# ---- check: the versions found against the pins ---------------------------------------
step_check() {
  say "versions against qa-kit/ci/pins.env (PATH: $BIN first)"
  local n=0
  row() {  # tool, pin, found, ok(0/1)
    local st=ok
    if [ -z "$3" ]; then st=MISSING; n=$((n + 1)); elif [ "$4" != 0 ]; then st=DIFF; n=$((n + 1)); fi
    printf '%-20s %-24s %-8s %s\n' "$1" "$2" "$st" "${3:-}"
  }
  ver() { "$@" 2>&1 | grep -m1 -E '[0-9]+\.[0-9]+' ; }
  has() { printf '%s' "$1" | grep -q -- "$2"; echo $?; }
  local v d
  v=$(ver verilator --version); row verilator "$VERILATOR_REV" "$v" "$(has "$v" "$VERILATOR_REV")"
  d=$(yosys-config --datdir 2> /dev/null); v=$(cat "$d/../../VERSION" 2> /dev/null)
  row "OSS CAD Suite" "$OSS_CAD_SUITE_VERSION" "${v:+$v ($(yosys -V 2> /dev/null | cut -c1-30))}" "$(has "$v" "${OSS_CAD_SUITE_VERSION//-/}")"
  v=$(cat "$(dirname "$(readlink -f "$d/plugins/checkrtl.so" 2> /dev/null)")/VERSION" 2> /dev/null)
  row checkrtl "$CHECKRTL_SHA" "${v:0:60}" "$([ "$v" = "checkrtl $CHECKRTL_SHA for $(yosys -V 2> /dev/null)" ] && echo 0 || echo 1)"
  v=$(command -v iverilog > /dev/null && iverilog -V 2>&1 | head -1); row iverilog "$IVERILOG_REV" "$v" "$(has "$v" "g${IVERILOG_REV:0:7}")"
  v=$(ver verible-verilog-lint --version); row verible "$VERIBLE_VERSION" "$v" "$(has "$v" "$VERIBLE_VERSION")"
  v=$(ver svlint --version); row svlint "$SVLINT_VERSION" "${v:0:40}" "$(has "$v" "$SVLINT_VERSION")"
  v=$(ver lintcrux --version); row lintcrux "$LINTCRUX_VERSION" "$v" "$(has "$v" "$LINTCRUX_VERSION")"
  v=$(ver jhdl --version); row janushdl "$JANUSHDL_VERSION" "$v" "$(has "$v" "$JANUSHDL_VERSION")"
  v=$(ver sv2v --version); row sv2v "$SV2V_VERSION" "$v" "$(has "$v" "$SV2V_VERSION")"
  v=$(command -v riscv-none-elf-gcc); row riscv-none-elf-gcc "$XPACK_VERSION" "$v" "$(has "$v" "$XPACK_VERSION")"
  v=$(command -v arm-none-eabi-gcc); row arm-none-eabi-gcc "$ARMGCC_VERSION" "$v" "$(has "$v" "$ARMGCC_VERSION")"
  v=$(ver cppcheck --version); row cppcheck "$CPPCHECK_VERSION" "$v" "$(has "$v" "Cppcheck $CPPCHECK_VERSION")"
  v=$(clang-format --version 2>&1 | grep -m1 version); row clang-format "$CLANG_FORMAT_VERSION" "$v" "$(has "$v" "version $CLANG_FORMAT_VERSION")"
  v=$(clang-tidy --version 2>&1 | grep -m1 version); row clang-tidy "$CLANG_TIDY_VERSION" "$v" "$(has "$v" "version $CLANG_TIDY_VERSION")"
  v=$(ver reuse --version); row reuse "$REUSE_VERSION" "$v" "$(has "$v" "version $REUSE_VERSION")"
  v=$(ver peakrdl --version); row peakrdl "$PEAKRDL_VERSION" "$v" "$(has "$v" "$PEAKRDL_VERSION")"
  v=$(rdl_version); row systemrdl-compiler "$SYSTEMRDL_COMPILER_VERSION" "$v" "$([ "$v" = "$SYSTEMRDL_COMPILER_VERSION" ] && echo 0 || echo 1)"
  printf '%-20s %-24s %s\n' python3 - "$(python3 --version 2>&1)"
  printf '%-20s %-24s %s\n' gcc "(host suites)" "$(gcc --version 2>&1 | head -1)"
  printf '%-20s %-24s %s\n' valgrind "(optional)" "$(valgrind --version 2> /dev/null || echo -)"
  printf '%-20s %-24s %s\n' shellcheck "(optional)" "$(shellcheck --version 2> /dev/null | sed -n 's/^version: //p' | grep . || echo -)"
  echo "check: $n tool(s) missing or off their pin"
  # a dry run installs nothing, so what is missing is expected: report only
  [ -z "$DRY_RUN" ] || { [ "$n" = 0 ] || echo "check: dry run, not a failure"; return 0; }
  return $n
}

step_help() { sed -n '6,28p' "$0" | sed 's/^# \{0,1\}//'; echo; echo "tool steps: $STEPS"; echo "downloads: $DOWNLOADS"; }

# ---- main ---------------------------------------------------------------------------
args=("$@")
[ ${#args[@]} -gt 0 ] || read -r -a args <<< "apt $STEPS check"
if [ "${args[0]}" = verify ]; then
  [ ${#args[@]} -gt 1 ] && VERIFY="${args[*]:1}"
  args=(verify)
fi
[ -n "$DRY_RUN" ] || mkdir -p "$OPT" "$BIN" || die "cannot create $OPT or $BIN"
failed=""
for s in "${args[@]}"; do
  f=step_${s//-/_}
  declare -F "$f" > /dev/null || die "unknown step $s (steps: apt apt-install $STEPS verify check help)"
  ( "$f" ); rc=$?
  [ $rc -eq 0 ] || failed="$failed $s"
done
echo
if [ -n "$failed" ]; then echo "install-tools.sh: failed:$failed"; exit 1; fi
echo "install-tools.sh: done"
