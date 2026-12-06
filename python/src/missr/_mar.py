"""Tests of missing at random (MAR) against missing not at random (MNAR).

For each column with gaps ("gappy" column) we run:

* the score test of Wang, Lu & Liu (2023, Biometrics) for H0: MAR, using only
  the fully recorded ("complete") columns as covariates;
* optionally, an instrument test (in the spirit of Breunig 2019) when the
  user names an instrument for that column.

All p-values in one call are Holm-adjusted together and the whole data frame
gets one verdict. A score-test rejection is reported as "MNAR or MAR" when
missingness bends with the fully recorded columns, because a linear logistic
missingness model then cannot tell the two apart.
"""

from __future__ import annotations

import math
from dataclasses import dataclass, field

import numpy as np
import pandas as pd
from scipy import stats

from . import _format as fmt
from ._checks import (
    Prepared,
    check_alpha,
    check_input,
    check_instrument,
    check_verbose,
    prepare_data,
)
from ._stats import (
    cor,
    glm_binomial,
    holm,
    lsfit,
    ns_basis,
    pchisq_upper,
    quiet_fp,
    r_solve,
    select_columns,
)

TEST_COLUMNS = [
    "variable",
    "test",
    "instrument",
    "statistic",
    "p_value",
    "p_adjusted",
    "conclusion",
    "note",
]


@dataclass(repr=False)
class MarResult:
    """The result of :func:`mar` and :func:`mnar`.

    Attributes
    ----------
    verdict : str
        The verdict.
    result : str
        ``"evidence_of_mnar"``, ``"mnar_or_mar"``, ``"no_evidence_of_mnar"`` or
        ``"not_testable"``.
    driven_by : list
        The columns with evidence of MNAR, or for ``"mnar_or_mar"`` the
        columns where it is unclear.
    tests : pandas.DataFrame
        One row per test: ``variable``, ``test`` (``"score"`` or
        ``"instrument"``), ``instrument``, ``statistic`` (z for the score test,
        likelihood ratio for the instrument test), ``p_value``, ``p_adjusted``
        (Holm), ``conclusion`` and ``note``.
    candidates : pandas.DataFrame
        Suggested instruments that were not used: ``variable``, ``candidate``,
        ``correlation``.
    alpha, instrument, verbose
        The arguments used.
    """

    verdict: str
    result: str
    driven_by: list
    tests: pd.DataFrame
    candidates: pd.DataFrame
    alpha: float
    instrument: dict = field(default_factory=dict)
    verbose: bool = False

    def summary(self, verbose: bool | None = None) -> str:
        """The printed report. `verbose` defaults to the value used in the call."""
        verbose = self.verbose if verbose is None else verbose
        lines = [*fmt.wrap(self.verdict), *fmt.instrument_advice(self, "mar"), ""]
        lines += fmt.mar_details(self) if verbose else [fmt.VERBOSE_HINT]
        return "\n".join(lines)

    def __str__(self) -> str:
        return self.summary()

    __repr__ = __str__


# Design matrix ------------------------------------------------------------------


def build_design(prep: Prepared, cols: list, spline_df: int = 0) -> np.ndarray:
    """Covariates for the working models.

    With `spline_df` > 0, numeric columns with at least 10 distinct values
    enter through a natural cubic spline; otherwise linearly. Categorical
    columns become dummy variables (skipped with fewer than 2 or more than 20
    levels). Aliased columns are dropped.
    """
    n = prep.n
    parts = [np.ones((n, 1))]
    for col in cols:
        kind, x = prep.kinds[col], prep.values[col]
        if kind == "numeric":
            b = None
            if spline_df > 0 and len(np.unique(x)) >= 10:
                b = ns_basis(x, spline_df)
            parts.append(b if b is not None else x.reshape(-1, 1))
        elif kind == "categorical":
            x = x.remove_unused_categories()
            k = len(x.categories)
            if k < 2 or k > 20:
                continue
            codes = x.codes
            parts.append((codes[:, None] == np.arange(1, k)[None, :]).astype(float))
    X = np.column_stack(parts)
    return X[:, sorted(select_columns(X, 1e-7))]


# Score test (Wang, Lu & Liu 2023, Theorem 2) -------------------------------------


def untestable(reason: str) -> dict:
    return {"statistic": math.nan, "p_value": math.nan, "note": reason}


@quiet_fp
def score_test(y: np.ndarray, X: np.ndarray, Xm: np.ndarray | None = None) -> dict:
    """Score test of H0: MAR for one gappy column.

    y:  the gappy column (NaN where missing).
    X:  covariates for the logistic missingness model, x in pi(x'beta), with
        an intercept column. Linear terms, as in the paper: the test draws its
        information from this model's shape, so a flexible model here would
        absorb the very signal being tested.
    Xm: basis for the outcome mean model mu(x, theta) = Xm theta, so that
        grad_theta mu = Xm. Defaults to X. Must include an intercept column.

    Notation follows Section 2.2 of the paper. d = 1 when y is observed.
    pi_hat comes from the logistic fit of d on X (MLE under H0) and mu = Xm
    theta_hat from least squares on the observed rows.
    """
    if Xm is None:
        Xm = X
    d = (~np.isnan(y)).astype(float)
    n = len(d)
    obs = d == 1
    if X.shape[1] < 2:
        return untestable("no fully recorded columns to compare against")
    if np.sum(~obs) < 5:
        return untestable("fewer than 5 missing values")
    if np.sum(obs) <= max(X.shape[1], Xm.shape[1]) + 5:
        return untestable("too few recorded values")

    # S2 is unchanged by shifting y (the logistic score sums to zero), and the
    # z statistic is unchanged by rescaling y. Standardising keeps the
    # variance terms well conditioned.
    y_obs = y[obs]
    sd_y = np.std(y_obs, ddof=1)
    if not np.isfinite(sd_y) or sd_y == 0:
        return untestable("the recorded values are all the same")
    y = (y - y_obs.mean()) / sd_y

    fit_p = glm_binomial(X, d)
    pi_hat = fit_p["fitted"]
    coef = fit_p["coef"]
    # IRLS can report convergence under quasi-complete separation (e.g. values
    # are never missing in one year), with fitted probabilities pinned at 0 or
    # 1. Treat that as separation too.
    separated = bool(np.any((pi_hat < 1e-8) | (pi_hat > 1 - 1e-8)))
    if (
        not fit_p["converged"]
        or separated
        or not np.all(np.isfinite(coef[~np.isnan(coef)]))
    ):
        return untestable(
            "the fully recorded columns separate missing from recorded rows (almost) perfectly"
        )

    theta, _ = lsfit(Xm[obs], y[obs])
    theta = np.where(np.isnan(theta), 0.0, theta)
    mu = Xm @ theta
    y0 = np.where(obs, y, 0.0)
    eps = np.where(obs, y - mu, 0.0)
    w = pi_hat * (1 - pi_hat)

    # Score statistic S2
    s = np.sum(d * (1 - pi_hat) * y0 - (1 - d) * pi_hat * mu)

    # Moment estimators of the terms in Theorem 2
    a_mat = (X * w[:, None]).T @ X / n
    a1 = (X * (w * mu)[:, None]).sum(axis=0) / n
    a2 = np.sum((1 - pi_hat) ** 2 * (d * eps**2 + pi_hat * mu**2)) / n
    b3 = (Xm * w[:, None]).sum(axis=0) / n
    b4 = np.sum(pi_hat**2 * (1 - pi_hat) * mu**2) / n
    c1 = (Xm * pi_hat[:, None]).T @ Xm / n
    c2 = (Xm * (d * eps**2)[:, None]).T @ Xm / n
    c3 = (Xm * ((1 - pi_hat) * d * eps**2)[:, None]).sum(axis=0) / n

    c1_inv_b3 = r_solve(c1, b3)
    a_inv_a1 = r_solve(a_mat, a1)
    if c1_inv_b3 is None or a_inv_a1 is None:
        return untestable("the model could not be fitted (singular matrix)")

    sigma2 = (
        a2
        + b4
        - np.sum(a1 * a_inv_a1)
        + float(c1_inv_b3 @ c2 @ c1_inv_b3)
        - 2 * np.sum(c1_inv_b3 * c3)
    )
    if not np.isfinite(sigma2) or sigma2 <= 1e-12:
        return untestable(
            "the score test has no information here (it needs fully recorded "
            "numeric columns that predict this column)"
        )
    z = s / math.sqrt(n * sigma2)
    return {"statistic": float(z), "p_value": float(2 * stats.norm.cdf(-abs(z))), "note": None}


@quiet_fp
def logistic_gof(y: np.ndarray, X_lin: np.ndarray, X_flex: np.ndarray) -> float:
    """Does whether y is missing follow a straight line in the complete columns?

    Compares the linear logistic model the score test assumes with an additive
    spline model by a likelihood ratio test. If missingness bends (e.g. values
    missing only at young ages, or at both extremes), the score test can
    mistake the bend for MNAR. Under MNAR, missingness usually bends too, so a
    small p-value means the score test cannot tell MAR from MNAR. NaN if there
    is nothing to bend.
    """
    d = (~np.isnan(y)).astype(float)
    fit0 = glm_binomial(X_lin, d)
    fit1 = glm_binomial(X_flex, d)
    df = fit1["rank"] - fit0["rank"]
    if df < 1:
        return math.nan
    return pchisq_upper(max(fit0["deviance"] - fit1["deviance"], 0.0), df)


# Instrument test ------------------------------------------------------------------


@quiet_fp
def instrument_test(y: np.ndarray, X_other: np.ndarray, w: np.ndarray) -> dict:
    """Likelihood ratio test of whether the instrument predicts missingness.

    Under MAR, once the other fully recorded columns are accounted for, the
    instrument w should not help predict whether y is missing: w is linked to
    missingness only through y, and y's influence is ruled out by MAR. Under
    MNAR, w carries information about the missing y values and so predicts
    missingness.
    """
    d = (~np.isnan(y)).astype(float)
    obs = d == 1
    if np.sum(~obs) < 5:
        return {**untestable("fewer than 5 missing values"), "strength": math.nan}
    strength = cor(w[obs], y[obs])
    fit0 = glm_binomial(X_other, d)
    w_scaled = (w - w.mean()) / np.std(w, ddof=1)
    fit1 = glm_binomial(np.column_stack([X_other, w_scaled]), d)
    df = fit1["rank"] - fit0["rank"]
    if df < 1:
        return {
            **untestable("the instrument is already explained by the other columns"),
            "strength": strength,
        }
    lr = max(fit0["deviance"] - fit1["deviance"], 0.0)
    note = None
    if math.isnan(strength) or abs(strength) < 0.3:
        note = "Weak instrument (|r| < 0.3): low power to detect MNAR"
    return {
        "statistic": lr,
        "p_value": pchisq_upper(lr, df),
        "note": note,
        "strength": strength,
    }


# Candidate instruments ----------------------------------------------------------


def find_candidates(prep: Prepared, instrument: dict, threshold: float = 0.3) -> pd.DataFrame:
    """Fully recorded numeric columns correlated with a gappy column.

    Suggestions only, never used automatically: whether a column affects
    missingness only through the gappy column cannot be checked from the data.
    """
    rows = []
    numeric_complete = [c for c in prep.complete if prep.kinds[c] == "numeric"]
    for g in prep.gappy:
        if g in instrument or prep.kinds[g] != "numeric" or not numeric_complete:
            continue
        y = prep.values[g]
        obs = ~np.isnan(y)
        r = [(c, cor(prep.values[c][obs], y[obs])) for c in numeric_complete]
        keep = [(c, v) for c, v in r if not math.isnan(v) and abs(v) >= threshold]
        keep.sort(key=lambda cv: -abs(cv[1]))  # stable, as R's order()
        rows += [(g, c, v) for c, v in keep[:3]]
    return pd.DataFrame(rows, columns=["variable", "candidate", "correlation"]).astype(
        {"correlation": float}
    )


# Run every test -------------------------------------------------------------------


@quiet_fp
def run_mar_tests(data, instrument=None, alpha: float = 0.05) -> dict:
    df = check_input(data)
    check_alpha(alpha)
    prep = prepare_data(df)
    instrument = check_instrument(instrument, prep)

    # Outcome mean model: flexible (splines), so curves are not mistaken for
    # MNAR. Missingness model: linear logistic, as in Wang, Lu & Liu (2023).
    X_mean = build_design(prep, prep.complete, spline_df=3)
    rows = []
    bend_p = []  # goodness-of-fit p-value per test row (NaN if none)
    for g in prep.gappy:
        y = None
        if prep.kinds[g] == "numeric":
            y = prep.values[g]
        elif prep.kinds[g] == "categorical":
            cat = prep.values[g].remove_unused_categories()
            if len(cat.categories) == 2:
                y = np.where(cat.codes < 0, np.nan, cat.codes.astype(float))
        w_name = instrument.get(g)
        # An instrument is assumed not to affect missingness, so it is left
        # out of the missingness model. This exclusion gives the tests power.
        others = [c for c in prep.complete if c != w_name]

        if y is None:
            res = untestable("the score test needs a numeric column")
        else:
            X_prop = build_design(prep, others, spline_df=0)
            res = score_test(y, X_prop, X_mean)
        rows.append({"variable": g, "test": "score", "instrument": w_name, **res})
        bend_p.append(
            math.nan
            if math.isnan(res["p_value"])
            else logistic_gof(y, X_prop, build_design(prep, others, spline_df=3))
        )

        if w_name is not None:
            if y is None:
                res = untestable("the instrument test needs a numeric column")
            else:
                X_other = build_design(prep, others, spline_df=3)
                res = instrument_test(y, X_other, prep.values[w_name])
            res.pop("strength", None)
            rows.append({"variable": g, "test": "instrument", "instrument": w_name, **res})
            bend_p.append(math.nan)

    tests = pd.DataFrame(rows, columns=["variable", "test", "instrument", "statistic", "p_value", "note"])
    tests = tests.astype({"statistic": float, "p_value": float})
    p = tests["p_value"].to_numpy()
    ok = ~np.isnan(p)
    p_adj = np.full(len(p), np.nan)
    p_adj[ok] = holm(p[ok])
    tests["p_adjusted"] = p_adj
    reject = ~np.isnan(p_adj) & (p_adj < alpha)
    # A score-test rejection is ambiguous when missingness bends with the
    # fully recorded columns: MAR with a bend looks the same as MNAR.
    bend = np.array(bend_p, dtype=float)
    with np.errstate(invalid="ignore"):
        ambiguous = reject & (tests["test"] == "score").to_numpy() & (bend < alpha)
    tests["conclusion"] = np.where(
        np.isnan(p_adj),
        "Not testable",
        np.where(
            ambiguous,
            "MNAR or MAR",
            np.where(reject, "Evidence of MNAR", "No evidence of MNAR"),
        ),
    )
    tests["note"] = tests["note"].astype(object)
    for i in np.flatnonzero(ambiguous):
        tests.loc[tests.index[i], "note"] = (
            "whether values are missing bends with the fully recorded columns "
            f"({fmt.fmt_p_eq(bend[i]) if bend[i] < 0.001 else 'p = ' + repr(float(f'{bend[i]:.2g}'))}), "
            "which looks like MNAR to the score test; an instrument can tell them apart"
        )
    tests = tests[TEST_COLUMNS]

    clear = reject & ~ambiguous
    # A column with clear evidence from any test counts as MNAR.
    driven_by = list(dict.fromkeys(tests["variable"][clear if clear.any() else ambiguous]))
    if clear.any():
        result = "evidence_of_mnar"
    elif ambiguous.any():
        result = "mnar_or_mar"
    elif not ok.any():
        result = "not_testable"
    else:
        result = "no_evidence_of_mnar"

    return {
        "verdict": fmt.mar_verdict(result, driven_by, tests),
        "result": result,
        "driven_by": driven_by,
        "tests": tests,
        "candidates": find_candidates(prep, instrument),
        "alpha": alpha,
        "instrument": instrument,
    }


_MAR_DOC = """Test whether missing data are missing at random (MAR) or not (MNAR).

    :func:`mar` and :func:`mnar` run the same tests and give the same answer;
    use whichever name matches the question you are asking. The result is one
    verdict for the whole data frame:

    * "Evidence of MNAR in `x`": whether a value of `x` is missing appears to
      depend on the missing value itself.
    * "MNAR or MAR in `x`": the score test found a pattern, but whether `x`
      is missing also bends with the fully recorded columns (for example,
      values missing only at young ages), so the pattern may just as well be
      MAR. An instrument can tell them apart.
    * "No evidence of MNAR: the data are consistent with MAR". This does not
      prove MAR; it means the tests found no problem.
    * "Could not test": with the reason.

    **Name an instrument if you can.** Without one, the check often misses
    MNAR: in missr's own benchmarks (:func:`load_benchmarks`) it raised MNAR
    (clearly or as "MNAR or MAR") on about half of the clearly MNAR datasets
    on its own, and on data from outside the package it caught far fewer.
    With an instrument it flagged 18 of the 20 MNAR benchmarks and called the
    other 2 "MNAR or MAR". An instrument is a fully recorded column that is linked to the
    column with gaps but does not itself affect whether values go missing,
    such as the same measurement taken earlier or from another source.

    How it works
    ------------
    Because the missing values are missing, the data alone can never tell MAR
    and MNAR apart (Molenberghs et al. 2008), so every test of MAR adds an
    assumption. Two tests are used:

    * **Score test** (always run; Wang, Lu & Liu 2023). Assumes the chance a
      value is missing follows a logistic model, linear in the fully recorded
      columns and the value itself, and tests whether the value's coefficient
      is zero. The column's average is modelled as a smooth function of the
      fully recorded columns (natural cubic splines for numeric columns,
      dummy variables for categorical ones). An instrument is left out of the
      missingness model, which gives the test most of its power.
    * **Instrument test** (run when you name an instrument; after Breunig
      2019). Under MAR the instrument should not predict missingness once the
      other columns are accounted for. Logistic models with and without it
      are compared by a likelihood ratio test.

    missr never picks an instrument for you, because whether a column is a
    valid instrument cannot be checked from the data. Fully recorded numeric
    columns correlated with a column with gaps (|r| >= 0.3) are listed in
    ``candidates`` for you to judge.

    The tests run once per column with gaps, using only fully recorded
    columns as covariates. All p-values are Holm-adjusted together, and if any
    adjusted p-value is below `alpha` the verdict is "Evidence of MNAR".

    **When missingness bends.** The score test assumes that the chance a value
    is missing follows a straight line (on the logistic scale) in the fully
    recorded columns. If it bends instead, e.g. values are missing only below
    some age, the score test can mistake the bend for MNAR. So each score
    test is paired with a check comparing the straight-line model with a
    spline model (likelihood ratio test at level `alpha`). When both reject,
    the conclusion is "MNAR or MAR" rather than "Evidence of MNAR". An
    instrument test that rejects still counts as evidence of MNAR.
    Categorical columns with gaps and more than two levels cannot be
    score-tested and are reported as "Not testable".

    Parameters
    ----------
    data : pandas.DataFrame
        The data.
    instrument : dict, optional
        Pairs a column with gaps with a fully recorded numeric column to use as
        its instrument, e.g. ``{"employees": "employees_last_year"}``. If None
        (the default) only the score test runs, and possible instruments are
        suggested.
    alpha : float
        Significance level, default 0.05.
    verbose : bool
        If True, print the statistics, hypotheses and assumptions as well as
        the verdict. Only affects printing: the result always holds every
        number.

    Returns
    -------
    MarResult

    References
    ----------
    Wang H, Lu Z, Liu Y. Score test for missing at random or not under
    logistic missingness models. Biometrics. 2023. doi:10.1111/biom.13666

    Breunig C. Testing missing at random using instrumental variables.
    Journal of Business & Economic Statistics. 2019.
    doi:10.1080/07350015.2017.1302879

    Molenberghs G, Beunckens C, Sotto C, Kenward MG. Every missingness not at
    random model has a missingness at random counterpart with equal fit.
    JRSS B. 2008;70(2):371-88. doi:10.1111/j.1467-9868.2007.00640.x
    """


def mar(data, instrument: dict | None = None, alpha: float = 0.05, verbose: bool = False) -> MarResult:
    check_verbose(verbose)
    return MarResult(**run_mar_tests(data, instrument=instrument, alpha=alpha), verbose=bool(verbose))


def mnar(data, instrument: dict | None = None, alpha: float = 0.05, verbose: bool = False) -> MarResult:
    check_verbose(verbose)
    return MarResult(**run_mar_tests(data, instrument=instrument, alpha=alpha), verbose=bool(verbose))


mar.__doc__ = _MAR_DOC
mnar.__doc__ = _MAR_DOC
