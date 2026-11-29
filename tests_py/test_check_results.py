"""Self-test of the results gate (pure Python, no simulator needed): python3 -m pytest tests_py"""
import json
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
from check_results import check  # noqa: E402

REPORTS = Path(__file__).resolve().parent.parent / "reports"


def _copy(tmp_path):
    for f in ("regression.json", "mutation.json"):
        shutil.copy(REPORTS / f, tmp_path / f)
    return tmp_path


def test_committed_reports_pass():
    assert check(REPORTS, 100.0) == []


def test_failed_simulation_is_reported(tmp_path):
    d = _copy(tmp_path)
    reg = json.loads((d / "regression.json").read_text())
    reg["results"][3]["passed"] = False
    (d / "regression.json").write_text(json.dumps(reg))
    out = check(d, 100.0)
    assert len(out) == 1 and "1 of 100 simulations failed" in out[0]


def test_escaped_mutant_is_reported(tmp_path):
    d = _copy(tmp_path)
    mut = json.loads((d / "mutation.json").read_text())
    mut[6]["caught"] = False
    (d / "mutation.json").write_text(json.dumps(mut))
    out = check(d, 100.0)
    assert out == ["1 of 10 mutants escaped: M7"]


def test_coverage_drop_is_reported(tmp_path):
    d = _copy(tmp_path)
    reg = json.loads((d / "regression.json").read_text())
    name = "Functional: cg_txn"
    reg["coverage"]["summary"][name].update(hit=70, pct=round(70 / 72 * 100, 2))
    (d / "regression.json").write_text(json.dumps(reg))
    out = check(d, 100.0)
    assert len(out) == 1 and name in out[0]
    assert check(d, 95.0) == []  # threshold is adjustable
