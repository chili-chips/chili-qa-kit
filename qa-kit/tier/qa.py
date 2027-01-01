#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
"""qa-kit tier runner: a repo's checks in tiers, run in order, one verdict.

  python3 qa-kit/tier/qa.py fast              the fast tier (make qa)
  python3 qa-kit/tier/qa.py full              fast, then the long checks
  python3 qa-kit/tier/qa.py doctor            tools and versions against pins.env
  python3 qa-kit/tier/qa.py list              the checks of each tier, and
                                              what is wrong with the list
options: --checks FILE   the repo's check list (default <repo>/qa-checks.py)
         --root DIR      the repo (default: the folder that holds qa-kit/)
         --out DIR       result folder, new or empty (default qa-output/<tier>-<UTC>)
         --only A,B      only these checks of the tier (a partial run)
         --extra NAME:TOOL:CMD   one more check (TOOL may be "-")

The repo's qa-checks.py defines checks(tier, out): the Check list of a tier,
in run order (out: the result folder). It may set TIERS (default fast, full)
and DOCTOR (tools of its own, see envcheck.py).

Every check ends PASS, FAIL, SKIP or MISSING:
  PASS     exit 0 and every verdict line of the check is in its output
  FAIL     exit non-zero, killed by a signal, timed out, or a FAIL line
  SKIP     a tool or probe is missing (required: the run fails)
  MISSING  exit 0 but no verdict line, a declared result file is absent, or
           a prerequisite did not pass
The run exits 0 only when every required check is PASS and the tier has at
least one check; an optional check may SKIP, never FAIL. The folder holds
<check>.log per check. Heavy checks run under one flock (QA_LOCK).
Stdlib only, Python 3.10 or later.
"""

import argparse
import importlib.util
import os
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path

KIT = Path(__file__).resolve().parent.parent
LOCK = os.environ.get("QA_LOCK", os.path.join(tempfile.gettempdir(), "qa-kit-heavy.lock"))
PASS, FAIL, SKIP, MISSING = "PASS", "FAIL", "SKIP", "MISSING"
TIERS = ("fast", "full")
OUTPUT = "qa-output"            # the default result folders
# a FAIL or ERROR line with exit 0, for a tool with no FAIL line of its own
FAIL_LINE = (r"^\s*(\*\*\*\s*)?(FAIL|FAILED|ERROR|Error)\b", r"\bFAILED\b")


class Check:
    """One check. cmd: a bash command, run in the repo root.
    tools: commands it needs (missing: SKIP); probe: a bash test (false: SKIP)
    verdict: regexes that must all be in the output; fail: any one fails it
    prereq: checks that must PASS first; result: a file (repo-relative) it must write
    own(text, rc) -> (word, why): a judge of its own after the rules above
      (PASS, FAIL, or UNKNOWN for MISSING)
    judge(text, rc) -> (status, why): replaces every rule, for a check whose
      non-zero exit can be right (e.g. a size report that is never PASS)
    heavy: run under the flock QA_LOCK; required=False: may SKIP, never FAIL"""

    def __init__(self, name, cmd, tools=(), verdict=(), fail=(), prereq=(), heavy=False,
                 probe=None, probe_reason="", timeout=1800, required=True, result=None,
                 own=None, judge=None):
        self.name, self.cmd, self.tools = name, cmd, tuple(tools)
        self.verdict, self.fail, self.prereq = tuple(verdict), tuple(fail), tuple(prereq)
        self.heavy, self.probe, self.probe_reason = heavy, probe, probe_reason
        self.timeout, self.required, self.result = timeout, required, result
        self.own, self.judge = own, judge


# ---- kit judges: the kit's own scripts --------------------------------------
HYGIENE = {"verdict": (r"^hygiene passed$",), "fail": (r"^hygiene failed",)}
FORMAT = {"verdict": (r"^format passed$",), "fail": (r"^format failed$", r"^not formatted: ", r"^failed: ")}
PINS = {"verdict": (r"^check-pins: 0 finding\(s\)",), "fail": (r"^check-pins: [1-9]\d* finding",)}
FW_LITE = ("format", "cppcheck", "tidy", "build", "size", "reuse")
FW_HEAVY = ("host", "host-san", "olevels", "interop")


def lint(*phases):
    """run-lint.sh: its summary. Every phase named (default: every one in the
    summary) ran with 0 findings or is not applicable; a skipped one is MISSING."""
    def own(text, rc):
        part = text.split("\n== summary", 1)
        if len(part) < 2:
            return "UNKNOWN", "no lint summary"
        rows = dict(re.findall(r"^  ([\w-]+) +(.+)$", part[1], re.MULTILINE))
        bad = [f"{p} {s}" for p, s in rows.items() if not re.match(r"(0 finding|not applicable|skipped)", s)]
        if bad:
            return "FAIL", "; ".join(bad)[:200]
        skipped = [p for p, s in rows.items() if s.startswith("skipped")]
        if skipped or re.search(r"^  PARTIAL:", part[1], re.MULTILINE):
            return "UNKNOWN", "partial lint, skipped: " + (", ".join(skipped) or "see log")
        absent = [p for p in phases if p not in rows]
        if absent or not rows:
            return "UNKNOWN", "not every phase ran: missing " + (", ".join(absent) or "all")
        return "PASS", f"{len(rows)} phases, 0 findings"
    return own


def fw(*steps):
    """run-fw-qa.sh: FW QA passed, every step named ran ("lite", "heavy": the
    kit's default steps), olevels with its compare line; REPORT lines listed."""
    want = [s for x in steps for s in {"lite": FW_LITE, "heavy": FW_HEAVY}.get(x, (x,))]

    def own(text, rc):
        m = re.search(r"^FW QA failed:.*$", text, re.MULTILINE)
        if m:
            return "FAIL", m.group(0)
        ran = re.findall(r"^== ([\w-]+)$", text, re.MULTILINE)
        absent = [s for s in want if s not in ran]
        if absent:
            return "UNKNOWN", "steps that did not run: " + ", ".join(absent)
        if "olevels" in ran and not re.search(r"^olevels: (every level matches|not applicable)", text, re.MULTILINE):
            return "UNKNOWN", "olevels: no compare line"
        if not re.search(r"^FW QA passed$", text, re.MULTILINE):
            return "UNKNOWN", "no FW QA passed line"
        rep = re.search(r"^FW QA report only \(not in FW_GATE_STEPS\):(.*)$", text, re.MULTILINE)
        return "PASS", f"{len(ran)} steps passed" + (f", report only:{rep.group(1)}"[:200] if rep else "")
    return own


def report_only(end):
    """A check that reports only: PASS once it ran to its end line, the line in the reason."""
    def own(text, rc):
        lines = [m.group(0) for m in re.finditer(end, text, re.MULTILINE)]
        if not lines:
            return "UNKNOWN", "no end line: it did not run to its end"
        return "PASS", "report only: " + lines[-1]
    return own


# ---- the repo's check list -----------------------------------------------------
def load(path):
    """The repo's qa-checks.py as a module."""
    spec = importlib.util.spec_from_file_location("qa_checks", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    if not callable(getattr(mod, "checks", None)):
        raise ValueError(f"{path}: no checks(tier, out)")
    return mod


def tiers_of(mod):
    return tuple(getattr(mod, "TIERS", TIERS))


def list_problems(mod, out=Path("/tmp/a b/$x'y")):
    """What is wrong with a check list: empty tiers, names that repeat or would
    not be a file name, a check that no output can fail, a tier that does not
    start with the one before it, a command that is not bash or has the folder
    unquoted (out: a path that needs quoting)."""
    bad, prev = [], []
    for tier in tiers_of(mod):
        cs = mod.checks(tier, out)
        names = [c.name for c in cs]
        if not cs:
            bad.append(f"{tier}: no checks")
        for n in sorted({n for n in names if names.count(n) > 1}):
            bad.append(f"{tier}: {n} twice")
        for c in cs:
            if not re.fullmatch(r"[\w-]+", c.name):
                bad.append(f"{tier}: name {c.name!r}: letters, digits, _ and - only")
            if not (c.fail or c.verdict or c.own or c.judge or c.result):
                bad.append(f"{tier}: {c.name}: no verdict, FAIL line or judge: only its exit code can fail it")
            if subprocess.run(["bash", "-n", "-c", c.cmd], capture_output=True).returncode:
                bad.append(f"{tier}: {c.name}: not a bash command")
            if str(out) in c.cmd.replace(shlex.quote(str(out)), ""):
                bad.append(f"{tier}: {c.name}: the result folder unquoted (shlex.quote it)")
            for p in c.prereq:
                if p not in names[:names.index(c.name)]:
                    bad.append(f"{tier}: {c.name}: prerequisite {p} does not run before it")
        if names[:len(prev)] != prev:
            bad.append(f"{tier}: does not start with the tier before it")
        prev = names
    return bad


def read_text(path):
    try:
        return Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return ""


# ---- one check, one tier -------------------------------------------------------------
def run_check(c, out, root, results):
    """Run one check; return (status, rc, seconds, reason). results: earlier statuses by name."""
    log = out / f"{c.name}.log"
    start = time.monotonic()

    def not_run(status, reason):          # no log of an earlier run may stay in the folder
        log.write_text(f"$ {c.cmd}\nnot run: {status}, {reason}\n", encoding="utf-8")
        return status, status, 0.0, reason

    for p in c.prereq:
        if results.get(p) != PASS:
            return not_run(MISSING, f"prerequisite {p} did not pass ({results.get(p, 'not run')})")
    for tool in c.tools + (("flock",) if c.heavy else ()):
        if shutil.which(tool) is None:
            return not_run(SKIP, f"tool missing: {tool}")
    if c.probe and subprocess.run(["bash", "-c", c.probe], cwd=root, capture_output=True).returncode != 0:
        return not_run(SKIP, c.probe_reason or "probe failed")
    cmd = c.cmd
    if c.heavy:
        cmd = f"flock {shlex.quote(LOCK)} bash -c {shlex.quote(cmd)}"
    if c.result:                          # only this run's files are evidence
        Path(root, c.result).unlink(missing_ok=True)
    with open(log, "w", encoding="utf-8") as f:
        f.write(f"$ {c.cmd}\n")
        f.flush()
        proc = subprocess.Popen(["bash", "-c", cmd], cwd=root, stdout=f, stderr=subprocess.STDOUT,
                                stdin=subprocess.DEVNULL, start_new_session=True)
        try:
            raw = proc.wait(timeout=c.timeout)
        except subprocess.TimeoutExpired:
            stop(proc)
            f.write(f"\nTIMEOUT after {c.timeout}s\n")
            return FAIL, 124, round(time.monotonic() - start, 1), f"timeout after {c.timeout}s"
        except BaseException:             # Ctrl-C: the check is in its own session and would run on
            stop(proc)
            f.write("\nINTERRUPTED\n")
            raise
    status, rc, reason = judge(c, out, root, raw)
    return status, rc, round(time.monotonic() - start, 1), reason


def stop(proc):
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    proc.wait()


def judge(c, out, root, raw):
    """(status, rc, reason) of a check that ran, from its exit code, its log and
    its result file. Used for a run and again for a saved folder: one set of rules."""
    if raw < 0:
        return FAIL, 128 - raw, f"killed by signal {-raw}"
    text = read_text(out / f"{c.name}.log")
    if c.judge:
        status, why = c.judge(text, raw)
        return status, raw, why
    if raw != 0:
        return FAIL, raw, f"exit {raw}"
    if c.result and not Path(root, c.result).is_file():
        return MISSING, 0, f"result file missing: {c.result}"
    for pat in c.fail:
        if re.search(pat, text, re.MULTILINE):
            return FAIL, 0, f"FAIL line: {pat}"
    for pat in c.verdict:
        if not re.search(pat, text, re.MULTILINE):
            return MISSING, 0, f"exit 0 but no verdict line: {pat}"
    if c.own:
        word, why = c.own(text, raw)
        return {"PASS": PASS, "UNKNOWN": MISSING, "MISSING": MISSING}.get(word, FAIL), 0, why
    if c.verdict or c.result:
        return PASS, 0, "verdict line present"
    return PASS, 0, "exit 0, no FAIL line (this check has no verdict line)"


def run_tier(checks, out, root, save=lambda rows: None):
    """save(rows) after every check: what is on disk is never more than what has run."""
    out.mkdir(parents=True, exist_ok=True)
    results, rows = {}, []
    save(rows)
    for c in checks:
        status, rc, secs, reason = run_check(c, out, root, results)
        results[c.name] = status
        rows.append((c, status, rc, secs, reason))
        save(rows)
        print(f"{status:8} {c.name:20} {secs:8.1f}s  {reason}", flush=True)
    return rows


def overall(rows):
    if not rows:
        return False, "tier has zero checks: nothing was verified"
    # a required check must PASS; an optional one may SKIP or be MISSING, never FAIL
    bad = [(c.name, s) for c, s, *_ in rows
           if (c.required and s != PASS) or (not c.required and s == FAIL)]
    if bad:
        return False, "required not PASS: " + ", ".join(f"{n} {s}" for n, s in bad)
    return True, "all required checks PASS"


# ---- main -----------------------------------------------------------------------------
def repo_of(args):
    root = Path(args.root).resolve() if args.root else KIT.parent
    checks = Path(args.checks).resolve() if args.checks else root / "qa-checks.py"
    return root, checks


def run_main(args, ap, mod, root):
    if args.tier not in tiers_of(mod):
        ap.error(f"tier must be one of {', '.join(tiers_of(mod))}: {args.tier}")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    out = Path(args.out).resolve() if args.out else root / OUTPUT / f"{args.tier}-{stamp}"
    n = 1
    while not args.out and out.exists():          # two runs in one second
        n += 1
        out = root / OUTPUT / f"{args.tier}-{stamp}-{n}"
    if out.exists() and (not out.is_dir() or any(out.iterdir())):
        ap.error(f"--out must be a new or an empty folder, old results would mix with this run's: {out}")
    out.mkdir(parents=True, exist_ok=True)
    if "/" in os.environ.get("CHECKRTL", ""):      # relative to the caller; the checks run in the repo root
        os.environ["CHECKRTL"] = os.path.abspath(os.environ["CHECKRTL"])
    checks = list(mod.checks(args.tier, out))
    for spec in args.extra:
        name, tool, cmd = (spec.split(":", 2) + ["", ""])[:3]
        if not re.fullmatch(r"[\w-]+", name) or name in [c.name for c in checks] or not cmd:
            ap.error(f"--extra NAME:TOOL:CMD, NAME new, of letters, digits, _ and -: {spec!r}")
        checks.append(Check(name, cmd, () if tool == "-" else (tool,), (), FAIL_LINE))
    n_tier = len(checks)
    if args.only:
        keep = set(args.only.split(","))
        unknown = keep - {c.name for c in checks}
        if unknown:
            ap.error("--only: not a check of the tier: " + ", ".join(sorted(unknown)))
        checks = [c for c in checks if c.name in keep]
        print(f"--only: {len(checks)} of the tier's checks selected (not a full tier run)")
    print(f"qa {args.tier}: {len(checks)} checks, folder {out}")
    part = f" PARTIAL ({len(checks)} of {n_tier} checks)" if args.only else ""
    try:
        rows = run_tier(checks, out, root)
    except KeyboardInterrupt:
        print(f"\nqa {args.tier}: INTERRUPTED, the results so far are in {out}")
        return 130
    ok, why = overall(rows)
    counts = {s: sum(1 for _, st, *_ in rows if st == s) for s in (PASS, FAIL, SKIP, MISSING)}
    print(f"\nqa {args.tier}{part}: {'PASS' if ok else 'NOT PASS'}  {why}")
    print("counts: " + " ".join(f"{k}={v}" for k, v in counts.items()))
    print(f"logs: {out}")
    return 0 if ok else 1


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    ap = argparse.ArgumentParser(prog="qa.py", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("tier", help="a tier (fast, full), doctor or list")
    ap.add_argument("--checks", default=os.environ.get("QA_CHECKS"))
    ap.add_argument("--root", default=None)
    ap.add_argument("--out", default=None)
    ap.add_argument("--extra", action="append", default=[], metavar="NAME:TOOL:CMD")
    ap.add_argument("--only", default="", metavar="NAME,NAME", help="run only these checks of the tier")
    ap.add_argument("--pins", default=None, help="doctor: a pins.env (default qa-kit/ci/pins.env)")
    args = ap.parse_args(argv)
    root, path = repo_of(args)
    try:
        mod = load(path) if path.is_file() else None
    except Exception as e:                    # the repo's file: show its error, not a trace of ours
        ap.exit(2, f"qa.py: cannot load {path}: {type(e).__name__}: {e}\n")
    if args.tier == "doctor":
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import envcheck
        return envcheck.doctor(mod, Path(args.pins) if args.pins else KIT / "ci" / "pins.env")
    if mod is None:
        ap.exit(2, f"qa.py: no check list {path} (--checks FILE)\n")
    if args.tier == "list":
        for tier in tiers_of(mod):
            cs = mod.checks(tier, root / OUTPUT / tier)
            print(f"{tier}: " + " ".join(c.name + ("" if c.required else "?") for c in cs))
        bad = list_problems(mod)
        for b in bad:
            print(f"problem: {b}")
        print(f"list: {len(bad)} problem(s)  (name? = optional)")
        return int(bool(bad))
    return run_main(args, ap, mod, root)


if __name__ == "__main__":
    sys.modules.setdefault("qa", sys.modules["__main__"])     # qa-checks.py imports qa: this one
    sys.exit(main())

# -----------------------------------------------------------------------------
# qa-kit: shared QA scripts of the Chili.CHIPS repos (see qa-kit/VERSION).
# Edit it in github.com/chili-chips/chili-qa-kit, never in a vendored copy;
# its sync/qa-kit-sync.sh deploys it.
# -----------------------------------------------------------------------------
