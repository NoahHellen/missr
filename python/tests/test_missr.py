import math
from types import SimpleNamespace

import pandas as pd
import pytest

from missr import MissrResult, mar, mcar, missr
from missr._core import combine_results
from missr._format import NOTE_UNCONFIRMED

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
    res = missr(data["pollutionlevels"], alpha=0.05)
    assert res.alpha == res.mcar.alpha == res.mar.alpha == 0.05
    assert missr(data["pollutionlevels"]).alpha == 0.01


CONCLUSION = {
    "evidence_of_mnar": "Evidence of MNAR",
    "mnar_ruled_out": "MNAR ruled out",
    "mnar_or_mar": "MNAR or MAR",
    "no_evidence_of_mnar": "No evidence of MNAR",
    "not_testable": "Not testable",
}


def fake_mar(result, link_p=0.5, note=None):
    return SimpleNamespace(
        result=result,
        driven_by=["x"] if result in ("evidence_of_mnar", "mnar_or_mar") else [],
        tests=pd.DataFrame(
            {"variable": ["x"], "test": ["score"], "conclusion": [CONCLUSION[result]], "note": [note]}
        ),
        link=pd.DataFrame({"variable": ["x"], "p_value": [link_p], "p_adjusted": [link_p]}),
        verdict="MNAR in `x` (confident): whatever.",
    )


def combine(p, result, power=0.9, link_p=0.5, note=None):
    mechanism, verdict, show_help = combine_results(
        SimpleNamespace(p_value=p, power=power, alpha=0.01), fake_mar(result, link_p, note), 0.01
    )
    return SimpleNamespace(mechanism=mechanism, verdict=verdict, help=show_help)


def test_names_a_mechanism_only_when_confident():
    assert combine(0.5, "mnar_ruled_out").mechanism == "MCAR"
    assert combine(0.001, "mnar_ruled_out").mechanism == "MAR"
    # The gaps follow a recorded column: not MCAR even if Little's test agrees.
    assert combine(0.5, "mnar_ruled_out", link_p=0.001).mechanism == "MAR"
    assert combine(0.001, "evidence_of_mnar").mechanism == "MNAR"
    assert combine(0.5, "evidence_of_mnar").mechanism == "MNAR"
    assert combine(0.5, "mnar_ruled_out").verdict.startswith("MCAR (confident)")
    assert combine(0.001, "mnar_ruled_out").verdict.startswith("MAR (confident)")
    # Without MNAR ruled out, no mechanism.
    for result in ("no_evidence_of_mnar", "mnar_or_mar", "not_testable"):
        assert combine(0.001, result).mechanism is None
        assert combine(0.5, result).mechanism is None
    # MCAR needs power too.
    assert combine(0.5, "mnar_ruled_out", power=0.5).mechanism is None


def test_says_why_it_cant_tell_and_whether_help_exists():
    res = combine(0.001, "no_evidence_of_mnar")
    assert res.verdict.startswith("Not MCAR, but can't tell whether it is MAR or MNAR")
    assert res.help

    res = combine(0.5, "no_evidence_of_mnar", power=0.3)
    assert res.verdict.startswith("Not enough data to tell")
    assert "More rows would help" in res.verdict
    assert not res.help

    res = combine(0.5, "no_evidence_of_mnar")
    assert res.verdict.startswith("The gaps look random (MCAR), but this isn't certain")
    assert res.help

    res = combine(0.5, "mnar_or_mar", note=NOTE_UNCONFIRMED)
    assert res.verdict.startswith("Not MCAR, but can't tell")
    assert "signs of MNAR in `x`" in res.verdict

    assert "No column could be tested for MNAR" in combine(0.001, "not_testable").verdict
    assert combine(math.nan, "no_evidence_of_mnar").verdict.startswith(
        "Can't tell. Little's test statistic could not be computed"
    )


def test_prints_verdict_both_steps_and_what_would_help(data):
    res = missr(data["companydata"])
    assert res.mechanism is None
    out = str(res)
    assert "Not MCAR, but can't tell whether it is MAR or MNAR" in out
    assert "MCAR (Little's test):          not MCAR (p < 0.001)" in out
    assert "MNAR (score test):" in out
    assert "What would help" in out
    assert 'Try: missr(data, instrument={"employees": "employees_last_year"})' in out
    assert "use verbose=True" in out


def test_verbose_prints_both_tests(data):
    res = missr(data["companydata"], instrument=INST)
    assert "MNAR in `employees` (confident)" in str(res)
    assert "score + instrument tests" in str(res)
    assert res.next_steps == []
    out = res.summary(verbose=True)
    assert "Little's MCAR test" in out
    assert "Null hypothesis: the data are MAR" in out
    assert "Do the gaps follow a recorded column" in out
    assert "use verbose=True" not in out
    assert out == str(missr(data["companydata"], instrument=INST, verbose=True))


def test_matches_r_printed_output(data):
    # Line-for-line the R print, apart from the R-to-Python call syntax.
    expected = """\
Not MCAR, but can't tell whether it is MAR or MNAR. The MNAR check found
nothing, but it isn't strong enough here to rule MNAR out.

  MCAR (Little's test):          no difference found, too little data (p = 0.029, power 5%)
  Gaps follow a recorded column: yes (smallest adjusted p = 0.0066)
  MNAR (score test):             no evidence of MNAR, not ruled out (smallest adjusted p = 0.31)

What would help:
- An instrument for `rbc`. An instrument is a fully recorded column that is
  linked to the column with gaps but doesn't itself affect whether values
  go missing. For example, last year's staff count is an instrument for
  this year's.
  No candidate in your data for `rbc`: consider adding one.

For the statistics behind this, use verbose=True."""
    assert str(missr(data["healthcheck"])) == expected


def test_labels_example_datasets(data):
    assert missr(data["pollutionlevels"]).verdict.startswith("Not enough data to tell")
    assert missr(data["healthcheck"]).verdict.startswith("Not MCAR, but can't tell")
    assert missr(data["companydata"], instrument=INST).mechanism == "MNAR"


def test_accepts_polars_style_frames(data):
    class Frame:
        def to_pandas(self):
            return data["healthcheck"]

    assert missr(Frame()).verdict.startswith("Not MCAR, but can't tell")


def test_missr_gives_no_mechanism_when_missingness_bends():
    from test_mar import bending_mar_data

    res = missr(bending_mar_data())
    assert res.mechanism is None
    assert res.verdict.startswith("Not MCAR, but can't tell whether it is MAR or MNAR")
    assert "curved way" in res.verdict
    assert "MNAR or MAR, unclear" in str(res)
