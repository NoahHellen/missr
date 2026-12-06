import numpy as np
import pandas as pd
import pytest

from missr import MarResult, mar, mnar
from missr._stats import holm

INST = {"employees": "employees_last_year"}


def test_accepts_a_data_frame_only():
    with pytest.raises(TypeError, match="Expected a data frame"):
        mar([1, 2])


def test_accepts_data_with_missing_values_only(data):
    with pytest.raises(ValueError, match="There is no missing data"):
        mar(data["testscores"])
    with pytest.raises(ValueError, match="There is no missing data"):
        mnar(data["testscores"])


def test_checks_alpha_and_verbose(data):
    with pytest.raises(ValueError, match="`alpha`"):
        mar(data["healthcheck"], alpha=2)
    with pytest.raises(ValueError, match="`verbose`"):
        mar(data["healthcheck"], verbose=None)


def test_text_columns_are_categories_without_warning(data, recwarn):
    res = mar(data["animalhealth"])
    assert isinstance(res, MarResult)
    # A single categorical column carries no information for the score test.
    assert res.result == "not_testable"
    assert "numeric columns" in res.verdict

    rng = np.random.default_rng(5)
    n = 500
    d = pd.DataFrame({"g": rng.choice(["a", "b", "c"], n), "x": rng.normal(size=n)})
    d["y"] = d["x"] + (d["g"] == "b") + rng.normal(size=n)
    d.loc[rng.choice(n, 100, replace=False), "y"] = np.nan
    res = mar(d)
    assert not np.isnan(res.tests["p_value"].iloc[0])
    assert len(recwarn) == 0


def test_documented_structure(data):
    res = mar(data["healthcheck"])
    assert list(res.tests.columns) == [
        "variable", "test", "instrument", "statistic", "p_value", "p_adjusted", "conclusion", "note",
    ]
    assert list(res.candidates.columns) == ["variable", "candidate", "correlation"]
    assert isinstance(res.verdict, str)
    assert res.result in {"evidence_of_mnar", "no_evidence_of_mnar", "not_testable"}


def test_bad_instrument_input_gives_clear_errors(data):
    cd = data["companydata"]
    with pytest.raises(TypeError, match="must be a dict"):
        mar(cd, instrument="employees_last_year")
    with pytest.raises(ValueError, match="must be columns with missing values"):
        mar(cd, instrument={"sales": "employees_last_year"})
    with pytest.raises(ValueError, match="fully recorded column"):
        mar(cd, instrument={"employees": "product_rating"})
    with pytest.raises(ValueError, match="fully recorded column"):
        mar(cd, instrument={"employees": "not_a_column"})
    d = pd.DataFrame({"y": [1, np.nan, 3, 4], "g": ["a", "b", "a", "b"]})
    with pytest.raises(ValueError, match="numeric column"):
        mar(d, instrument={"y": "g"})


def test_p_values_are_holm_adjusted_together(data):
    res = mar(data["companydata"], instrument=INST)
    assert len(res.tests) == 3
    np.testing.assert_allclose(res.tests["p_adjusted"], holm(res.tests["p_value"].to_numpy()))


def test_holm_matches_r():
    # p.adjust(c(0.01, 0.04, 0.03, 0.2), "holm")
    np.testing.assert_allclose(holm(np.array([0.01, 0.04, 0.03, 0.2])), [0.04, 0.09, 0.09, 0.2])


def test_mar_and_mnar_give_identical_results(data):
    a = mar(data["companydata"], instrument=INST)
    b = mnar(data["companydata"], instrument=INST)
    pd.testing.assert_frame_equal(a.tests, b.tests)
    assert a.verdict == b.verdict


def test_no_fully_recorded_columns_is_not_testable():
    rng = np.random.default_rng(1)
    d = pd.DataFrame({"a": rng.normal(size=50), "b": rng.normal(size=50)})
    d.loc[0:9, "a"] = np.nan
    d.loc[10:19, "b"] = np.nan
    res = mar(d)
    assert res.tests["p_value"].isna().all()
    assert (res.tests["conclusion"] == "Not testable").all()
    assert res.result == "not_testable"
    assert res.verdict.startswith("Could not test")
    assert "no fully recorded columns" in res.verdict


def test_factor_with_more_than_two_levels_is_not_score_tested():
    rng = np.random.default_rng(2)
    d = pd.DataFrame({"x": rng.normal(size=200), "g": rng.choice(["a", "b", "c"], 200)})
    d.loc[:29, "g"] = None
    res = mar(d)
    assert np.isnan(res.tests["p_value"].iloc[0])
    assert "numeric column" in res.tests["note"].iloc[0]


def test_two_level_factor_is_score_tested_as_0_1():
    rng = np.random.default_rng(3)
    x = rng.normal(size=300)
    d = pd.DataFrame({"x": x, "g": np.where(x + rng.normal(size=300) > 0, "y", "n").astype(object)})
    d.loc[rng.choice(300, 60, replace=False), "g"] = None
    assert not np.isnan(mar(d).tests["p_value"].iloc[0])


def test_weak_instrument_gets_a_note():
    rng = np.random.default_rng(4)
    n = 400
    d = pd.DataFrame({"x": rng.normal(size=n), "w": rng.normal(size=n)})
    d["y"] = d["x"] + rng.normal(size=n)
    d.loc[rng.choice(n, 80, replace=False), "y"] = np.nan
    res = mar(d, instrument={"y": "w"})
    inst = res.tests[res.tests["test"] == "instrument"]
    assert "Weak instrument" in inst["note"].iloc[0]


def test_candidates_are_suggested_but_never_used(data):
    res = mar(data["companydata"])
    assert not (res.tests["test"] == "instrument").any()
    assert res.tests["instrument"].isna().all()
    assert "employees_last_year" in set(res.candidates["candidate"])
    out = str(res)
    assert "much more reliable with an instrument" in out
    assert 'Try: mar(data, instrument={"employees": "employees_last_year"})' in out
    assert "No candidate for `product_rating`" in out


def test_instrument_is_left_out_of_score_model(data):
    res = mar(data["companydata"], instrument=INST)
    score = res.tests[(res.tests["test"] == "score") & (res.tests["variable"] == "employees")]
    assert score["instrument"].iloc[0] == "employees_last_year"
    assert "employees" not in set(res.candidates["variable"])


def test_verbose_only_changes_printing(data):
    quiet = mar(data["companydata"], verbose=False)
    loud = mar(data["companydata"], verbose=True)
    pd.testing.assert_frame_equal(quiet.tests, loud.tests)
    assert quiet.verdict == loud.verdict
    assert "verbose=True" in str(quiet)
    assert "Null hypothesis: the data are MAR" in str(loud)
    assert "Assumptions" in str(loud)
    assert "Null hypothesis" in quiet.summary(verbose=True)


def test_verdicts_never_say_evidence_of_mar(data):
    res = mar(data["pollutionlevels"])
    assert res.verdict.startswith("No evidence of MNAR")
    assert "does not prove MAR" in res.verdict
    assert "evidence of MAR" not in res.verdict


def test_companydata_is_mnar_driven_by_employees(data):
    res = mnar(data["companydata"], instrument=INST)
    assert res.result == "evidence_of_mnar"
    assert res.driven_by == ["employees"]
    assert res.verdict.startswith("Evidence of MNAR in `employees`")
    emp = res.tests[res.tests["variable"] == "employees"]
    assert (emp["p_adjusted"] < 0.05).all()


def test_healthcheck_is_not_flagged(data):
    assert mar(data["healthcheck"]).result == "no_evidence_of_mnar"
    # MAR: not MCAR, but that must not make it MNAR.
    assert mnar(data["healthcheck"]).result != "evidence_of_mnar"


def simulate_with_instrument(seed, mnar):
    rng = np.random.default_rng(seed)
    n = 2000
    x, w = rng.normal(size=n), rng.normal(size=n)
    y = x + w + rng.normal(scale=0.5, size=n)
    lp = 2 * (y - y.mean()) / y.std(ddof=1) if mnar else 2 * x
    y = np.where(rng.random(n) < 1 / (1 + np.exp(-(-1 + lp))), np.nan, y)
    return pd.DataFrame({"x": x, "w": w, "y": y})


def test_detects_strong_mnar_in_simulated_data():
    d = simulate_with_instrument(2000, mnar=True)
    assert mnar(d, instrument={"y": "w"}).result == "evidence_of_mnar"


def test_does_not_flag_mar_in_simulated_data():
    d = simulate_with_instrument(2002, mnar=False)
    assert mnar(d, instrument={"y": "w"}).result == "no_evidence_of_mnar"
    assert mnar(d).result == "no_evidence_of_mnar"


def test_accepts_nullable_and_categorical_dtypes():
    rng = np.random.default_rng(6)
    n = 300
    x = rng.normal(size=n)
    d = pd.DataFrame(
        {
            "x": x,
            "k": pd.array(rng.integers(0, 50, n), dtype="Int64"),
            "g": pd.Categorical(rng.choice(["lo", "hi"], n)),
            "y": x + rng.normal(size=n),
        }
    )
    d.loc[:59, "y"] = np.nan
    d["k"] = d["k"].astype("Int64")
    d.loc[60:69, "k"] = pd.NA
    res = mar(d)
    assert res.result in {"no_evidence_of_mnar", "evidence_of_mnar"}
    assert list(res.tests["variable"]) == ["k", "y"]


def bending_mar_data():
    # MAR: y is missing whenever x < 8 (a step, not a logistic curve).
    rng = np.random.default_rng(1)
    n = 600
    x = rng.uniform(0, 20, n)
    y = x + rng.normal(size=n)
    z = rng.normal(size=n)
    y[(x < 8) | (rng.uniform(size=n) < 0.3)] = np.nan
    return pd.DataFrame({"x": x, "z": z, "y": y})


def test_score_rejection_is_mnar_or_mar_when_missingness_bends():
    res = mar(bending_mar_data())
    assert res.result == "mnar_or_mar"
    assert res.driven_by == ["y"]
    assert list(res.tests["conclusion"]) == ["MNAR or MAR"]
    assert "bends" in res.tests["note"].iloc[0]
    assert res.verdict.startswith("MNAR or MAR in `y`")
    assert 'instrument={"y": "x"}' in str(res)


def test_quasi_separation_is_reported_as_separation():
    # v is never missing when yr == 2.
    rng = np.random.default_rng(2)
    n = 300
    yr = np.repeat([1.0, 2.0], n // 2)
    w = rng.normal(size=n)
    v = w + rng.normal(size=n)
    v[(yr == 1) & (rng.uniform(size=n) < 0.4)] = np.nan
    res = mar(pd.DataFrame({"yr": yr, "w": w, "v": v}))
    assert "separate missing from recorded rows" in res.tests["note"].iloc[0]
