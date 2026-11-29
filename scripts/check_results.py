#!/usr/bin/env python3
"""Quality gate over reports/*.json, run after `regress` and `mutate`.

Fails (exit 1) unless
  * every regression simulation passed,
  * every injected mutant was caught,
  * no coverage metric dropped below its threshold (default 100%).

    python3 scripts/check_results.py [--reports DIR] [--min-coverage 100]

The point is that a change which silently loses a test, a check or a coverage bin turns CI red
instead of just rewriting the markdown reports.
"""
import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def check(reports: Path, min_coverage: float) -> list[str]:
    problems: list[str] = []

    reg = json.loads((reports / "regression.json").read_text())
    runs = reg["results"]
    if not runs:
        problems.append("regression.json has no simulations")
    failed = [f"{r['test']} seed {r['seed']}" for r in runs if not r["passed"]]
    if failed:
        problems.append(f"{len(failed)} of {len(runs)} simulations failed: " + ", ".join(failed[:5])
                        + (" ..." if len(failed) > 5 else ""))

    for name, m in reg["coverage"]["summary"].items():
        if m["pct"] < min_coverage:
            problems.append(f"coverage '{name}' is {m['pct']:.2f}% ({m['hit']}/{m['total']}), "
                            f"below {min_coverage:g}%")

    mut = json.loads((reports / "mutation.json").read_text())
    if not mut:
        problems.append("mutation.json has no mutants")
    missed = [m["mutant"] for m in mut if not m["caught"]]
    if missed:
        problems.append(f"{len(missed)} of {len(mut)} mutants escaped: " + ", ".join(missed))
    return problems


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--reports", type=Path, default=ROOT / "reports")
    ap.add_argument("--min-coverage", type=float, default=100.0)
    args = ap.parse_args()
    problems = check(args.reports, args.min_coverage)
    if problems:
        print("RESULTS GATE: FAIL")
        for p in problems:
            print(f"  - {p}")
        return 1
    print("RESULTS GATE: PASS (all simulations passed, all mutants caught, coverage at threshold)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
