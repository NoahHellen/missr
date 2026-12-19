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
    assert "no column could be tested" in res.verdict
    assert "Can't be tested for MNAR" in str(res)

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
        "variable", "test", "instrument", "statistic", "p_value", "p_adjusted", "power", "conclusion", "note",
    ]
    assert list(res.link.columns) == ["variable", "p_value", "p_adjusted"]
    assert list(res.candidates.columns) == ["variable", "candidate", "correlation"]
    assert isinstance(res.verdict, str)
    assert res.result in {
        "evidence_of_mnar", "mnar_ruled_out", "mnar_or_mar", "no_evidence_of_mnar", "not_testable",
    }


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
    assert res.verdict.startswith("Can't tell")
    assert "no fully recorded columns" in str(res)


def test_factor_with_more_than_two_levels_is_tested_one_category_at_a_time():
    rng = np.random.default_rng(2)
    d = pd.DataFrame({"x": rng.normal(size=200), "g": rng.choice(["a", "b", "c"], 200)})
    d.loc[:29, "g"] = None
    res = mar(d)
    assert not np.isnan(res.tests["p_value"].iloc[0])
    assert any("Categories: `g`" in line for line in res.assumptions)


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
    # Weak and too little data: the power note says both.
    assert "too weak an instrument" in inst["note"].iloc[0]


def test_candidates_are_suggested_but_never_used(data):
    res = mar(data["companydata"])
    assert not (res.tests["test"] == "instrument").any()
    assert res.tests["instrument"].isna().all()
    assert "employees_last_year" in set(res.candidates["candidate"])
    out = str(res)
    assert "What would help" in out
    assert "fully recorded column that is linked" in out
    assert 'Try: mar(data, instrument={"employees": "employees_last_year"})' in out
    assert "No candidate in your data for `product_rating`" in out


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


def test_without_an_instrument_mar_says_it_cant_tell(data):
    res = mar(data["pollutionlevels"])
    assert res.result == "no_evidence_of_mnar"
    assert res.verdict.startswith("Can't tell whether the data are MAR or MNAR")
    assert "evidence of MAR" not in res.verdict


def test_companydata_is_mnar_driven_by_employees(data):
    res = mnar(data["companydata"], instrument=INST)
    assert res.result == "evidence_of_mnar"
    assert res.driven_by == ["employees"]
    assert res.verdict.startswith("MNAR in `employees` (confident)")
    emp = res.tests[res.tests["variable"] == "employees"]
    assert (emp["p_adjusted"] < 0.01).all()
    assert list(emp["conclusion"]) == ["Evidence of MNAR", "Evidence of MNAR"]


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


def test_rules_mnar_out_on_mar_data_with_a_strong_instrument():
    d = simulate_with_instrument(2002, mnar=False)
    assert mnar(d, instrument={"y": "w"}).result == "mnar_ruled_out"
    # Without the instrument it can't rule MNAR out.
    assert mnar(d).result not in ("evidence_of_mnar", "mnar_ruled_out")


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
    assert res.result in {"no_evidence_of_mnar", "mnar_or_mar"}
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
    assert res.verdict.startswith("Can't tell whether the data are MAR or MNAR")
    assert "`y` follow the recorded columns in a curved way" in res.verdict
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


def test_instrument_tip_names_a_column_the_verdict_is_about_first():
    from types import SimpleNamespace

    from missr._format import NOTE_UNCONFIRMED, next_steps

    x = SimpleNamespace(
        result="mnar_or_mar",
        driven_by=["b"],
        tests=pd.DataFrame(
            {
                "variable": ["a", "b"],
                "test": ["score", "score"],
                "instrument": [None, None],
                "p_value": [0.5, 0.001],
                "conclusion": ["No evidence of MNAR", "MNAR or MAR"],
                "note": [None, NOTE_UNCONFIRMED],
            }
        ),
        candidates=pd.DataFrame(
            {"variable": ["a", "b"], "candidate": ["ca", "cb"], "correlation": [0.5, 0.5]}
        ),
    )
    steps = next_steps(x)
    assert steps[2].startswith("- An instrument for `b` and `a`")
    assert any('{"b": "cb"}' in line for line in steps)


def logistic(z):
    return 1 / (1 + np.exp(-z))


def test_score_rejection_alone_is_not_confident_evidence():
    # MNAR with a weak instrument: the score test rejects, the instrument test
    # neither confirms it nor has the power to rule it out.
    rng = np.random.default_rng(39)
    n = 500
    x, w = rng.normal(size=n), rng.normal(size=n)
    y = x + 0.5 * w + rng.normal(size=n)
    ys = (y - y.mean()) / y.std(ddof=1)
    y[rng.uniform(size=n) < logistic(-1 + ys)] = np.nan
    res = mar(pd.DataFrame({"x": x, "w": w, "y": y}), instrument={"y": "w"})
    assert res.result == "mnar_or_mar"
    score = res.tests[res.tests["test"] == "score"]
    assert score["conclusion"].iloc[0] == "MNAR or MAR"
    assert "false alarms" in score["note"].iloc[0]
    assert "signs of MNAR in `y`" in res.verdict
    assert "More rows" in str(res)


def test_instrument_test_catches_values_missing_at_both_extremes():
    rng = np.random.default_rng(7)
    n = 3000
    x, w = rng.normal(size=n), rng.normal(size=n)
    y = x + w + rng.normal(size=n)
    ys = (y - y.mean()) / y.std(ddof=1)
    y[rng.uniform(size=n) < logistic(-2 + 1.2 * ys**2)] = np.nan
    res = mar(pd.DataFrame({"x": x, "w": w, "y": y}), instrument={"y": "w"})
    assert res.result == "evidence_of_mnar"


def test_strong_instrument_with_plenty_of_data_rules_mnar_out():
    from missr._format import next_steps

    rng = np.random.default_rng(8)
    n = 3000
    x, w = rng.normal(size=n), rng.normal(size=n)
    y = x + 2 * w + rng.normal(scale=0.5, size=n)
    y[rng.uniform(size=n) < logistic(-1 + x)] = np.nan  # MAR: depends on x only
    res = mar(pd.DataFrame({"x": x, "w": w, "y": y}), instrument={"y": "w"})
    inst = res.tests[res.tests["test"] == "instrument"]
    assert inst["power"].iloc[0] >= 0.8
    assert inst["conclusion"].iloc[0] == "MNAR ruled out"
    assert res.result == "mnar_ruled_out"
    assert res.verdict.startswith("Not MNAR (confident)")
    assert next_steps(res) == []


def test_instrument_test_with_too_little_power_cant_rule_mnar_out():
    rng = np.random.default_rng(9)
    n = 200
    x, w = rng.normal(size=n), rng.normal(size=n)
    y = x + 0.3 * w + rng.normal(size=n)
    y[rng.uniform(size=n) < logistic(-1 + x)] = np.nan
    res = mar(pd.DataFrame({"x": x, "w": w, "y": y}), instrument={"y": "w"})
    inst = res.tests[res.tests["test"] == "instrument"]
    assert inst["power"].iloc[0] < 0.8
    assert inst["conclusion"].iloc[0] == "No evidence of MNAR"
    assert "too little data" in inst["note"].iloc[0]
    assert "More rows" in str(res)


def test_link_check_finds_gaps_at_both_extremes_of_a_recorded_column():
    rng = np.random.default_rng(10)
    n = 1000
    x, y = rng.normal(size=n), rng.normal(size=n)
    y[np.abs(x) > 1.2] = np.nan
    res = mar(pd.DataFrame({"x": x, "y": y}))
    assert res.link["p_adjusted"].iloc[0] < 0.001
