"""Structure in the gaps that missr accounts for before testing (_gaps.py):
questions not asked, ordered categories, categories, few missing values.
Each must be written down as an assumption, and data without any of them
must give the same results as before (see "normal data" below)."""

import warnings

import numpy as np
import pandas as pd
import pytest

import missr
from missr import _format as fmt
from missr._checks import ordinal_scores, prepare_data
from missr._gaps import asked_when_text, assumption_lines, category_test, separates
from missr._likely import MAX_CROSS, cross_columns, outside_range_lines
from missr._mar import build_design, score_test


def plogis(x):
    return 1 / (1 + np.exp(-x))


def skip_data(n=600, seed=3):
    """A question `q` asked only when `filter` is 1; where asked, answers go
    missing more often for high `x` (MAR)."""
    rng = np.random.default_rng(seed)
    d = pd.DataFrame(
        {"filter": rng.binomial(1, 0.5, n).astype(float), "x": rng.normal(size=n),
         "z": rng.binomial(1, 0.4, n).astype(float)}
    )  # fmt: skip
    q = rng.binomial(1, plogis(d["x"])).astype(float)
    q[d["filter"] == 0] = np.nan
    q[(d["filter"] == 1) & (rng.uniform(size=n) < plogis(-2 + d["x"]))] = np.nan
    d["q"] = q
    return d


def quiet(fn, *args, **kwargs):
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        return fn(*args, **kwargs)


def test_a_question_not_asked_is_tested_only_where_it_was_asked():
    d = skip_data()
    res = missr.mar(d)
    assert len(res.skips) == 1
    row = res.skips.iloc[0]
    assert row["variable"] == "q"
    assert row["asked_when"] == "`filter` is 1"
    assert row["not_asked"] == int((d["filter"] == 0).sum())
    assert row["missing_answers"] == int((d["q"].isna() & (d["filter"] == 1)).sum())
    assert not np.isnan(res.tests["p_value"].iloc[0])
    # The answers that went missing follow x: the link check sees that on
    # the rows where q was asked.
    assert res.link["p_value"].iloc[0] < 0.01
    text = " ".join(res.assumptions)
    assert "Questions not asked" in text
    assert "asked only when `filter` is 1" in text
    assert "What missr assumed about your data" in str(res)


def test_without_the_rule_the_score_test_could_not_run():
    prep = prepare_data(skip_data())
    res = score_test(
        prep.values["q"], build_design(prep, prep.complete, 0), build_design(prep, prep.complete, 3)
    )
    assert res["note"] == fmt.NOTE_SEPARATES


def test_mcar_leaves_out_a_column_with_questions_not_asked():
    d = skip_data()
    rng = np.random.default_rng(1)
    d["w"] = d["x"] + rng.normal(size=len(d))
    d.loc[rng.choice(len(d), 40, replace=False), "w"] = np.nan
    res = quiet(missr.mcar, d)
    assert res.left_out == ["q"]
    assert not np.isnan(res.p_value)
    assert "Little's test left out `q`" in str(res)


def test_a_column_whose_every_gap_is_not_asked_is_not_counted():
    d = skip_data()
    rng = np.random.default_rng(2)
    d["q"] = np.where(d["filter"] == 1, rng.binomial(1, 0.5, len(d)), np.nan)
    d["w"] = d["x"] + rng.normal(size=len(d))
    d.loc[(d["x"] > 1) & (rng.uniform(size=len(d)) < 0.5), "w"] = np.nan
    res = missr.mar(d)
    row = res.tests[res.tests["variable"] == "q"].iloc[0]
    assert row["conclusion"] == "Not asked"
    assert row["note"] == fmt.NOTE_NOT_ASKED
    assert np.isnan(res.link.loc[res.link["variable"] == "q", "p_value"].iloc[0])
    assert "`q`" not in res.verdict
    assert "nothing is missing" in " ".join(res.assumptions)
    out = quiet(missr.missr, d)
    assert not any("Can't be tested" in line for line in out.next_steps)


def test_missr_shows_the_assumptions_in_both_print_outs():
    res = quiet(missr.missr, skip_data())
    assert "Questions not asked" in " ".join(res.assumptions)
    assert "What missr assumed about your data:" in res.summary().splitlines()
    assert "What missr assumed about your data:" in res.summary(verbose=True).splitlines()


def test_the_model_and_findings_use_only_the_rows_where_it_was_asked():
    res = quiet(missr.missr, skip_data(), model=True)
    assert "q" in list(res.columns["variable"])
    assert not any("`filter`" in line for line in res.findings)


def test_ordered_categories_with_gaps_are_tested_as_numbers():
    rng = np.random.default_rng(4)
    n = 300
    x = rng.normal(size=n)
    lev = ["low", "mid", "high"]
    o = np.array(lev, dtype=object)[np.digitize(x + rng.normal(size=n), [-0.5, 0.5])]
    o[rng.uniform(size=n) < plogis(-2 + x)] = None
    d = pd.DataFrame({"x": x, "o": pd.Categorical(o, categories=lev, ordered=True)})
    res = missr.mar(d)
    assert not np.isnan(res.tests["p_value"].iloc[0])
    assert "Ordered categories: `o`" in " ".join(res.assumptions)
    prep = prepare_data(d)
    assert prep.recoded == ["o"]
    assert sorted(set(prep.values["o"][~np.isnan(prep.values["o"])])) == [1, 2, 3]


def test_categories_that_are_numbers_are_tested_as_those_numbers():
    got = ordinal_scores(pd.Categorical(["1", "5", "10", None]))
    np.testing.assert_array_equal(got, [1, 5, 10, np.nan])
    assert ordinal_scores(pd.Categorical(["a", "b", "c"])) is None
    assert ordinal_scores(pd.Categorical(["1", "2", None])) is None


def test_a_column_with_few_gaps_is_compared_with_fewer_columns():
    rng = np.random.default_rng(5)
    n = 3000
    d = pd.DataFrame(rng.binomial(1, 0.1, (n, 80)).astype(float), columns=[f"V{i}" for i in range(1, 81)])
    d["V1"] = rng.binomial(1, 0.3, n).astype(float)
    y = rng.binomial(1, 0.5, n).astype(float)
    # 12 gaps, mostly where V1 is 1 (MAR): too few for 80 covariates.
    gaps = np.concatenate(
        [rng.choice(np.flatnonzero(d["V1"] == 1), 10, replace=False),
         rng.choice(np.flatnonzero(d["V1"] == 0), 2, replace=False)]
    )  # fmt: skip
    y[gaps] = np.nan
    d["y"] = y
    prep = prepare_data(d)
    assert separates((~np.isnan(y)).astype(float), build_design(prep, prep.complete, 0))
    res = missr.mar(d)
    assert not np.isnan(res.tests["p_value"].iloc[0])
    text = " ".join(res.assumptions)
    assert "Fewer columns compared: for `y`" in text
    assert "y: `V1`" in text


def test_categories_with_too_many_levels_are_not_tested():
    rng = np.random.default_rng(6)
    y = pd.Categorical(rng.choice(list("abcdefghijklmnopqrstuvwxyz"), 100))
    res = category_test(y, np.ones((100, 1)), np.ones((100, 1)), score_test)
    assert "too many categories" in res["note"]


def test_the_wording_of_the_asked_when_rule():
    assert asked_when_text({"column": "a", "asked": ["yes"], "not_asked": ["no"]}) == '`a` is "yes"'
    assert asked_when_text({"column": "a", "asked": ["1", "2", "3"], "not_asked": ["0"]}) == "`a` is not 0"
    assert (
        asked_when_text({"column": "a", "asked": ["1", "2"], "not_asked": ["0", "9"]})
        == "`a` is 1 or 2"
    )


@pytest.mark.parametrize("name", ["healthcheck", "companydata", "pollutionlevels", "animalhealth"])
def test_normal_data_nothing_is_assumed(name):
    res = quiet(missr.missr, missr.load_dataset(name))
    assert res.assumptions == []
    assert len(res.mar.skips) == 0
    assert res.mcar.left_out == []
    assert "assumed about" not in res.summary()


def test_far_beyond_its_training_data_the_model_gives_no_guess():
    f = pd.DataFrame(
        {"log_n": [np.log(12000), np.log(2287)], "n_cov": [50, 13], "n_gappy": [90, 2]},
        index=["big", "benchmark"],
    )
    text = " ".join(outside_range_lines(f))
    assert "No best guess" in text
    assert "12,000 rows" in text
    assert "50 fully recorded covariates" in text
    assert "90 columns" in text
    assert outside_range_lines(f.loc[["benchmark"]]) == []

    # Seven columns with gaps: more than the model handles.
    rng = np.random.default_rng(7)
    n = 300
    d = pd.DataFrame({"x": rng.normal(size=n)})
    for i in range(1, 8):
        v = d["x"] + rng.normal(size=n)
        v[rng.uniform(size=n) < plogis(-2 + d["x"])] = np.nan
        d[f"y{i}"] = v
    res = quiet(missr.missr, d, model=True)
    assert len(res.columns) == 0
    assert np.isnan(res.probability)
    assert "7 columns with gaps" in " ".join(res.assumptions)
    assert "Best guess:" not in res.summary()


def test_the_cross_check_uses_at_most_max_cross_other_columns():
    rng = np.random.default_rng(6)
    n = 200
    data = pd.DataFrame(rng.normal(size=(n, 15)), columns=[f"V{i}" for i in range(1, 16)])
    d = rng.binomial(1, plogis(3 * data["V1"])).astype(float)
    prep = prepare_data(data)
    assert cross_columns(d, list(data.columns[:5]), prep) == list(data.columns[:5])
    picked = cross_columns(d, list(data.columns), prep)
    assert len(picked) == MAX_CROSS
    assert picked[0] == "V1"


def test_long_lists_of_columns_are_shortened_short_ones_are_not():
    assert fmt.backtick_some(["a", "b"], fmt.MAX_LISTED) == "`a` and `b`"
    long = [f"v{i}" for i in range(1, 31)]
    assert fmt.backtick_some(long, fmt.MAX_LISTED).endswith("and 22 more columns")
    text = " ".join(assumption_lines(left_out=long))
    assert "the 30 columns with questions not asked" in text
