import math
import re
import warnings
from types import SimpleNamespace

import numpy as np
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
    with pytest.raises(ValueError, match="`model` must be"):
        missr(data["pollutionlevels"], model=None)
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
    mechanism, verdict, show_help, _ = combine_results(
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


def test_by_default_names_no_mechanism_it_isnt_confident_of(data):
    res = missr(data["companydata"])
    assert res.mechanism is None
    assert not res.confident
    assert math.isnan(res.probability)
    assert len(res.columns) == 0
    assert not res.model
    assert res.verdict.startswith("Not MCAR, but can't tell whether it is MAR or MNAR")
    out = str(res)
    assert "Learned model" not in out
    assert "use model=True" in out
    assert "use model=True" not in str(missr(data["companydata"], instrument=INST))


def test_model_prints_verdict_both_steps_and_what_would_help(data):
    res = missr(data["companydata"], model=True)
    assert res.mechanism == "MNAR"
    assert not res.confident
    out = str(res)
    assert re.search(r"Best guess: [a-z ]+ MNAR \([0-9]+% likely\)", out)
    assert "best guess" in res.verdict
    assert "`product_rating`: MCAR" in out
    assert "So it isn't MCAR" in out
    out_v = res.summary(verbose=True)
    assert "MNAR in `employees` (estimated probability" in out_v
    assert "Learned model, per column:     `product_rating`: MCAR" in out_v
    assert "MCAR (Little's test):          not MCAR (p < 0.001)" in out_v
    assert "MNAR (score test):" in out_v
    assert "What would help" in out
    assert 'Try: missr(data, instrument={"employees": "employees_last_year"})' in out
    assert "use verbose=True" in out
    assert "use model=True" not in out


def test_verbose_prints_both_tests(data):
    res = missr(data["companydata"], instrument=INST)
    assert "Answer: MNAR in `employees`" in str(res)
    assert "MNAR in `employees` (confident)" in res.summary(verbose=True)
    assert "score + instrument tests" in res.summary(verbose=True)
    assert res.next_steps == []
    out = res.summary(verbose=True)
    assert "Little's MCAR test" in out
    assert "Null hypothesis: the data are MAR" in out
    assert "Do the gaps follow a recorded column" in out
    assert "use verbose=True" not in out
    assert out == str(missr(data["companydata"], instrument=INST, verbose=True))


def test_matches_r_printed_output(data):
    # Line-for-line the R print, apart from the R-to-Python call syntax and
    # the imputation tool named (mice in R, IterativeImputer in Python).
    expected = """\
Values can go missing in three ways:
  MCAR  Missing completely at random: pure chance decides which values
        are lost, like a coin toss.
  MAR   Missing at random (despite the name, not pure chance): the gaps
        depend on other columns you recorded. For example, older people
        skip a question more often.
  MNAR  Missing not at random: the gaps depend on the missing values
        themselves. For example, people with high incomes don't report
        their income.

Answer: not pure chance, so not MCAR. Something decides which values go
missing, but missr can't tell whether it is other columns you recorded
(MAR) or the missing values themselves (MNAR).

Best guess: leaning towards MAR (51% likely): the gaps in `rbc` seem to
depend on other columns you recorded. MNAR is also possible (49%). This
guess comes from a model trained on thousands of datasets where the cause
was known. It is not proof.

A likely story (a guess from the patterns, not a finding):
The gaps in `rbc` are more common among younger people (about 8% missing,
against 0% for the rest). For example, these people may see it as less
relevant to them, find it harder to give, or drop out before it is
recorded. That would make the gaps depend on something you recorded,
whatever the values would have been: MAR. If instead the values themselves
decided (say, the highest ones going unrecorded), it would be MNAR. The
data can't rule that out. Check whether this fits how your data were
collected.

Tip: this story would be clearer if missr knew what your columns mean. Tell
it what each one records, for example:
  missr(data, model=True, labels={"age": "...", "rbc": "..."})
with the question or measurement in place of each "..." (e.g. "Works full
time"). If your data come from SPSS or Stata, read them with pyreadstat
instead and pass labels=meta.column_names_to_labels.

What missr found:

1. `rbc` is missing more often where `age` is lower (`age` averages 16.5
   where `rbc` is missing, against 49.7 where it was recorded).
   - So it isn't MCAR: pure chance wouldn't make the gaps follow `age`.
   - It fits MAR: something linked to lower `age` may stop `rbc` being
     recorded, whatever its value.
   - It could still be MNAR, if the values of `rbc` themselves decide what
     goes missing. missr's check found no sign of this, but isn't strong
     enough here to rule it out.

What this means for you:
  Don't just drop the rows with gaps: the rows left may not represent the
  whole data. Filling the gaps in using the other columns (multiple
  imputation, e.g. scikit-learn's IterativeImputer) handles MAR. In case it
  is MNAR, also check how much your results change if the missing values
  were higher or lower than the filled-in ones (a sensitivity analysis).

What would help:
- An instrument for `rbc`. An instrument is a fully recorded column that is
  linked to the column with gaps but doesn't itself affect whether values
  go missing. For example, last year's staff count is an instrument for
  this year's.
  No candidate in your data for `rbc`: consider adding one.

For the tests and numbers behind this, use verbose=True."""
    assert str(missr(data["healthcheck"], model=True)) == expected


def test_labels_example_datasets(data):
    assert missr(data["pollutionlevels"], model=True).mechanism == "MCAR"
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        assert missr(data["animalhealth"], model=True).mechanism == "MCAR"
    assert missr(data["healthcheck"], model=True).mechanism in ("MAR", "MNAR")
    assert list(missr(data["companydata"], model=True).columns["likely"]) == ["MCAR", "MNAR"]
    res = missr(data["companydata"], instrument=INST)
    assert res.mechanism == "MNAR"
    assert res.confident
    assert math.isnan(res.probability)


def test_per_column_probabilities_sum_to_one(data):
    res = missr(data["companydata"], model=True)
    assert list(res.columns.columns) == ["variable", "likely", "MCAR", "MAR", "MNAR", "reason"]
    assert list(res.columns["variable"]) == ["product_rating", "employees"]
    sums = res.columns[["MCAR", "MAR", "MNAR"]].sum(axis=1)
    assert sums.to_numpy() == pytest.approx([1.0, 1.0])
    assert 0 < res.probability <= 1


def test_model_says_why_in_terms_of_the_data(data):
    res = missr(data["companydata"], model=True)
    reasons = dict(zip(res.columns["variable"], res.columns["reason"]))
    assert "look random" in reasons["product_rating"]
    assert "low values seem to be the ones going missing" in reasons["employees"]
    assert reasons["employees"] in res.verdict
    res = missr(data["healthcheck"], model=True)
    assert "`rbc` is missing more often where `age` is lower" in res.verdict


def test_reason_names_the_level_of_a_categorical_driver():
    rng = np.random.default_rng(1)
    n = 400
    df = pd.DataFrame({"age": rng.normal(50, 10, n), "group": rng.choice(["a", "b"], n)})
    df["income"] = 2 * df["age"] + rng.normal(size=n)
    df.loc[(df["group"] == "b") & (rng.uniform(size=n) < 0.5), "income"] = np.nan
    from missr._likely import column_reason
    from missr._checks import prepare_data

    reason = column_reason("income", "MAR", prepare_data(df))
    assert reason.startswith('`income` is missing more often when `group` is "b"')


def test_formal_tests_override_the_model(data):
    res = missr(data["companydata"], instrument=INST, model=True)
    emp = res.columns[res.columns["variable"] == "employees"].iloc[0]
    assert (emp["MCAR"], emp["MAR"], emp["MNAR"]) == (0.0, 0.0, 1.0)


def test_says_when_the_model_has_nothing_to_go_on():
    rng = np.random.default_rng(1)
    df = pd.DataFrame({"x": pd.Categorical(list("abc") * 40), "y": rng.normal(size=120)})
    df.loc[:9, "x"] = np.nan
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        res = missr(df, model=True)
    assert len(res.columns) == 0
    assert not res.confident
    assert math.isnan(res.probability)


def test_accepts_polars_style_frames(data):
    class Frame:
        def to_pandas(self):
            return data["healthcheck"]

    assert missr(Frame(), model=True).verdict.startswith("Leaning towards MAR")


def test_missr_isnt_confident_when_missingness_bends():
    from test_mar import bending_mar_data

    # Missing by design below x = 8, where x predicts y: the case most easily
    # mistaken for MNAR. The best guess may be wrong; it must not be
    # confident, and the score test must say why it is unclear.
    res = missr(bending_mar_data(), model=True)
    assert not res.confident
    assert "curved way" in res.mar.verdict
    assert "MNAR or MAR, unclear" in res.summary(verbose=True)
    assert "missr's check found hints of this" in str(res)


def _flat(lines):
    return re.sub(r"\s+", " ", " ".join(lines))


def test_by_default_explains_its_answer_in_plain_words(data):
    out = str(missr(data["companydata"])).splitlines()
    assert out[0] == "Values can go missing in three ways:"
    assert any(line.startswith("  MCAR  Missing completely at random") for line in out)
    assert any(line.startswith("Answer: not pure chance, so not MCAR") for line in out)
    assert "What this means for you:" in out
    assert not any("Little's test" in line for line in out)
    assert not any("p = " in line for line in out)


def test_findings_name_the_group_the_gaps_follow_and_say_what_it_means():
    rng = np.random.default_rng(1)
    n = 300
    group = rng.choice(["a", "b"], n)
    y = rng.normal(size=n) + 3 * (group == "b")
    y[rng.uniform(size=n) < np.where(group == "b", 0.5, 0.05)] = np.nan
    res = missr(pd.DataFrame({"group": group, "z": rng.normal(size=n), "y": y}))
    out = _flat(res.findings)
    assert "Whether `y` is missing depends strongly on `group`:" in out
    assert re.search(r'`group` is "b": [0-9]+ of [0-9]+ missing \([0-9]+%\)', out)
    assert "So it isn't MCAR" in out
    assert 'It fits MAR: something about rows where `group` is "b"' in out
    assert "`y` were probably high too" in out
    assert "That fits MNAR as well" in out
    assert "Which is right depends on why `y` is missing" in out
    assert "What missr found:" in str(res)


def test_findings_call_evenly_spread_gaps_mcar_like_and_keep_mnar_open(data):
    out = _flat(missr(data["pollutionlevels"]).findings)
    assert "The gaps in `noise` are spread evenly" in out
    assert "That fits MCAR" in out
    assert "No sign of MAR: the gaps don't follow `light`, `visual` or `air`" in out
    assert "missr can't rule out MNAR" in out


def test_findings_say_when_two_columns_go_missing_together():
    rng = np.random.default_rng(2)
    n = 200
    a, b = rng.normal(size=n), rng.normal(size=n)
    gone = rng.uniform(size=n) < 0.2
    a[gone] = np.nan
    b[gone | (rng.uniform(size=n) < 0.1)] = np.nan
    out = _flat(missr(pd.DataFrame({"x": rng.normal(size=n), "a": a, "b": b})).findings)
    assert "Where `a` is missing, `b` always is too." in out


def test_findings_are_numbered_wrapped_lines(data):
    f = missr(data["companydata"]).findings
    assert f[0].startswith("1. ")
    assert all(len(line) < 77 for line in f)
