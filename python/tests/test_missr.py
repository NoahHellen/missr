import math
from types import SimpleNamespace

import pandas as pd
import pytest

from missr import MissrResult, mar, mcar, missr
from missr._core import combine_results

INST = {"employees": "employees_last_year"}


def test_input_checks(data):
    with pytest.raises(TypeError, match="Expected a data frame"):
        missr([1, 2])
    with pytest.raises(ValueError, match="There is no missing data"):
        missr(data["testscores"])
    with pytest.raises(ValueError, match="`alpha` must be"):
        missr(data["pollutionlevels"], alpha=2)
    with pytest.raises(ValueError, match="`verbose` must be"):
        missr(data["pollutionlevels"], verbose=None)
    with pytest.raises(TypeError, match="`instrument` must be a dict"):
        missr(data["companydata"], instrument="employees_last_year")


def test_returns_full_mcar_and_mar_results(data):
    res = missr(data["companydata"], instrument=INST)
    assert isinstance(res, MissrResult)
    assert res.mcar.statistic == mcar(data["companydata"]).statistic
    pd.testing.assert_frame_equal(res.mar.tests, mar(data["companydata"], instrument=INST).tests)
    assert res.instrument == INST


def test_passes_alpha_to_both_tests(data):
    res = missr(data["pollutionlevels"], alpha=0.01)
    assert res.alpha == res.mcar.alpha == res.mar.alpha == 0.01


def fake_mcar(p):
    return SimpleNamespace(p_value=p, alpha=0.05)


def fake_mar(result, untested=()):
    tests = pd.DataFrame(
        {
            "variable": ["x", *untested],
            "conclusion": ["No evidence of MNAR", *["Not testable"] * len(untested)],
        }
    )
    verdict = {
        "evidence_of_mnar": "Evidence of MNAR in `x`: whatever.",
        "no_evidence_of_mnar": "No evidence of MNAR.",
        "not_testable": "Could not test: no fully recorded columns.",
    }[result]
    return SimpleNamespace(result=result, tests=tests, verdict=verdict)


def combine(p, mar_res):
    mechanism, verdict = combine_results(fake_mcar(p), mar_res, 0.05)
    return SimpleNamespace(mechanism=mechanism, verdict=verdict)


def test_follows_the_answer_key():
    assert combine(0.5, fake_mar("no_evidence_of_mnar")).mechanism == "MCAR"
    assert combine(0.01, fake_mar("no_evidence_of_mnar")).mechanism == "MAR"
    assert combine(0.01, fake_mar("evidence_of_mnar")).mechanism == "MNAR"
    # Evidence of MNAR wins even when Little's test finds nothing.
    assert combine(0.5, fake_mar("evidence_of_mnar")).mechanism == "MNAR"
    assert combine(0.5, fake_mar("no_evidence_of_mnar")).verdict.startswith("Consistent with MCAR")
    assert combine(0.01, fake_mar("no_evidence_of_mnar")).verdict.startswith("Not MCAR, consistent with MAR")
    assert combine(0.01, fake_mar("evidence_of_mnar")).verdict.startswith("Evidence of MNAR in `x`")


def test_says_what_it_could_not_test():
    res = combine(0.01, fake_mar("not_testable"))
    assert res.mechanism is None
    assert "Could not test MAR against MNAR: no fully recorded" in res.verdict

    res = combine(0.5, fake_mar("not_testable"))
    assert res.mechanism == "MCAR"
    assert "Could not test MAR against MNAR" in res.verdict

    res = combine(math.nan, fake_mar("no_evidence_of_mnar"))
    assert res.mechanism is None
    assert res.verdict.startswith("Could not test for MCAR")

    res = combine(math.nan, fake_mar("not_testable"))
    assert res.mechanism is None
    assert res.verdict.startswith("Could not test: Little's")

    res = combine(0.01, fake_mar("no_evidence_of_mnar", untested=["colour"]))
    assert res.mechanism == "MAR"
    assert "Could not test `colour` for MNAR." in res.verdict


def test_prints_verdict_both_steps_and_tip(data):
    out = str(missr(data["companydata"]))
    assert "Not MCAR, consistent with MAR" in out
    assert "MCAR (Little's test): not MCAR (p < 0.001)" in out
    assert "MNAR (score test):    no evidence of MNAR" in out
    assert 'Try: missr(data, instrument={"employees": "employees_last_year"})' in out
    assert "use verbose=True" in out


def test_verbose_prints_both_tests(data):
    res = missr(data["companydata"], instrument=INST)
    assert "Evidence of MNAR in `employees`" in str(res)
    assert "score + instrument tests" in str(res)
    out = res.summary(verbose=True)
    assert "Little's MCAR test" in out
    assert "Null hypothesis: the data are MAR" in out
    assert "use verbose=True" not in out
    assert out == str(missr(data["companydata"], instrument=INST, verbose=True))


def test_matches_r_printed_output(data):
    # Line-for-line the R print, apart from the R-to-Python call syntax.
    expected = """\
Not MCAR, consistent with MAR: the recorded values differ between rows with
and without missing values, but there is no evidence of MNAR (this does not
prove MAR).

  MCAR (Little's test): not MCAR (p = 0.029)
  MNAR (score test):    no evidence of MNAR (smallest adjusted p = 0.31)

Tip: this check is much more reliable with an instrument: a fully recorded
  column linked to the column with gaps that doesn't affect whether it is
  missing (e.g. the same measurement from last year).
  No candidate for `rbc`: consider adding one to your data.

For the statistics behind this, use verbose=True."""
    assert str(missr(data["healthcheck"])) == expected


def test_labels_example_datasets(data):
    assert missr(data["pollutionlevels"]).mechanism == "MCAR"
    assert missr(data["healthcheck"]).mechanism == "MAR"
    assert missr(data["companydata"], instrument=INST).mechanism == "MNAR"


def test_accepts_polars_style_frames(data):
    class Frame:
        def to_pandas(self):
            return data["healthcheck"]

    assert missr(Frame()).mechanism == "MAR"


def test_missr_gives_no_mechanism_when_mnar_or_mar():
    from test_mar import bending_mar_data

    res = missr(bending_mar_data())
    assert res.mechanism is None
    assert res.verdict.startswith("Not MCAR. MNAR or MAR in `y`")
    assert "MNAR or MAR, unclear" in str(res)


def test_confirm_tip_names_a_column_with_evidence_of_mnar():
    from types import SimpleNamespace

    from missr._format import instrument_advice

    res = SimpleNamespace(
        result="evidence_of_mnar",
        driven_by=["b"],
        tests=pd.DataFrame(
            {"variable": ["a", "b"], "test": "score", "instrument": [None, None], "p_value": [0.5, 0.001]}
        ),
        candidates=pd.DataFrame({"variable": ["a", "b"], "candidate": ["ca", "cb"], "correlation": 0.5}),
    )
    assert instrument_advice(res)[2] == '  Try: mar(data, instrument={"b": "cb"})'
