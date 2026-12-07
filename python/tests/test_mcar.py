import warnings

import numpy as np
import pandas as pd
import pytest

from missr import McarResult, mcar
from missr._mcar import data_matrix


def test_accepts_a_data_frame_only():
    with pytest.raises(TypeError, match="Expected a data frame"):
        mcar([1, 2])
    with pytest.raises(TypeError, match="Expected a data frame"):
        mcar(np.array([[1.0, np.nan]]))


def test_accepts_data_with_missing_values_only(data):
    with pytest.raises(ValueError, match="There is no missing data in this dataset."):
        mcar(data["testscores"])


def test_checks_alpha_and_verbose(data):
    with pytest.raises(ValueError, match="`alpha`"):
        mcar(data["pollutionlevels"], alpha=2)
    with pytest.raises(ValueError, match="`verbose`"):
        mcar(data["pollutionlevels"], verbose=None)


def test_warns_about_encoding_text_columns(data):
    with pytest.warns(UserWarning, match="Non-numeric columns encoded as integers"):
        mcar(data["animalhealth"])


def test_data_matrix_and_patterns(data):
    y, encoded = data_matrix(data["pollutionlevels"])
    assert y.shape[1] == 4
    assert not encoded
    np.testing.assert_array_equal(np.isnan(y), data["pollutionlevels"].isna().to_numpy())
    assert mcar(data["pollutionlevels"]).missing_patterns == 2


def test_calculates_correct_statistics(data):
    out = mcar(data["pollutionlevels"])
    assert isinstance(out, McarResult)
    assert out.statistic == pytest.approx(1.4909763, rel=1e-7)
    assert out.degrees_freedom == 3
    assert out.p_value == pytest.approx(0.684354552, rel=1e-7)


def test_plain_english_verdict(data, benchmarks):
    assert mcar(data["companydata"]).verdict.startswith("Not MCAR")
    # Too few rows with gaps to find a medium difference at alpha = 0.01.
    assert mcar(data["pollutionlevels"]).verdict.startswith("Not enough data to tell")
    assert mcar(data["pollutionlevels"], alpha=0.05).verdict.startswith(
        "The gaps look random (MCAR), but"
    )
    big = benchmarks.set_index("id").loc["mcar_quakes_01", "data"]
    assert mcar(big).verdict.startswith("The gaps look random (MCAR), but")


def test_power_follows_the_noncentral_chi_squared_formula(data):
    from scipy import stats

    d = data["pollutionlevels"]
    res = mcar(d)
    observed = d.notna().to_numpy()
    n = len(observed)
    m = int((observed.sum(axis=1) < observed.shape[1]).sum())
    ncp = 0.5**2 * m * (n - m) / n
    expected = stats.ncx2.sf(stats.chi2.ppf(0.99, 3), 3, ncp)
    assert res.power == pytest.approx(expected, rel=1e-12)
    assert res.power < 0.8


def test_verbose_only_changes_printing(data):
    quiet = mcar(data["pollutionlevels"])
    loud = mcar(data["pollutionlevels"], verbose=True)
    assert quiet.p_value == loud.p_value
    assert "verbose=True" in str(quiet)
    assert "Little's MCAR test" in str(loud)
    assert "Little's MCAR test" in quiet.summary(verbose=True)


def test_logical_columns_are_not_warned_about():
    rng = np.random.default_rng(1)
    d = pd.DataFrame({"x": rng.normal(size=100), "flag": rng.random(100) > 0.5})
    d.loc[:9, "x"] = np.nan
    import warnings

    with warnings.catch_warnings():
        warnings.simplefilter("error")
        mcar(d)


def test_mcar_leaves_out_columns_with_one_recorded_value():
    # `b` has zero variance, which used to make Sigma singular.
    d = pd.DataFrame(
        {
            "a": [1, 2, 3, 4, 5, 6, np.nan, 8],
            "b": [1, 1, np.nan, 1, 1, 1, 1, np.nan],
            "c": [2, 5, 6, 9, 10, 11, 14, np.nan],
        }
    )
    with pytest.warns(UserWarning, match="only one recorded value"):
        res = mcar(d)
    assert np.isfinite(res.p_value)
    assert res.statistic == pytest.approx(mcar(d[["a", "c"]]).statistic)


def test_mcar_gives_nan_when_no_gaps_are_left():
    d = pd.DataFrame({"a": [1.0, 2, 3, 4], "b": [1, np.nan, 1, 1]})
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        res = mcar(d)
    assert np.isnan(res.p_value)
    assert "Could not test" in res.verdict
    assert "degrees of freedom: NA" in res.summary(verbose=True)


def test_mcar_leaves_out_exact_combinations_of_other_columns():
    # `total` = `a` + `b` made Sigma singular and crashed R's EM fit.
    import warnings

    import numpy as np
    import pandas as pd

    from missr import mcar

    rng = np.random.default_rng(3)
    n = 200
    d = pd.DataFrame({"a": rng.normal(size=n), "b": rng.normal(size=n), "c": rng.normal(size=n)})
    d["total"] = d["a"] + d["b"]
    d.loc[rng.choice(n, 40, replace=False), "c"] = np.nan
    with warnings.catch_warnings(record=True) as w:
        warnings.simplefilter("always")
        res = mcar(d)
    assert any("exact combination of other columns" in str(x.message) for x in w)
    assert np.isfinite(res.p_value)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        assert res.statistic == mcar(d[["a", "b", "c"]]).statistic
