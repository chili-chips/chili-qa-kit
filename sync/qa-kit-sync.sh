#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# qa-kit-sync.sh: vendor chili-qa-kit's qa-kit/ into repos and keep the copies
# equal. Each repo commits its copy at qa-kit/, so its CI needs nothing else.
#
# usage:  bash sync/qa-kit-sync.sh [options] <command> [repo ...]
# commands:
#   check     report each repo whose qa-kit/ differs from the kit: another
#             VERSION, or "edited" (a file changed in the copy: move the
#             change into chili-qa-kit, tag a new version, deploy again)
#   deploy    copy the kit into each repo's qa-kit/ (working tree only:
#             review with git diff, commit per repo)
#   pins      qa-kit/ci/check-pins.sh on each repo's workflows
#   hygiene   qa-kit/hygiene/run-hygiene.sh on each repo, with this machine's
#             path names and the deny words
# options:
#   --ref <tag>       the kit of that tag or commit (git archive), not the
#                     working tree; e.g. --ref v1.0.0
#   --deny <file>     deny words for the hygiene deny check: one extended
#                     regex per line, '#' comments; keep the file outside
#                     every repo (names that must not reach a public repo)
#   --private <names> repos (directory names, space separated) that skip the
#                     deny check: private repos may name private things
#   --share           deploy: chmod -R a+rwX the copy (a network share written
#                     from WSL: files can end up writable by their owner only)
# repos: paths as arguments, else QA_KIT_REPOS (space or newline separated).
# Environment: QA_KIT_REPOS, QA_KIT_REF, QA_KIT_DENY, QA_KIT_PRIVATE,
# QA_KIT_PATH_RE (this machine's local path names, a regex added to the
# hygiene paths check, e.g. a share's name). Exit status: the number of repos
# that are out of sync or fail.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
TOP=$(cd "$HERE/.." && pwd)
REF=${QA_KIT_REF:-}
DENY_FILE=${QA_KIT_DENY:-}
PRIVATE=${QA_KIT_PRIVATE:-}
SHARE=0

usage() { sed -n '7,32p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
while [ $# -gt 0 ]; do
  case $1 in
    --ref) REF=${2:?--ref needs a tag}; shift 2 ;;
    --deny) DENY_FILE=${2:?--deny needs a file}; shift 2 ;;
    --private) PRIVATE=${2?--private needs names}; shift 2 ;;
    --share) SHARE=1; shift ;;
    -h|--help) usage ;;
    -*) echo "qa-kit-sync: unknown option $1" >&2; usage ;;
    *) break ;;
  esac
done
cmd=${1:-}; shift || true
case $cmd in check|deploy|pins|hygiene) ;; *) usage ;; esac
# shellcheck disable=SC2206
REPOS=("$@")
# shellcheck disable=SC2206
[ ${#REPOS[@]} -gt 0 ] || REPOS=(${QA_KIT_REPOS:-})
[ ${#REPOS[@]} -gt 0 ] || { echo "qa-kit-sync: no repos (arguments or QA_KIT_REPOS)" >&2; exit 2; }

# the kit: this checkout's qa-kit/, or a tag's
KIT=$TOP/qa-kit
TMP=""
if [ -n "$REF" ]; then
  TMP=$(mktemp -d) || exit 2
  trap 'rm -rf "$TMP"' EXIT
  git -C "$TOP" archive "$REF" qa-kit | tar -x -C "$TMP" || { echo "qa-kit-sync: no qa-kit/ at $REF" >&2; exit 2; }
  KIT=$TMP/qa-kit
fi
[ -f "$KIT/VERSION" ] || { echo "qa-kit-sync: no kit at $KIT" >&2; exit 2; }
V=$(cat "$KIT/VERSION")

DENY_RE=""
if [ -n "$DENY_FILE" ]; then
  [ -f "$DENY_FILE" ] || { echo "qa-kit-sync: no deny file $DENY_FILE" >&2; exit 2; }
  DENY_RE=$(grep -v -E '^[[:space:]]*(#|$)' "$DENY_FILE" | paste -sd'|')
fi

kit_hash() {  # a hash per file, paths relative to the kit
  (cd "$1" && find . -type f ! -path '*/__pycache__/*' -print0 | sort -z | xargs -0 sha256sum)
}

bad=0
for r in "${REPOS[@]}"; do
  r=${r%/}; n=${r##*/}
  [ -d "$r/.git" ] || [ -f "$r/.git" ] || { printf '%-22s not a git repo: %s\n' "$n" "$r"; bad=$((bad + 1)); continue; }
  case $cmd in
    check)
      if [ ! -f "$r/qa-kit/VERSION" ]; then printf '%-22s no qa-kit/\n' "$n"; bad=$((bad + 1)); continue; fi
      v=$(cat "$r/qa-kit/VERSION")
      d=$(diff <(kit_hash "$KIT") <(kit_hash "$r/qa-kit") | grep -c '^[<>]')
      if [ "$v" != "$V" ]; then printf '%-22s %s (kit %s)\n' "$n" "$v" "$V"; bad=$((bad + 1))
      elif [ "$d" -ne 0 ]; then printf '%-22s %s, edited: %d file line(s) differ\n' "$n" "$v" "$d"; bad=$((bad + 1))
      else printf '%-22s %s ok\n' "$n" "$v"; fi ;;
    deploy)
      if command -v rsync > /dev/null; then
        rsync -a --delete --exclude __pycache__ "$KIT/" "$r/qa-kit/"
      else
        rm -rf "$r/qa-kit" && cp -r "$KIT" "$r/qa-kit" && find "$r/qa-kit" -name __pycache__ -prune -exec rm -rf {} +
      fi || { printf '%-22s deploy failed\n' "$n"; bad=$((bad + 1)); continue; }
      [ $SHARE = 0 ] || chmod -R a+rwX "$r/qa-kit"
      printf '%-22s qa-kit %s copied: review with git -C %s diff --stat\n' "$n" "$V" "$r" ;;
    pins)
      printf '== %s\n' "$n"; bash "$KIT/ci/check-pins.sh" "$r" || bad=$((bad + 1)) ;;
    hygiene)
      printf '== %s\n' "$n"
      deny=$DENY_RE
      case " $PRIVATE " in *" $n "*) deny="" ;; esac
      HYGIENE_PATH_RE_EXTRA="${QA_KIT_PATH_RE:-}" HYGIENE_DENY_RE="$deny" \
        bash "$KIT/hygiene/run-hygiene.sh" "$r" || bad=$((bad + 1)) ;;
  esac
done
exit "$bad"
