#!/usr/bin/env python3
"""
Merge Verilator coverage.dat files and summarise them.

    python3 scripts/cov_report.py build/verilator/golden/runs/*/coverage.dat

Reports:
  * functional coverage per covergroup (ignore / illegal bins excluded)
  * SVA cover properties
  * DUT code coverage (line, branch, expression, toggle) for the bridge only
"""
import re
import sys
from collections import defaultdict
from pathlib import Path

DUT = "axi_lite_apb_bridge"
EXCLUSIONS = Path(__file__).with_name("cov_exclusions.txt")


def load_exclusions():
    rules = []
    if EXCLUSIONS.exists():
        for line in EXCLUSIONS.read_text().splitlines():
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            cat, rx, reason = (x.strip() for x in re.split(r"\s+\|\s+", line, maxsplit=2))
            rules.append((cat, re.compile(rx), reason))
    return rules
LINE_RE = re.compile(r"^C '(.*)' (\d+)$")


def parse_key(key):
    fields = {}
    for part in key.split("\x01"):
        if "\x02" in part:
            k, v = part.split("\x02", 1)
            fields[k] = v
    return fields


def merge(paths):
    """Sum hit counts per coverage point across files."""
    counts = defaultdict(int)
    for p in paths:
        with open(p, errors="replace") as f:
            for line in f:
                m = LINE_RE.match(line.rstrip("\n"))
                if m:
                    counts[m.group(1)] += int(m.group(2))
    return counts


def summarize(paths, merged_out=None):
    counts = merge(paths)
    if merged_out:
        with open(merged_out, "w") as f:
            f.write("# SystemC::Coverage-3\n")
            for k, v in counts.items():
                f.write(f"C '{k}' {v}\n")

    rules = load_exclusions()
    excluded = defaultdict(list)
    groups = defaultdict(lambda: {"hit": 0, "total": 0, "missed": []})
    for key, n in counts.items():
        fl = parse_key(key)
        page = fl.get("page", "")
        if page.startswith("v_covergroup/"):
            if fl.get("Bt") in ("ignore", "illegal"):
                continue
            cat = "Functional: " + page.split("::")[-1]
            name = fl.get("h", "").split("::")[-1]
        elif page == "v_user/axi_apb_sva":
            cat = "SVA cover properties"
            name = fl.get("o", "") or fl.get("h", "")
        elif page.endswith("/" + DUT) and page.split("/")[0] in ("v_line", "v_branch", "v_expr", "v_toggle"):
            kind = {"v_line": "line", "v_branch": "branch", "v_expr": "expression", "v_toggle": "toggle"}[page.split("/")[0]]
            cat = f"DUT code: {kind}"
            name = f"line {fl.get('l')} {fl.get('o', '')}".strip()
        else:
            continue
        rule = next((r for r in rules if r[0] == cat and r[1].search(name)), None)
        if rule and n == 0:
            excluded[cat].append((name, rule[2]))
            continue
        g = groups[cat]
        g["total"] += 1
        if n > 0:
            g["hit"] += 1
        else:
            g["missed"].append(name)

    summary = {}
    func_hit = func_total = 0
    for cat in sorted(groups):
        g = groups[cat]
        summary[cat] = {"hit": g["hit"], "total": g["total"],
                        "pct": 100.0 * g["hit"] / g["total"] if g["total"] else 100.0,
                        "missed": sorted(g["missed"])}
        if cat.startswith("Functional"):
            func_hit += g["hit"]
            func_total += g["total"]
    if func_total:
        summary["Functional: all covergroups"] = {"hit": func_hit, "total": func_total,
                                                  "pct": 100.0 * func_hit / func_total, "missed": []}
    return {"files": len(paths), "summary": summary,
            "excluded": {c: sorted(v) for c, v in excluded.items()}}


def to_markdown(cov):
    lines = ["# Coverage report", "", f"Merged from {cov['files']} simulation(s).", "",
             "| Metric | Hit | Total | Coverage |", "| --- | --- | --- | --- |"]
    for cat, v in cov["summary"].items():
        lines.append(f"| {cat} | {v['hit']} | {v['total']} | {v['pct']:.2f}% |")
    if cov.get("excluded"):
        lines += ["", "## Exclusions (unreachable by design, see scripts/cov_exclusions.txt)", "",
                  "| Metric | Points excluded | Reason |", "| --- | --- | --- |"]
        for cat, items in cov["excluded"].items():
            reasons = sorted({r for _, r in items})
            for r in reasons:
                lines.append(f"| {cat} | {sum(1 for _, x in items if x == r)} | {r} |")
    holes = [(c, v["missed"]) for c, v in cov["summary"].items() if v["missed"]]
    if holes:
        lines += ["", "## Holes", ""]
        for cat, missed in holes:
            lines.append(f"**{cat}**")
            lines += [f"- {m}" for m in missed[:60]]
            if len(missed) > 60:
                lines.append(f"- ... and {len(missed) - 60} more")
            lines.append("")
    return "\n".join(lines) + "\n"


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    print(to_markdown(summarize([Path(p) for p in sys.argv[1:]])))
