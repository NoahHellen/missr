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
from ._format import (
    ENOUGH_POWER,
    NOTE_BENDS,
    NOTE_DISAGREE,
    NOTE_LOW_POWER,
    NOTE_NOT_ASKED,
    NOTE_SEPARATES,
    NOTE_UNCONFIRMED,
)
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
    power_chisq,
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
    "power",
    "conclusion",
    "note",
]

# Effect size missr must be able to detect before it rules MNAR out: the odds
# that a value is missing double for each standard deviation of the value.
MNAR_EFFECT = math.log(2)



@dataclass(repr=False)
class MarResult:
    """The result of :func:`mar` and :func:`mnar`.

    Attributes
    ----------
    verdict : str
        The verdict.
    result : str
        ``"evidence_of_mnar"`` (an instrument test found MNAR),
        ``"mnar_ruled_out"`` (instrument tests ruled MNAR out for every column
        with gaps), ``"mnar_or_mar"`` (a score test found signs of MNAR that
        are not confirmed), ``"no_evidence_of_mnar"`` (nothing found, but
        MNAR not ruled out) or ``"not_testable"``.
    driven_by : list
        The columns with evidence of MNAR, or for ``"mnar_or_mar"`` the
        columns where it is unclear.
    tests : pandas.DataFrame
        One row per test: ``variable``, ``test`` (``"score"`` or
        ``"instrument"``), ``instrument``, ``statistic`` (z for the score test,
        likelihood ratio for the instrument test), ``p_value``, ``p_adjusted``
        (Holm), ``power`` (instrument test only), ``conclusion`` and ``note``.
    link : pandas.DataFrame
        One row per column with gaps: ``variable``, ``p_value`` and
        ``p_adjusted`` (Holm) of a check of whether its gaps follow any fully
        recorded column, in a straight line or a curve. :func:`missr` uses it
        to tell MCAR from MAR.
    candidates : pandas.DataFrame
        Suggested instruments that were not used: ``variable``, ``candidate``,
        ``correlation``.
    skips : pandas.DataFrame
        One row per column with questions not asked (see "Before testing"):
        ``variable``, ``asked_when`` (the rule), ``not_asked`` (rows where it
        was not asked) and ``missing_answers`` (gaps where it was asked).
        Empty for most data.
    assumptions : list of str
        What missr assumed about the data before testing, as lines of text,
        printed with the result. Empty for most data.
    alpha, instrument, verbose
        The arguments used.
    """

    verdict: str
    result: str
    driven_by: list
    tests: pd.DataFrame
    link: pd.DataFrame
    candidates: pd.DataFrame
    alpha: float
    instrument: dict = field(default_factory=dict)
    verbose: bool = False
    skips: pd.DataFrame = field(default_factory=pd.DataFrame)
    assumptions: list = field(default_factory=list)

    def summary(self, verbose: bool | None = None) -> str:
        """The printed report. `verbose` defaults to the value used in the call."""
        from ._gaps import assumptions_block

        verbose = self.verbose if verbose is None else verbose
        lines = [
            *fmt.wrap(self.verdict),
            *fmt.next_steps(self, "mar"),
            *assumptions_block(self.assumptions),
            "",
        ]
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
        return untestable(NOTE_SEPARATES)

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
def instrument_test(y: np.ndarray, X_other: np.ndarray, w: np.ndarray, alpha: float = 0.01) -> dict:
    """Likelihood ratio test of whether the instrument predicts missingness.

    Under MAR, once the other fully recorded columns are accounted for, the
    instrument w should not help predict whether y is missing: w is linked to
    missingness only through y, and y's influence is ruled out by MAR. Under
    MNAR, w carries information about the missing y values and so predicts
    missingness. w enters as a straight line and a square, so the test also
    catches values going missing at both extremes, where missingness rises
    with w on both sides and a straight line alone would see nothing.
    """
    d = (~np.isnan(y)).astype(float)
    obs = d == 1
    if np.sum(~obs) < 5:
        return {**untestable("fewer than 5 missing values"), "strength": math.nan, "power": math.nan}
    strength = cor(w[obs], y[obs])
    fit0 = glm_binomial(X_other, d)
    w_scaled = (w - w.mean()) / np.std(w, ddof=1)
    fit1 = glm_binomial(np.column_stack([X_other, w_scaled, w_scaled**2]), d)
    df = fit1["rank"] - fit0["rank"]
    if df < 1:
        return {
            **untestable("the instrument is already explained by the other columns"),
            "strength": strength,
            "power": math.nan,
        }
    lr = max(fit0["deviance"] - fit1["deviance"], 0.0)
    power = instrument_power(y, X_other, w, df, alpha)
    note = None
    if math.isnan(strength) or abs(strength) < 0.3:
        note = "Weak instrument (|r| < 0.3): low power to detect MNAR"
    return {
        "statistic": lr,
        "p_value": pchisq_upper(lr, df),
        "note": note,
        "strength": strength,
        "power": power,
    }


def instrument_power(y: np.ndarray, X_other: np.ndarray, w: np.ndarray, df: int, alpha: float) -> float:
    """The instrument test's chance of detecting MNAR of size MNAR_EFFECT.

    Takes whichever is harder to detect: missingness rising with the value (a
    straight line) or rising at both extremes (a U shape). The instrument only
    sees the part of y it explains beyond the other columns (delta_r2). Under
    straight-line MNAR the logistic missingness model then gains a term with
    variance MNAR_EFFECT² delta_r2; under U-shaped MNAR, one with variance
    MNAR_EFFECT² delta_r2² (the square of a normal variable keeps only the
    square of the share explained). A likelihood ratio test for such a term
    is approximately noncentral chi-squared with noncentrality
    n p (1 - p) variance, p the share missing.
    """
    obs = ~np.isnan(y)
    y_obs = y[obs]
    if obs.sum() <= X_other.shape[1] + 3 or np.var(y_obs) == 0:
        return math.nan

    def rss(X):
        coef, _ = lsfit(X, y_obs)
        resid = y_obs - X @ np.nan_to_num(coef)
        return float(resid @ resid)

    X0 = X_other[obs]
    rss0 = rss(X0)
    rss1 = rss(np.column_stack([X0, w[obs]]))
    delta_r2 = max(rss0 - rss1, 0.0) / float(np.sum((y_obs - y_obs.mean()) ** 2))
    p = float(np.mean(~obs))
    ncp = len(y) * p * (1 - p) * MNAR_EFFECT**2 * delta_r2**2
    return power_chisq(df, ncp, alpha)


@quiet_fp
def link_test(missing: np.ndarray, prep: Prepared, cols: list) -> float:
    """Does whether y is missing depend on any fully recorded column?

    For each column, compare an intercept-only logistic model with one on
    that column (a spline for numeric columns) by a likelihood ratio test,
    then take the smallest p-value times the number of columns (Bonferroni).
    Little's test only compares averages, so it misses values going missing
    at both extremes of a recorded column; this check catches that. One small
    test per column keeps more power than one test on all columns at once.
    NaN if there is nothing to test.
    """
    d = (~missing).astype(float)
    if np.sum(d == 0) < 5 or not cols:
        return math.nan
    dev0 = glm_binomial(np.ones((len(d), 1)), d)["deviance"]
    ps = []
    for col in cols:
        X1 = build_design(prep, [col], spline_df=3)
        if X1.shape[1] < 2:
            ps.append(math.nan)
            continue
        fit1 = glm_binomial(X1, d)
        df = fit1["rank"] - 1
        ps.append(math.nan if df < 1 else pchisq_upper(max(dev0 - fit1["deviance"], 0.0), df))
    ps = np.array(ps, dtype=float)
    if np.all(np.isnan(ps)):
        return math.nan
    return min(1.0, float(np.nanmin(ps)) * int(np.sum(~np.isnan(ps))))


# Candidate instruments ----------------------------------------------------------


def find_candidates(
    prep: Prepared, instrument: dict, threshold: float = 0.3, gappy: list | None = None
) -> pd.DataFrame:
    """Fully recorded numeric columns correlated with a gappy column.

    Suggestions only, never used automatically: whether a column affects
    missingness only through the gappy column cannot be checked from the data.
    """
    rows = []
    numeric_complete = [c for c in prep.complete if prep.kinds[c] == "numeric"]
    for g in prep.gappy if gappy is None else gappy:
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


def _missing_mask(values) -> np.ndarray:
    if isinstance(values, pd.Categorical):
        return np.asarray(values.codes) < 0
    return np.isnan(np.asarray(values, dtype=float))


@quiet_fp
def run_mar_tests(data, instrument=None, alpha: float = 0.01, gaps=None) -> dict:
    from ._gaps import assumption_lines, category_test, few_gaps_test, find_skips

    df = check_input(data)
    check_alpha(alpha)
    prep = prepare_data(df)
    instrument = check_instrument(instrument, prep)
    # Questions not asked (see _gaps.py): each such column is tested only on
    # the rows where it was asked.
    if gaps is None:
        gaps = find_skips(prep)

    # Outcome mean model: flexible (splines), so curves are not mistaken for
    # MNAR. Missingness model: linear logistic, as in Wang, Lu & Liu (2023).
    X_mean_all = build_design(prep, prep.complete, spline_df=3)
    rows = []
    bend_p = []  # goodness-of-fit p-value per test row (NaN if none)
    link_p = dict.fromkeys(prep.gappy, math.nan)
    categories = []  # tested one category at a time
    reduced = {}  # tested against fewer fully recorded columns
    not_asked = []  # every gap a question not asked
    for g in prep.gappy:
        asked = gaps.asked.get(g)
        pg = prep.subset(asked)
        X_mean = X_mean_all if asked is None else build_design(pg, prep.complete, spline_df=3)
        y = ycat = None
        if prep.kinds[g] == "numeric":
            y = pg.values[g]
        elif prep.kinds[g] == "categorical":
            cat = pg.values[g].remove_unused_categories()
            if len(cat.categories) == 2:
                y = np.where(cat.codes < 0, np.nan, cat.codes.astype(float))
            else:
                ycat = cat
        miss = _missing_mask(pg.values[g])
        w_name = instrument.get(g)
        # An instrument is assumed not to affect missingness, so it is left
        # out of the missingness model. This exclusion gives the tests power.
        others = [c for c in prep.complete if c != w_name]

        if not miss.any():
            not_asked.append(g)
            bend_p.append(math.nan)
            rows.append(
                {"variable": g, "test": "score", "instrument": w_name,
                 **untestable(NOTE_NOT_ASKED), "power": math.nan}
            )  # fmt: skip
            continue

        link_p[g] = link_test(miss, pg, prep.complete)
        if y is None and ycat is None:
            res = untestable("the score test needs a numeric column")
            X_prop = None
        else:
            if ycat is not None:
                test = lambda yy, X, Xm: category_test(yy, X, Xm, score_test)  # noqa: E731
                yy = ycat
            else:
                test, yy = score_test, y
            X_prop = build_design(pg, others, spline_df=0)
            res = test(yy, X_prop, X_mean)
            if res["note"] == NOTE_SEPARATES:
                few = few_gaps_test(yy, (~miss).astype(float), pg, others, X_mean, test)
                if few is not None:
                    res, cols = few
                    X_prop = build_design(pg, cols, spline_df=0)
                    reduced[g] = cols
            if ycat is not None and not math.isnan(res["p_value"]):
                categories.append(g)
        rows.append({"variable": g, "test": "score", "instrument": w_name, **res, "power": math.nan})
        if math.isnan(res["p_value"]):
            bend_p.append(math.nan)
        else:
            cov_cols = reduced.get(g, others)
            bend_p.append(
                logistic_gof(
                    np.where(miss, np.nan, 1.0), X_prop, build_design(pg, cov_cols, spline_df=3)
                )
            )

        if w_name is not None:
            if y is None:
                res = untestable("the instrument test needs a numeric column")
            else:
                X_other = build_design(pg, others, spline_df=3)
                res = instrument_test(y, X_other, pg.values[w_name], alpha)
            res.pop("strength", None)
            rows.append(
                {"variable": g, "test": "instrument", "instrument": w_name, "power": math.nan, **res}
            )
            bend_p.append(math.nan)

    tests = pd.DataFrame(
        rows, columns=["variable", "test", "instrument", "statistic", "p_value", "power", "note"]
    )
    tests = tests.astype({"statistic": float, "p_value": float, "power": float})
    p = tests["p_value"].to_numpy()
    ok = ~np.isnan(p)
    p_adj = np.full(len(p), np.nan)
    p_adj[ok] = holm(p[ok])
    tests["p_adjusted"] = p_adj
    reject = ~np.isnan(p_adj) & (p_adj < alpha)
    var = tests["variable"].to_numpy()
    is_score = (tests["test"] == "score").to_numpy()
    is_inst = ~is_score
    power = tests["power"].to_numpy(dtype=float)
    bend = np.array(bend_p, dtype=float)

    # Only an instrument test gives confident evidence of MNAR. On data from
    # outside the package, the score test alone rejected about as often under
    # MAR as under MNAR, so a score-test rejection on its own is a sign to
    # follow up with an instrument, not an answer.
    confirmed = reject & is_inst
    confirmed_vars = set(var[confirmed])
    # An instrument test that found nothing, with enough data to have found
    # MNAR of size MNAR_EFFECT, rules MNAR out for its column.
    with np.errstate(invalid="ignore"):
        powered = ~np.isnan(power) & (power >= ENOUGH_POWER)
        bends_bend = ~np.isnan(bend) & (bend < alpha)
    rules_out = is_inst & ok & ~reject & powered
    # Why a score-test rejection is not an answer:
    # * bends: whether values are missing bends with the fully recorded
    #   columns, so MAR with a bend looks the same as MNAR;
    # * disagree: the instrument test rules MNAR out, so the tests disagree;
    # * unconfirmed: nothing else backs it up.
    in_set = lambda mask: np.isin(var, list(set(var[mask])))  # noqa: E731
    open_score = reject & is_score & ~np.isin(var, list(confirmed_vars))
    bends = open_score & bends_bend
    disagree = open_score & ~bends & in_set(rules_out)
    unconfirmed = open_score & ~bends & ~disagree
    rules_out = rules_out & ~in_set(disagree)
    # An instrument that rules MNAR out also settles a bend.
    ruled_out_cols = list(dict.fromkeys(var[rules_out]))
    ambiguous = (bends & ~np.isin(var, ruled_out_cols)) | disagree | unconfirmed

    tests["conclusion"] = np.where(
        np.isin(var, not_asked),
        "Not asked",
        np.where(
            np.isnan(p_adj),
            "Not testable",
            np.where(
                open_score,
                "MNAR or MAR",
                np.where(
                    reject,
                    "Evidence of MNAR",
                    np.where(rules_out, "MNAR ruled out", "No evidence of MNAR"),
                ),
            ),
        ),
    )
    tests["note"] = tests["note"].astype(object)
    for i in np.flatnonzero(bends):
        tests.loc[tests.index[i], "note"] = (
            f"{NOTE_BENDS} "
            f"({fmt.fmt_p_eq(bend[i]) if bend[i] < 0.001 else 'p = ' + repr(float(f'{bend[i]:.2g}'))}), "
            "which looks like MNAR to the score test; an instrument can tell them apart"
        )
    for i in np.flatnonzero(disagree):
        tests.loc[tests.index[i], "note"] = NOTE_DISAGREE
    for i in np.flatnonzero(unconfirmed):
        tests.loc[tests.index[i], "note"] = NOTE_UNCONFIRMED
    low_power = is_inst & ok & ~reject & ~powered
    for i in np.flatnonzero(low_power):
        tests.loc[tests.index[i], "note"] = (
            f"{NOTE_LOW_POWER} (power {_r_round(100 * power[i])}%, needs "
            f"{100 * ENOUGH_POWER:g}%)"
        )
    tests = tests[TEST_COLUMNS]

    clear = confirmed
    driven_by = list(dict.fromkeys(var[clear if clear.any() else ambiguous]))
    if clear.any():
        result = "evidence_of_mnar"
    elif all(g in ruled_out_cols for g in prep.gappy if g not in not_asked):
        result = "mnar_ruled_out"
    elif driven_by:
        result = "mnar_or_mar"
    elif not ok.any():
        result = "not_testable"
    else:
        result = "no_evidence_of_mnar"

    link_arr = np.array([link_p[g] for g in prep.gappy], dtype=float)
    link_adj = np.full(len(link_arr), np.nan)
    link_ok = ~np.isnan(link_arr)
    link_adj[link_ok] = holm(link_arr[link_ok])
    link = pd.DataFrame(
        {"variable": list(prep.gappy), "p_value": link_arr, "p_adjusted": link_adj}
    )

    return {
        "verdict": fmt.mar_verdict(result, driven_by, tests),
        "result": result,
        "driven_by": driven_by,
        "tests": tests,
        "link": link,
        "candidates": find_candidates(prep, instrument, gappy=[g for g in prep.gappy if g not in not_asked]),
        "alpha": alpha,
        "instrument": instrument,
        "skips": gaps.skips,
        "assumptions": assumption_lines(
            skips=gaps.skips, recoded=prep.recoded, categories=categories, reduced=reduced
        ),
    }


def _r_round(x: float) -> str:
    """R's round(x) printed as an integer (halves to even)."""
    return str(int(round(x)))


_MAR_DOC = """Test whether missing data are missing at random (MAR) or not (MNAR).

    :func:`mar` and :func:`mnar` run the same tests and give the same answer;
    use whichever name matches the question you are asking. The result is one
    verdict for the whole data frame. missr only states an answer when it is
    confident; otherwise it says it can't tell and what would help:

    * "MNAR in `x` (confident)": an instrument test found that whether a value
      of `x` is missing depends on the missing value itself.
    * "Not MNAR (confident)": every column with gaps had an instrument test
      with enough data to find MNAR, and none did.
    * "Can't tell whether the data are MAR or MNAR": with the reason, and what
      would help (usually an instrument, sometimes more rows).

    **Without an instrument, mar() can't give a confident answer.** On data
    from outside the package, the score test alone said MNAR about as often on
    MAR data as on MNAR data, so its findings are reported as signs to follow
    up, never as an answer. An instrument is a fully recorded column that is
    linked to the column with gaps but doesn't itself affect whether values go
    missing, such as the same measurement taken earlier or from another
    source. If your data has none, consider adding one.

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
    columns as covariates. All p-values are Holm-adjusted together.

    **When missingness bends.** The score test assumes that the chance a value
    is missing follows a straight line (on the logistic scale) in the fully
    recorded columns. If it bends instead, e.g. values are missing only below
    some age, the score test can mistake the bend for MNAR. So each score
    test is paired with a check comparing the straight-line model with a
    spline model (likelihood ratio test at level `alpha`), and the note says
    when that is why the result is unclear.

    **When MNAR is ruled out.** An instrument test that finds nothing rules
    MNAR out only if it had enough data to find it: a power of at least 80% to
    detect MNAR where the odds of a value going missing double for each
    standard deviation of the value, whether missingness rises with the value
    or at both extremes. The instrument enters the test as a straight line
    and a square, so it can catch both. Power depends on the number of rows,
    the share missing, and how much the instrument explains about the column
    beyond the other columns.

    **Before testing.** Some data have structure in their gaps that would
    stop the tests running. missr accounts for it and lists what it assumed
    under "What missr assumed about your data" in the print-out (and in
    ``assumptions``). Each step only changes columns that could not be tested
    otherwise, so data without such structure give the same results as
    missr 2.3.1.

    * *Questions not asked.* When a column with gaps is missing in every row
      where a fully recorded column has certain values (at least 20 rows),
      and the fully recorded columns separate its missing and recorded rows,
      missr reads those gaps as questions not asked, as when a questionnaire
      skips questions that don't apply ("If yes: ..."). They are not missing
      answers, so the column is tested only on the rows where it was asked
      (up to three such rules per column, see ``skips``). A column whose
      every gap is a question not asked is reported as "Not asked" and
      doesn't count towards the verdict.
    * *Ordered categories.* A column with gaps that is an ordered
      categorical, or has 3 or more categories that are all numbers, is
      tested as numbers: 1, 2, 3, ... in the order of its categories, or the
      numbers themselves.
    * *Other categories.* A column with gaps with 3 to 20 unordered
      categories is tested one category at a time as a yes/no column. Its
      p-value is the smallest one times the number of categories
      (Bonferroni).
    * *Fewer columns compared.* When the fully recorded columns together
      separate a column's missing and recorded rows, usually because it has
      too few gaps for that many columns, the score test uses only the
      columns most linked to its gaps that don't separate them: one per 10
      gaps, at least one. If a column left out drives the gaps, the score
      test can mistake that for MNAR.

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
        Significance level, default 0.01. missr only gives a confident answer
        when a test passes this level.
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


def mar(data, instrument: dict | None = None, alpha: float = 0.01, verbose: bool = False) -> MarResult:
    check_verbose(verbose)
    return MarResult(**run_mar_tests(data, instrument=instrument, alpha=alpha), verbose=bool(verbose))


def mnar(data, instrument: dict | None = None, alpha: float = 0.01, verbose: bool = False) -> MarResult:
    check_verbose(verbose)
    return MarResult(**run_mar_tests(data, instrument=instrument, alpha=alpha), verbose=bool(verbose))


mar.__doc__ = _MAR_DOC
mnar.__doc__ = _MAR_DOC
