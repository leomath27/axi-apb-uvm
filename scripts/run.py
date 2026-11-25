#!/usr/bin/env python3
"""
Build, run and regress the AXI4-Lite -> APB bridge UVM testbench.

    python3 scripts/run.py compile                      # golden RTL
    python3 scripts/run.py compile --mutant M3          # RTL with bug M3
    python3 scripts/run.py run --test reset_test --seed 7
    python3 scripts/run.py regress --seeds 20           # every test x 20 seeds + coverage
    python3 scripts/run.py mutate                       # mutation campaign, M1..M10

Simulators: --sim verilator (default), xsim (Vivado), questa, vcs.
Results go to build/ (scratch) and reports/ (markdown + json).
Works on Linux, macOS and Windows (Vivado's xsim from a Vivado command prompt).
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"
REPORTS = ROOT / "reports"
CLK_PERIOD_PS = 10_000

TESTS = [
    "smoke_test", "b2b_test", "backpressure_test", "addr_decode_test", "misaligned_test",
    "wstrb_test", "slverr_test", "reset_test", "concurrent_test", "stress_test",
]

MUTANTS = {
    "M1": "Off-by-one at the top of the address map (<= instead of <)",
    "M2": "AWREADY ignores the holding register (second AW accepted and lost)",
    "M3": "Writes to unmapped addresses answer OKAY instead of DECERR",
    "M4": "WSTRB ignored, every APB write is a full word",
    "M5": "Read data always taken from slave 0",
    "M6": "SETUP phase skipped, PENABLE rises with PSEL",
    "M7": "Reset does not clear a pending write",
    "M8": "RVALID dropped after one cycle without RREADY",
    "M9": "PSLVERR not propagated to the AXI response",
    "M10": "PREADY ignored, transfer ends after one ACCESS cycle",
}

RTL = ["rtl/axi_lite_apb_bridge.sv"]
TB = [
    "tb/if/axi_apb_params_pkg.sv",
    *RTL,
    "tb/if/axi_lite_if.sv", "tb/if/apb_if.sv", "tb/if/rst_if.sv",
    "tb/sva/axi_apb_sva.sv", "tb/sva/sva_bind.sv",
    "tb/axi_apb_tb_pkg.sv", "tb/top/tb_top.sv",
]


def sh(cmd, cwd, log):
    """Run a command, tee nothing, write everything to log. Returns exit code."""
    with open(log, "w") as f:
        f.write("$ " + " ".join(str(c) for c in cmd) + "\n")
        f.flush()
        return subprocess.call([str(c) for c in cmd], cwd=cwd, stdout=f, stderr=subprocess.STDOUT)


def files():
    return [ROOT / f for f in TB]


def uvm_verilator_dir():
    d = Path(os.environ.get("UVM_VERILATOR_HOME", ROOT / "third_party" / "uvm-verilator"))
    if not (d / "uvm_pkg_all_v2020_3_1_dpi.svh").exists():
        sys.exit(f"UVM for Verilator not found in {d}. Run scripts/get_uvm_verilator.sh "
                 "or set UVM_VERILATOR_HOME.")
    return d


def build_dir(sim, mutant):
    return BUILD / sim / (mutant or "golden")


# -----------------------------------------------------------------------------
# Compile
# -----------------------------------------------------------------------------
def compile_design(sim, mutant=None, coverage=True, jobs=2):
    bdir = build_dir(sim, mutant)
    bdir.mkdir(parents=True, exist_ok=True)
    log = bdir / "compile.log"
    defs = [f"MUTANT_{mutant}"] if mutant else []
    inc = ROOT / "tb"
    t0 = time.time()

    if sim == "verilator":
        uvm = uvm_verilator_dir()
        cmd = ["verilator", "--binary", "--timing", "--assert", "-j", jobs,
               "-Wno-fatal", "-Wno-lint", "-Wno-style", "-Wno-COVERIGN",
               "--timescale", "1ns/1ps", "--top-module", "tb_top", "-Mdir", "obj",
               f"+incdir+{ROOT / 'sim/verilator/uvm_stub'}", f"+incdir+{uvm}", f"+incdir+{inc}",
               "--vpi", "--CFLAGS", "-O1"]
        if coverage:
            cmd += ["--coverage"]
        cmd += [f"+define+{d}" for d in defs]
        cmd += [uvm / "uvm_pkg_all_v2020_3_1_dpi.svh", uvm / "v2020_3_1/dpi/uvm_dpi.cc"] + files()
        rc = sh(cmd, bdir, log)

    elif sim == "xsim":
        # xvlog / xelab are .bat files on Windows
        ext = ".bat" if os.name == "nt" else ""
        cmd = [f"xvlog{ext}", "-sv", "-L", "uvm", "-i", inc]
        for d in defs:
            cmd += ["-d", d]
        rc = sh(cmd + files(), bdir, log)
        if rc == 0:
            elab = [f"xelab{ext}", "tb_top", "sva_bind", "-L", "uvm", "-timescale", "1ns/1ps",
                    "-s", "tb_snap", "--debug", "typical"]
            if coverage:
                elab += ["-cc_type", "sbct", "-cc_db", "code_cov", "-cc_dir", "./code_cov"]
            rc = sh(elab, bdir, bdir / "elab.log")

    elif sim == "questa":
        cmd = ["vlog", "-sv", "-timescale", "1ns/1ps", f"+incdir+{inc}", "-cover", "sbcef" if coverage else ""]
        cmd = [c for c in cmd if c] + [f"+define+{d}" for d in defs] + files()
        rc = sh(["vlib", "work"], bdir, bdir / "vlib.log") or sh(cmd, bdir, log)

    elif sim == "vcs":
        cmd = ["vcs", "-full64", "-sverilog", "-ntb_opts", "uvm-1.2", "-timescale=1ns/1ps",
               f"+incdir+{inc}", "-top", "tb_top", "-top", "sva_bind", "-o", "simv"]
        if coverage:
            cmd += ["-cm", "line+cond+fsm+tgl+branch+assert"]
        cmd += [f"+define+{d}" for d in defs] + files()
        rc = sh(cmd, bdir, log)
    else:
        sys.exit(f"unknown simulator {sim}")

    status = "ok" if rc == 0 else f"FAILED (see {log})"
    print(f"compile {sim} {mutant or 'golden'}: {status} in {time.time() - t0:.0f}s")
    return rc == 0


# -----------------------------------------------------------------------------
# Run one test
# -----------------------------------------------------------------------------
ERR_RE = re.compile(r"^(UVM_ERROR|UVM_FATAL) .*?@ (\d+): (\S+) \[([^\]]+)\] (.*)$")


def run_test(sim, test, seed, mutant=None, coverage=True, timeout=600):
    bdir = build_dir(sim, mutant)
    rdir = bdir / "runs" / f"{test}_s{seed}"
    rdir.mkdir(parents=True, exist_ok=True)
    log = rdir / "sim.log"
    common = [f"+UVM_TESTNAME={test}", "+UVM_NO_RELNOTES", "+UVM_MAX_QUIT_COUNT=20,NO"]

    if sim == "verilator":
        cmd = [bdir / "obj" / "Vtb_top", *common, f"+verilator+seed+{seed}"]
        if coverage:
            cmd.append(f"+verilator+coverage+file+{rdir / 'coverage.dat'}")
    elif sim == "xsim":
        ext = ".bat" if os.name == "nt" else ""
        cmd = [f"xsim{ext}", "tb_snap", "-R", "-sv_seed", seed] + \
              [x for a in common for x in ("-testplusarg", a.lstrip("+"))]
        if coverage:
            cmd += ["-cov_db_name", f"{test}_s{seed}", "-cov_db_dir", "./func_cov"]
    elif sim == "questa":
        cmd = ["vsim", "-c", "tb_top", "sva_bind", "-sv_seed", seed, *common,
               "-coverage" if coverage else "", "-do",
               f"coverage save -onexit {rdir / 'cov.ucdb'}; run -all; quit -f"]
        cmd = [c for c in cmd if c != ""]
    else:  # vcs
        cmd = [bdir / "simv", *common, f"+ntb_random_seed={seed}"]
        if coverage:
            cmd += ["-cm", "line+cond+fsm+tgl+branch+assert", "-cm_name", f"{test}_s{seed}"]

    t0 = time.time()
    try:
        with open(log, "w") as f:
            subprocess.run([str(c) for c in cmd], cwd=bdir, stdout=f, stderr=subprocess.STDOUT,
                           timeout=timeout)
    except subprocess.TimeoutExpired:
        with open(log, "a") as f:
            f.write(f"\nUVM_FATAL wallclock @ 0: runner [TIMEOUT] killed after {timeout}s\n")
    return parse_log(log, test, seed, time.time() - t0)


def parse_log(log, test, seed, wall):
    text = Path(log).read_text(errors="replace")
    errors = []
    for line in text.splitlines():
        m = ERR_RE.match(line.strip())
        if m:
            errors.append({"sev": m.group(1), "time_ps": int(m.group(2)), "id": m.group(4),
                           "msg": m.group(5)[:160]})
    passed = "*** TEST PASSED ***" in text and not errors
    sb = re.search(r"\[SB\] checked (\d+)", text)
    return {"test": test, "seed": seed, "passed": passed, "errors": errors,
            "n_errors": len(errors), "checked": int(sb.group(1)) if sb else 0,
            "wall_s": round(wall, 1), "log": str(Path(log).resolve().relative_to(ROOT))}


# -----------------------------------------------------------------------------
# Regression
# -----------------------------------------------------------------------------
def regress(args):
    if not args.no_compile and not compile_design(args.sim, coverage=True, jobs=args.jobs):
        sys.exit(1)
    tests = args.tests.split(",") if args.tests else TESTS
    jobs = [(t, s) for t in tests for s in range(1, args.seeds + 1)]
    print(f"running {len(jobs)} simulations on {args.jobs} worker(s)")
    with ThreadPoolExecutor(max_workers=args.jobs) as ex:
        results = list(ex.map(lambda ts: run_test(args.sim, ts[0], ts[1]), jobs))

    REPORTS.mkdir(exist_ok=True)
    cov = None
    if args.sim == "verilator":
        sys.path.insert(0, str(ROOT / "scripts"))
        import cov_report
        dats = [ROOT / Path(r["log"]).parent / "coverage.dat" for r in results]
        cov = cov_report.summarize([d for d in dats if d.exists()],
                                   merged_out=build_dir(args.sim, None) / "merged_coverage.dat")
        (REPORTS / "coverage.md").write_text(cov_report.to_markdown(cov))

    write_regress_report(results, cov, args)
    failed = [r for r in results if not r["passed"]]
    return 1 if failed else 0


def write_regress_report(results, cov, args):
    lines = ["# Regression results", "",
             f"Simulator: {args.sim}. Seeds per test: {args.seeds}. "
             f"Simulations: {len(results)}, passed: {sum(r['passed'] for r in results)}.", "",
             "| Test | Seeds | Passed | Transactions checked | First failure |",
             "| --- | --- | --- | --- | --- |"]
    by_test = {}
    for r in results:
        by_test.setdefault(r["test"], []).append(r)
    for t, rs in by_test.items():
        fail = next((r for r in rs if not r["passed"]), None)
        first = f"seed {fail['seed']}: [{fail['errors'][0]['id']}] {fail['errors'][0]['msg']}" \
            if fail and fail["errors"] else ("no PASS line" if fail else "")
        lines.append(f"| {t} | {len(rs)} | {sum(r['passed'] for r in rs)} | "
                     f"{sum(r['checked'] for r in rs)} | {first} |")
    if cov:
        lines += ["", "## Coverage (merged)", ""]
        lines += [f"- {k}: {v['pct']:.2f}% ({v['hit']}/{v['total']})" for k, v in cov["summary"].items()]
        lines += ["", "Bin-level detail: reports/coverage.md"]
    (REPORTS / "regression.md").write_text("\n".join(lines) + "\n")
    (REPORTS / "regression.json").write_text(json.dumps({"results": results, "coverage": cov}, indent=2))
    print("\n".join(lines))


# -----------------------------------------------------------------------------
# Mutation campaign
# -----------------------------------------------------------------------------
def classify(err_id):
    if err_id.startswith("SVA_"):
        return f"SVA {err_id[4:]}"
    if err_id.startswith("SB_"):
        return "Scoreboard"
    if err_id in ("AXI_MON", "DRAIN"):
        return "Monitor / drain check"
    if err_id in ("PH_TIMEOUT", "TIMEOUT"):
        return "Test timeout"
    return err_id


def mutate(args):
    tests = args.tests.split(",") if args.tests else TESTS
    mutants = args.mutants.split(",") if args.mutants else list(MUTANTS)
    rows = []
    for m in mutants:
        if not compile_design(args.sim, mutant=m, coverage=False, jobs=args.jobs):
            rows.append({"mutant": m, "desc": MUTANTS[m], "caught": False, "note": "compile failed"})
            continue
        with ThreadPoolExecutor(max_workers=args.jobs) as ex:
            res = list(ex.map(lambda t: run_test(args.sim, t, 1, mutant=m, coverage=False), tests))
        failing = [r for r in res if not r["passed"]]
        row = {"mutant": m, "desc": MUTANTS[m], "caught": bool(failing),
               "tests_failed": [r["test"] for r in failing], "tests_run": len(res)}
        if failing:
            # Earliest detection across all failing tests
            first = min((r for r in failing if r["errors"]), key=lambda r: r["errors"][0]["time_ps"],
                        default=failing[0])
            if first["errors"]:
                e = first["errors"][0]
                checks = sorted({classify(x["errors"][0]["id"]) for x in failing if x["errors"]})
                row.update({"first_check": classify(e["id"]), "all_first_checks": checks,
                            "first_test": first["test"], "detect_cycle": e["time_ps"] // CLK_PERIOD_PS,
                            "first_msg": e["msg"]})
        rows.append(row)
        print(f"{m}: {'CAUGHT' if row['caught'] else 'SURVIVED'} "
              f"{row.get('first_check', '')} ({len(row.get('tests_failed', []))}/{len(tests)} tests fail)")

    caught = sum(r["caught"] for r in rows)
    lines = ["# Mutation campaign", "",
             f"Each mutant is the golden RTL with one bug switched on (`+define+MUTANT_Mx`). "
             f"Every test ran once (seed 1) on {args.sim}.", "",
             f"**Mutation score: {caught} of {len(rows)} caught ({100 * caught / max(len(rows), 1):.0f}%)**", "",
             "| ID | Injected bug | Caught? | First check to fire (test) | Sim cycle of first error | Tests failing | Checks that fired first, across failing tests |",
             "| --- | --- | --- | --- | --- | --- | --- |"]
    for r in rows:
        lines.append(f"| {r['mutant']} | {r['desc']} | {'Yes' if r['caught'] else '**No**'} | "
                     f"{r.get('first_check', '-')} ({r.get('first_test', '-')}) | {r.get('detect_cycle', '-')} | "
                     f"{len(r.get('tests_failed', []))}/{r.get('tests_run', 0)} | "
                     f"{', '.join(r.get('all_first_checks', []))} |")
    REPORTS.mkdir(exist_ok=True)
    (REPORTS / "mutation.md").write_text("\n".join(lines) + "\n")
    (REPORTS / "mutation.json").write_text(json.dumps(rows, indent=2))
    print("\n".join(lines))
    return 0 if caught == len(rows) else 1


# -----------------------------------------------------------------------------
def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--sim", default=os.environ.get("SIM", "verilator"),
                   choices=["verilator", "xsim", "questa", "vcs"])
    p.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 2)
    sub = p.add_subparsers(dest="cmd", required=True)

    c = sub.add_parser("compile")
    c.add_argument("--mutant", choices=list(MUTANTS))
    c.add_argument("--no-coverage", action="store_true")

    r = sub.add_parser("run")
    r.add_argument("--test", default="smoke_test")
    r.add_argument("--seed", type=int, default=1)
    r.add_argument("--mutant", choices=list(MUTANTS))

    g = sub.add_parser("regress")
    g.add_argument("--seeds", type=int, default=5)
    g.add_argument("--tests", help="comma-separated subset")
    g.add_argument("--no-compile", action="store_true")

    m = sub.add_parser("mutate")
    m.add_argument("--mutants", help="comma-separated subset, e.g. M1,M4")
    m.add_argument("--tests", help="comma-separated subset")

    args = p.parse_args()
    if args.cmd == "compile":
        sys.exit(0 if compile_design(args.sim, args.mutant, not args.no_coverage, args.jobs) else 1)
    if args.cmd == "run":
        res = run_test(args.sim, args.test, args.seed, args.mutant)
        print(json.dumps(res, indent=2))
        sys.exit(0 if res["passed"] else 1)
    if args.cmd == "regress":
        sys.exit(regress(args))
    if args.cmd == "mutate":
        sys.exit(mutate(args))


if __name__ == "__main__":
    main()
