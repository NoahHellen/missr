"""The numerical building blocks against values computed in R."""

import numpy as np
import pytest

from missr._stats import ns_basis, pchisq_upper, select_columns


def test_select_columns_drops_aliased_columns():
    x = np.arange(10.0)
    X = np.column_stack([np.ones(10), x, 2 * x + 1, x**2, np.zeros(10)])
    assert select_columns(X) == [0, 1, 3]


def test_pchisq_with_zero_df_matches_r():
    assert pchisq_upper(1.5, 0) == 0.0
    assert pchisq_upper(0.0, 0) == 1.0
    assert np.isnan(pchisq_upper(1.0, -1))


@pytest.mark.parametrize(
    "x",
    [
        np.r_[np.ones(30), np.arange(2, 32)],  # knot at the left boundary
        np.r_[np.arange(1, 31), np.full(30, 31.0)],  # knot at the right boundary
        np.r_[np.arange(1, 11), np.full(40, 15.0), np.arange(20, 30)],  # repeated knot
        np.random.default_rng(1).normal(size=200),
    ],
)
def test_ns_basis_spans_natural_cubic_splines(x):
    b = ns_basis(x)
    assert b.shape == (len(x), 3)
    assert np.linalg.matrix_rank(np.column_stack([np.ones(len(x)), b])) == 4


def test_ns_basis_fails_like_r_when_all_knots_hit_a_boundary():
    assert ns_basis(np.r_[np.ones(50), np.arange(2, 12)]) is None
