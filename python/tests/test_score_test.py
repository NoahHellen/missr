"""Checks on the score test internals (Wang, Lu & Liu 2023, Theorem 2)."""

import numpy as np
import pytest

from missr._mar import score_test
from missr._stats import glm_binomial, lsfit


def test_variance_matches_influence_function_variance():
    # The five-term variance in Theorem 2 is the variance of the score's
    # influence function. Computing that directly gives an independent check
    # that every term is coded correctly.
    rng = np.random.default_rng(10)
    n = 20000
    x = rng.normal(size=n)
    y = 1 + x + rng.normal(size=n) * np.exp(0.3 * x)
    y[rng.random(n) > 1 / (1 + np.exp(-(0.5 + x)))] = np.nan
    X = np.column_stack([np.ones(n), x])

    res = score_test(y, X)

    d = (~np.isnan(y)).astype(float)
    ys = (y - np.nanmean(y)) / np.nanstd(y, ddof=1)
    pi_hat = glm_binomial(X, d)["fitted"]
    theta, _ = lsfit(X[d == 1], ys[d == 1])
    mu = X @ theta
    y0 = np.where(d == 1, ys, 0)
    w = pi_hat * (1 - pi_hat)
    psi = d * (1 - pi_hat) * y0 - (1 - d) * pi_hat * mu
    a_mat = (X * w[:, None]).T @ X / n
    a1 = (X * (w * mu)[:, None]).sum(0) / n
    b3 = (X * w[:, None]).sum(0) / n
    c1 = (X * pi_hat[:, None]).T @ X / n
    infl = (
        psi
        - X @ np.linalg.solve(a_mat, a1) * (d - pi_hat)
        - X @ np.linalg.solve(c1, b3) * d * (y0 - mu)
    )
    z_direct = psi.sum() / np.sqrt(n * np.mean(infl**2))
    assert res["statistic"] == pytest.approx(z_direct, rel=0.02)


def test_statistic_does_not_depend_on_scale_of_y():
    rng = np.random.default_rng(11)
    n = 500
    x = rng.normal(size=n)
    y = x + rng.normal(size=n)
    y[rng.random(n) < 1 / (1 + np.exp(-(-1 + y)))] = np.nan
    X = np.column_stack([np.ones(n), x])
    a, b = score_test(y, X), score_test(1000 + 50 * y, X)
    assert a["statistic"] == pytest.approx(b["statistic"], rel=1e-8)


def test_no_informative_covariates_is_not_testable():
    rng = np.random.default_rng(12)
    y = rng.normal(size=100)
    y[:20] = np.nan
    assert np.isnan(score_test(y, np.ones((100, 1)))["p_value"])
