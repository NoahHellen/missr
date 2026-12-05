"""The Python port must give the same answers as the R package.

`r_reference.json` holds results from missr 2.1.0 for R on every example and
benchmark dataset (see scripts/export_from_r.R).
"""

import json
import math
import warnings
from pathlib import Path

import pytest

import missr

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
        res = missr.missr(data, instrument=instrument)
    statistic, dof, p = ref["mcar"]
    assert close(m.statistic, statistic)
    assert m.degrees_freedom == dof
    assert close(m.p_value, p)

    a = missr.mar(data, instrument=instrument)
    assert a.result == ref["mar_result"]
    assert a.verdict == ref["mar_verdict"]
    assert len(a.tests) == len(ref["tests"])
    for (_, row), (variable, test, stat, pval) in zip(a.tests.iterrows(), ref["tests"]):
        assert (row["variable"], row["test"]) == (variable, test)
        assert close(row["statistic"], stat)
        assert close(row["p_value"], pval)
    assert list(map(list, zip(a.candidates["variable"], a.candidates["candidate"]))) == ref["candidates"]

    assert res.mechanism == ref["mechanism"]
    assert res.verdict == ref["verdict"]


@pytest.mark.parametrize("key, instrument", EXAMPLES)
def test_examples_match_r(key, instrument):
    data = missr.load_dataset(key.removesuffix("_inst"))
    check_against(data, instrument, REF["examples"][key])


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
