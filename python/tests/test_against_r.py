"""The Python port must give the same answers as the R package.

`r_reference.json` holds results from missr 2.2.0 for R on every example and
benchmark dataset (see scripts/export_from_r.R), including the learned
model's features and probabilities.
"""

import json
import math
import warnings
from pathlib import Path

import pytest

import missr
from missr._likely import mechanism_features

REF = json.loads((Path(__file__).parent / "r_reference.json").read_text())
BENCH = missr.load_benchmarks().set_index("id")

EXAMPLES = [
    ("pollutionlevels", None),
    ("healthcheck", None),
    ("animalhealth", None),
    ("companydata", None),
    ("companydata_inst", {"employees": "employees_last_year"}),
]


def close(a, b, rel=1e-6):
    a_missing = a is None or math.isnan(a)
    b_missing = b is None or (isinstance(b, float) and math.isnan(b))
    if a_missing or b_missing:
        return a_missing and b_missing
    return math.isclose(a, b, rel_tol=rel, abs_tol=1e-12)


def check_against(data, instrument, ref):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        m = missr.mcar(data)
        res = missr.missr(data, instrument=instrument, model=True)
    statistic, dof, p, power = ref["mcar"]
    assert close(m.statistic, statistic)
    assert m.degrees_freedom == dof
    assert close(m.p_value, p)
    assert close(m.power, power)

    a = missr.mar(data, instrument=instrument)
    assert a.result == ref["mar_result"]
    assert a.verdict == ref["mar_verdict"]
    assert len(a.tests) == len(ref["tests"])
    for (_, row), (variable, test, stat, pval, power, conclusion, note) in zip(
        a.tests.iterrows(), ref["tests"]
    ):
        assert (row["variable"], row["test"]) == (variable, test)
        assert close(row["statistic"], stat)
        assert close(row["p_value"], pval)
        assert close(row["power"], power)
        assert row["conclusion"] == conclusion
        assert (None if missr._format.is_missing(row["note"]) else row["note"]) == note
    assert len(a.link) == len(ref["link"])
    for (variable, p_link), (_, row) in zip(ref["link"], a.link.iterrows()):
        assert row["variable"] == variable
        assert close(row["p_value"], p_link)
    assert list(map(list, zip(a.candidates["variable"], a.candidates["candidate"]))) == ref["candidates"]

    feats = mechanism_features(data)
    assert len(feats) == len(ref["features"])
    for (name, row), (variable, *values) in zip(feats.iterrows(), ref["features"]):
        assert name == variable
        for got, want in zip(row.to_numpy(dtype=float), values):
            assert close(got, want, rel=1e-5), (variable, list(row.index), got, want)

    assert res.mechanism == ref["mechanism"]
    assert res.confident == ref["confident"]
    assert close(res.probability, ref["probability"], rel=1e-5)
    assert len(res.columns) == len(ref["columns"])
    for (_, row), (variable, likely, p_mcar, p_mar, p_mnar, reason) in zip(res.columns.iterrows(), ref["columns"]):
        assert (row["variable"], row["likely"], row["reason"]) == (variable, likely, reason)
        for got, want in zip((row["MCAR"], row["MAR"], row["MNAR"]), (p_mcar, p_mar, p_mnar)):
            assert close(got, want, rel=1e-5)
    assert res.verdict == ref["verdict"]
    assert [line.replace("instrument=", "") for line in res.next_steps] == [
        _r_to_py_call(line) for line in ref["next_steps"]
    ]
    # New in 2.4.0: questions not asked, what missr assumed, the likely story.
    assert a.assumptions == ref["mar_assumptions"]
    assert [list(r) for r in a.skips.itertuples(index=False)] == ref["skips"]
    assert m.left_out == ref["mcar_left_out"]
    assert res.assumptions == ref["assumptions"]
    # Line for line, up to the tip's last sentence: R names haven, Python
    # pyreadstat.
    assert _before_tip_end(res.story) == [_r_to_py_text(line) for line in _before_tip_end(ref["story"])]
    assert res.findings == ref["findings"]


def _before_tip_end(lines):
    for i, line in enumerate(lines):
        if line.startswith("with the question or measurement"):
            return lines[:i]
    return lines


def _r_to_py_text(line):
    """An R line of the likely story, as the Python package prints it."""
    import re

    line = line.replace("missr(data, model = TRUE, labels = c(", "missr(data, model=True, labels={")
    line = re.sub(r'(\w+) = "\.\.\."', r'"\1": "..."', line)
    if "labels={" in line:
        line = line.removesuffix("))") + "})"
    return line


def _r_to_py_call(line):
    """The R "Try:" line, in the form the Python check compares."""
    import re

    m = re.match(r'^(\s*Try: \w+\(data, )instrument = c\((\w+) = "(.*)"\)\)$', line)
    if not m:
        return line
    return f'{m.group(1)}{{"{m.group(2)}": "{m.group(3)}"}})'


@pytest.mark.parametrize("key, instrument", EXAMPLES)
def test_examples_match_r(key, instrument):
    data = missr.load_dataset(key.removesuffix("_inst"))
    check_against(data, instrument, REF["examples"][key])


def load_questionnaire():
    """The made-up questionnaire of the R tests (make_questionnaire_test())."""
    import pandas as pd

    d = pd.read_csv(Path(__file__).parent / "questionnaire.csv.gz")
    likert = ["never", "sometimes", "often", "always"]
    for col in ("l1", "l2", "l3"):
        d[col] = pd.Categorical(d[col], categories=likert, ordered=True)
    return d


def test_questionnaire_matches_r():
    # Skip logic, ordered and unordered categories, and the pieces model
    # (drawn with R's random numbers, so the probabilities match too).
    check_against(load_questionnaire(), None, REF["examples"]["questionnaire"])


@pytest.mark.parametrize("bench_id", list(REF["benchmarks"]))
def test_benchmarks_match_r(bench_id):
    row = BENCH.loc[bench_id]
    check_against(row["data"], None, REF["benchmarks"][bench_id]["plain"])
    check_against(row["data"], row["instrument"], REF["benchmarks"][bench_id]["inst"])


def test_mcar_statistic_matches_r_test_suite():
    # The values asserted by the R package's own tests.
    out = missr.mcar(missr.load_dataset("pollutionlevels"))
    assert out.statistic == pytest.approx(1.4909763, rel=1e-7)
    assert out.degrees_freedom == 3
    assert out.p_value == pytest.approx(0.684354552, rel=1e-7)
    assert out.missing_patterns == 2
