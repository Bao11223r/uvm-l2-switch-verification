#!/usr/bin/env python3
"""NetSwitch-DV regression runner.

Examples
  python scripts/regress.py --sim xsim --seeds 5            # all tests x 5 seeds
  python scripts/regress.py --sim vcs  --tests ns_rand_test --seeds 50 -j 8
  python scripts/regress.py --sim xsim --bugs               # bug-injection campaign

Writes sim/regress/summary.md and sim/regress/summary.html.
"""
import argparse
import concurrent.futures as cf
import html
import os
import platform
import random
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SIM_DIR = ROOT / "sim"
OUT = SIM_DIR / "regress"

TESTS = [
    "ns_ral_reset_test", "ns_ral_bitbash_test", "ns_sanity_test", "ns_rand_test",
    "ns_err_test", "ns_qos_strict_test", "ns_qos_wrr_test", "ns_backpressure_test",
    "ns_aging_test", "ns_mac_overflow_test",
]

# bug -> tests expected to expose it (all traffic tests are run anyway)
BUGS = {
    "BUG_CRC_KEEP":    "CRC ignores tkeep on the last beat",
    "BUG_PVID":        "untagged frames use VID 0 instead of the port PVID",
    "BUG_FLOOD_SRC":   "flooded frames are sent back to the source port",
    "BUG_DROP_THRESH": "off-by-one in the egress space check",
    "BUG_STRICT_LOW":  "strict priority serves the lowest class first",
    "BUG_W1C_ALL":     "writing 1 to INT_STATUS clears every bit",
    "BUG_LEARN_BAD":   "MAC table learns from CRC/length/VLAN-error frames",
    "BUG_AGE_REFRESH": "a refreshed MAC entry is not protected from aging",
}
BUG_TESTS = ["ns_sanity_test", "ns_rand_test", "ns_err_test", "ns_qos_strict_test",
             "ns_aging_test", "ns_mac_overflow_test"]

ERR_RE = re.compile(r"UVM_(ERROR|FATAL)\s*:\s*(\d+)")
FIRST_ERR_RE = re.compile(r"^(UVM_ERROR|UVM_FATAL) .*$", re.M)


def sh(cmd, cwd, log):
    with open(log, "w", encoding="utf-8", errors="replace") as f:
        p = subprocess.run(cmd, cwd=cwd, stdout=f, stderr=subprocess.STDOUT,
                           shell=isinstance(cmd, str))
    return p.returncode


def build_dir(tag):
    d = OUT / f"build_{tag}"
    d.mkdir(parents=True, exist_ok=True)
    return d


def files_args(prefix):
    # files.f holds paths relative to sim/ -> make them absolute
    files = [l.strip() for l in (SIM_DIR / "files.f").read_text().splitlines() if l.strip()]
    return [str((SIM_DIR / f).resolve()) for f in files]


def compile_cmd(sim, defines):
    inc = str(ROOT / "tb")
    srcs = files_args("")
    if sim == "xsim":
        d = sum([["-d", x] for x in defines], [])
        exe = "xvlog.bat" if platform.system() == "Windows" else "xvlog"
        exe2 = "xelab.bat" if platform.system() == "Windows" else "xelab"
        return [[exe, "-sv", "-L", "uvm", "-i", inc] + d + srcs,
                [exe2, "tb_top", "-L", "uvm", "-timescale", "1ns/1ps", "-s", "ns_snap"]]
    if sim == "questa":
        d = [f"+define+{x}" for x in defines]
        return [["vlib", "work"],
                ["vlog", "-sv", "-timescale", "1ns/1ps", f"+incdir+{inc}"] + d + srcs]
    if sim == "vcs":
        d = [f"+define+{x}" for x in defines]
        return [["vcs", "-full64", "-sverilog", "-ntb_opts", "uvm-1.2", "-timescale=1ns/1ps",
                 f"+incdir+{inc}", "-cm", "line+cond+fsm+tgl+branch+assert"] + d + srcs]
    if sim == "xcelium":
        d = sum([["-define", x] for x in defines], [])
        return [["xrun", "-elaborate", "-uvm", "-uvmhome", "CDNS-1.2", "-sv", "-timescale",
                 "1ns/1ps", f"+incdir+{inc}", "-coverage", "all"] + d + srcs]
    raise SystemExit(f"unknown simulator {sim}")


def run_cmd(sim, test, seed, log):
    if sim == "xsim":
        exe = "xsim.bat" if platform.system() == "Windows" else "xsim"
        return [exe, "ns_snap", "-R", "-testplusarg", f"UVM_TESTNAME={test}",
                "-sv_seed", str(seed), "-log", str(log)]
    if sim == "questa":
        return ["vsim", "-c", "tb_top", "-sv_seed", str(seed), f"+UVM_TESTNAME={test}",
                "-do", "run -all; quit -f"]
    if sim == "vcs":
        return ["./simv", f"+UVM_TESTNAME={test}", f"+ntb_random_seed={seed}",
                "-cm", "line+cond+fsm+tgl+branch+assert", "-cm_name", f"{test}_{seed}"]
    if sim == "xcelium":
        return ["xrun", "-R", "-svseed", str(seed), f"+UVM_TESTNAME={test}",
                "-covtest", f"{test}_{seed}"]


def compile_once(sim, defines, tag):
    d = build_dir(tag)
    for i, c in enumerate(compile_cmd(sim, defines)):
        rc = sh(c, d, d / f"compile_{i}.log")
        if rc != 0:
            return d, False
    return d, True


def judge(log):
    try:
        txt = Path(log).read_text(encoding="utf-8", errors="replace")
    except FileNotFoundError:
        return "FAIL", "no log"
    passed = "** TEST PASSED **" in txt
    first = FIRST_ERR_RE.search(txt)
    note = first.group(0)[:160] if first else ""
    if "Fatal" in txt and not passed:
        note = note or "simulator fatal"
    return ("PASS" if passed else "FAIL"), note


def run_one(sim, bdir, test, seed):
    log = bdir / f"{test}_{seed}.log"
    t0 = time.time()
    if sim == "xsim":
        sh(run_cmd(sim, test, seed, log), bdir, bdir / f"{test}_{seed}.stdout")
    else:
        sh(run_cmd(sim, test, seed, log), bdir, log)
    res, note = judge(log)
    return {"test": test, "seed": seed, "result": res, "note": note,
            "secs": round(time.time() - t0, 1), "log": str(log.relative_to(ROOT))}


def run_set(sim, bdir, tests, seeds, jobs):
    jobs = 1 if sim == "xsim" else jobs     # xsim snapshots are not safe to share
    rows = []
    work = [(t, s) for t in tests for s in seeds]
    with cf.ThreadPoolExecutor(max_workers=jobs) as ex:
        futs = [ex.submit(run_one, sim, bdir, t, s) for t, s in work]
        for f in cf.as_completed(futs):
            r = f.result()
            rows.append(r)
            print(f"  {r['result']}  {r['test']:<24} seed={r['seed']:<10} {r['secs']:>6}s  {r['note']}")
    return sorted(rows, key=lambda r: (r["test"], r["seed"]))


def write_reports(title, rows, bug_rows=None):
    OUT.mkdir(parents=True, exist_ok=True)
    n = len(rows)
    npass = sum(r["result"] == "PASS" for r in rows)
    md = [f"# {title}", "", f"{npass}/{n} runs passed", "",
          "| Test | Seed | Result | Time (s) | First error |", "| --- | --- | --- | --- | --- |"]
    md += [f"| {r['test']} | {r['seed']} | {r['result']} | {r['secs']} | {r['note']} |" for r in rows]
    if bug_rows:
        caught = sum(b["caught"] for b in bug_rows)
        md += ["", f"## Bug injection: {caught}/{len(bug_rows)} bugs caught", "",
               "| Bug | Description | Caught | Failing tests |", "| --- | --- | --- | --- |"]
        md += [f"| {b['bug']} | {b['desc']} | {'yes' if b['caught'] else 'NO'} | {', '.join(b['by'])} |"
               for b in bug_rows]
    (OUT / "summary.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    def tr(cells, cls=""):
        return f"<tr class='{cls}'>" + "".join(f"<td>{html.escape(str(c))}</td>" for c in cells) + "</tr>"
    body = [f"<h1>{html.escape(title)}</h1><p>{npass}/{n} runs passed</p>",
            "<table><tr><th>Test</th><th>Seed</th><th>Result</th><th>Time (s)</th><th>First error</th></tr>"]
    body += [tr([r["test"], r["seed"], r["result"], r["secs"], r["note"]], r["result"].lower()) for r in rows]
    body.append("</table>")
    if bug_rows:
        body.append(f"<h2>Bug injection: {sum(b['caught'] for b in bug_rows)}/{len(bug_rows)} caught</h2>")
        body.append("<table><tr><th>Bug</th><th>Description</th><th>Caught</th><th>Failing tests</th></tr>")
        body += [tr([b["bug"], b["desc"], "yes" if b["caught"] else "NO", ", ".join(b["by"])],
                    "pass" if b["caught"] else "fail") for b in bug_rows]
        body.append("</table>")
    css = ("body{font-family:system-ui,sans-serif;margin:2em}table{border-collapse:collapse}"
           "td,th{border:1px solid #ccc;padding:4px 8px;font-size:13px}"
           ".pass td:nth-child(3){color:#14803c}.fail td:nth-child(3){color:#c62828;font-weight:600}")
    (OUT / "summary.html").write_text(
        f"<!DOCTYPE html><html><head><meta charset='utf-8'><title>{html.escape(title)}</title>"
        f"<style>{css}</style></head><body>{''.join(body)}</body></html>", encoding="utf-8")
    print(f"\nreport: {OUT / 'summary.md'}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--sim", default="xsim", choices=["xsim", "questa", "vcs", "xcelium"])
    ap.add_argument("--tests", nargs="*", default=TESTS)
    ap.add_argument("--seeds", type=int, default=1, help="number of random seeds per test")
    ap.add_argument("--seed-list", nargs="*", type=int, help="explicit seeds (overrides --seeds)")
    ap.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 1)
    ap.add_argument("--bugs", action="store_true", help="run the bug-injection campaign")
    ap.add_argument("--define", nargs="*", default=[], help="extra +define names")
    a = ap.parse_args()

    if a.seed_list:
        seeds = a.seed_list
    else:
        seeds = [1] + [random.randint(2, 2**31 - 1) for _ in range(a.seeds - 1)]

    print(f"[compile] {a.sim} clean build")
    bdir, ok = compile_once(a.sim, a.define, "clean")
    if not ok:
        print(f"compile failed, see {bdir}")
        return 2
    rows = run_set(a.sim, bdir, a.tests, seeds, a.jobs)

    bug_rows = []
    if a.bugs:
        for bug, desc in BUGS.items():
            print(f"[bug] {bug}: {desc}")
            bdir, ok = compile_once(a.sim, a.define + [bug], bug.lower())
            if not ok:
                bug_rows.append({"bug": bug, "desc": desc, "caught": False, "by": ["compile failed"]})
                continue
            r = run_set(a.sim, bdir, BUG_TESTS, [1], a.jobs)
            by = [x["test"] for x in r if x["result"] != "PASS"]
            bug_rows.append({"bug": bug, "desc": desc, "caught": bool(by), "by": by})

    write_reports("NetSwitch-DV regression", rows, bug_rows)
    fails = sum(r["result"] != "PASS" for r in rows)
    missed = sum(not b["caught"] for b in bug_rows)
    return 1 if (fails or missed) else 0


if __name__ == "__main__":
    sys.exit(main())
