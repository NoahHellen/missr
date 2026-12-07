"""Most likely mechanism: a classifier learned from datasets with known
mechanisms. Mirrors R/likely.R in the R package; see that file and
:func:`missr.missr` for what the features mean and how the model was trained.
"""

from __future__ import annotations

import math
import warnings

import numpy as np
import pandas as pd

from . import _format as fmt
from . import _model
from ._checks import Prepared, prepare_data
from ._mar import build_design, link_test, score_test
from ._mcar import mcar
from ._stats import glm_binomial, lsfit, pchisq_upper, quiet_fp

FEATURES = [
    "log_n", "frac", "n_cov", "n_gappy", "little", "link", "lin_all",
    "pseudo_r2", "bend", "r2", "score", "idx_share", "idx_beyond", "idx_p",
    "cosine", "cross", "steep", "steep_max",
]  # fmt: skip

MECHANISMS = ["MCAR", "MAR", "MNAR"]


def neg_log_p(p, cap: float = 30.0) -> float:
    """-log10(p), capped; NaN stays NaN."""
    if p is None or math.isnan(p):
        return math.nan
    return min(cap, -math.log10(max(p, 1e-300)))


def _fit(X, d, link="logit"):
    return glm_binomial(X, d, link=link)


def lr_test_p(small, big) -> float:
    df = big["rank"] - small["rank"]
    if df < 1:
        return math.nan
    return pchisq_upper(max(small["deviance"] - big["deviance"], 0.0), df)


def _sd(x) -> float:
    return float(np.std(x, ddof=1)) if len(x) > 1 else math.nan


def _scale(M: np.ndarray) -> np.ndarray:
    return (M - M.mean(axis=0)) / M.std(axis=0, ddof=1)


def _quantile7(x: np.ndarray, probs: np.ndarray) -> np.ndarray:
    """R's quantile(type = 7)."""
    xs = np.sort(x)
    n = len(xs)
    index = (n - 1) * probs
    lo = np.floor(index).astype(int)
    hi = np.ceil(index).astype(int)
    qs = xs[lo]
    h = index - lo
    return np.where(index > lo, (1 - h) * qs + h * xs[hi], qs)


def little_column(y: np.ndarray, prep: Prepared) -> float:
    """Little's test on one gappy column and the fully recorded numeric columns."""
    num = [c for c in prep.complete if prep.kinds[c] == "numeric"]
    if not num:
        return math.nan
    df = pd.DataFrame({**{c: prep.values[c] for c in num}, ".y": y})
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            return mcar(df).p_value
    except Exception:  # noqa: BLE001 - mirrors R's tryCatch
        return math.nan


@quiet_fp
def column_features(y: np.ndarray, g: str, prep: Prepared, X_lin, X_spl) -> dict:
    d = np.isnan(y).astype(float)  # 1 = missing
    obs = d == 0
    n = len(y)
    f = dict.fromkeys(FEATURES, math.nan)
    f["log_n"] = math.log(n)
    f["frac"] = float(d.mean())
    f["n_cov"] = X_lin.shape[1] - 1
    f["n_gappy"] = len(prep.gappy)
    f["little"] = neg_log_p(little_column(y, prep))
    f["link"] = neg_log_p(link_test(~obs, prep, prep.complete))
    if (
        X_lin.shape[1] < 2
        or np.sum(~obs) < 5
        or np.sum(obs) <= X_spl.shape[1] + 5
        or _sd(y[obs]) == 0
    ):
        return f
    y_obs = y[obs]

    null = _fit(np.ones((n, 1)), d)
    lin = _fit(X_lin, d)
    spl = _fit(X_spl, d)
    f["lin_all"] = neg_log_p(lr_test_p(null, lin))
    f["pseudo_r2"] = 1 - spl["deviance"] / null["deviance"]
    f["bend"] = neg_log_p(lr_test_p(lin, spl))

    theta, rank = lsfit(X_spl[obs], y_obs)
    theta = np.where(np.isnan(theta), 0.0, theta)
    mu = X_spl @ theta
    rss = float(np.sum((y_obs - mu[obs]) ** 2))
    tss = float(np.sum((y_obs - y_obs.mean()) ** 2))
    n_obs = int(np.sum(obs))
    f["r2"] = max(0.0, 1 - (rss / (n_obs - rank)) / (tss / (n_obs - 1)))

    lin_all = f["lin_all"]
    p_spl = lr_test_p(null, spl)
    related = (not math.isnan(lin_all) and lin_all > -math.log10(0.05)) or (
        not math.isnan(p_spl) and p_spl < 0.05
    )

    mu_sd = _sd(mu)
    if related and math.isfinite(mu_sd) and mu_sd > 0:
        m = (mu - mu.mean()) / mu_sd
        cubic = np.column_stack([m, m**2, m**3])
        idx = _fit(np.column_stack([np.ones(n), cubic]), d)
        both = _fit(np.column_stack([X_spl, cubic]), d)
        gain = null["deviance"] - spl["deviance"]
        if gain > 0:
            f["idx_share"] = min(1.0, max(0.0, null["deviance"] - idx["deviance"]) / gain)
        f["idx_beyond"] = neg_log_p(lr_test_p(idx, both))
        f["idx_p"] = neg_log_p(lr_test_p(null, idx))

        sigma = math.sqrt(rss / (n_obs - rank)) if n_obs > rank else math.nan
        if math.isfinite(sigma) and sigma > 0:
            mr = (mu - mu.mean()) / sigma

            def probit(X):
                cf = _fit(X, d, link="probit")["coef"]
                return np.where(np.isnan(cf), 0.0, cf)

            f["steep"] = min(10.0, abs(probit(np.column_stack([np.ones(n), mr]))[1]))
            cub = probit(np.column_stack([np.ones(n), mr, mr**2, mr**3]))
            grid = _quantile7(mr, 0.05 + np.arange(19) * 0.05)
            slope = cub[1] + 2 * cub[2] * grid + 3 * cub[3] * grid**2
            f["steep_max"] = min(10.0, float(np.max(np.abs(slope))))

    Xs = X_lin.copy()
    Xs[:, 1:] = _scale(Xs[:, 1:])
    a = _fit(Xs, d)["coef"][1:]
    b = lsfit(Xs[obs], y_obs)[0][1:]
    ok = ~np.isnan(a) & ~np.isnan(b)
    if related and ok.sum() >= 2 and np.sum(a[ok] ** 2) > 0 and np.sum(b[ok] ** 2) > 0:
        f["cosine"] = abs(float(a[ok] @ b[ok])) / math.sqrt(
            float(np.sum(a[ok] ** 2) * np.sum(b[ok] ** 2))
        )

    f["score"] = abs(score_test(y, X_lin, X_spl)["statistic"])

    cross_p = []
    for z in prep.gappy:
        if z == g or prep.kinds[z] != "numeric":
            continue
        zz = prep.values[z]
        oz = ~np.isnan(zz)
        if oz.sum() < 30 or d[oz].sum() < 5 or (1 - d[oz]).sum() < 5 or _sd(zz[oz]) == 0:
            continue
        zs = (zz[oz] - zz[oz].mean()) / _sd(zz[oz])
        a0 = _fit(X_spl[oz], d[oz])
        a1 = _fit(np.column_stack([X_spl[oz], zs, zs**2]), d[oz])
        cross_p.append(lr_test_p(a0, a1))
    cross_p = [p for p in cross_p if not math.isnan(p)]
    if cross_p:
        f["cross"] = neg_log_p(min(1.0, min(cross_p) * len(cross_p)))
    return f


def mechanism_features(df: pd.DataFrame) -> pd.DataFrame:
    """One row of features per gappy column that can be classified."""
    prep = prepare_data(df)
    X_lin = build_design(prep, prep.complete, spline_df=0)
    X_spl = build_design(prep, prep.complete, spline_df=3)
    rows = {}
    for g in prep.gappy:
        if prep.kinds[g] == "numeric":
            y = prep.values[g]
        elif prep.kinds[g] == "categorical":
            cat = prep.values[g].remove_unused_categories()
            if len(cat.categories) != 2:
                continue
            y = np.where(cat.codes < 0, np.nan, cat.codes.astype(float))
        else:
            continue
        rows[g] = column_features(np.asarray(y, dtype=float), g, prep, X_lin, X_spl)
    return pd.DataFrame.from_dict(rows, orient="index", columns=FEATURES)


def model_inputs(f: pd.DataFrame) -> pd.DataFrame:
    """The model's inputs: features with gaps filled, indicators, interactions."""
    x = f.copy()
    x["has_idx"] = (~f["idx_share"].isna()).astype(float)
    x["has_cos"] = (~f["cosine"].isna()).astype(float)
    x["has_cross"] = (~f["cross"].isna()).astype(float)
    x["has_steep"] = (~f["steep"].isna()).astype(float)
    x[FEATURES] = x[FEATURES].fillna(0.0)
    s = x["lin_all"] / 30
    x["sig"] = np.maximum(np.maximum(x["little"], x["link"]), x["lin_all"])
    x["sig_low"] = np.minimum(x["sig"], 3)
    x["sig_high"] = np.maximum(x["sig"] - 3, 0)
    x["idx_share_s"] = x["idx_share"] * s
    x["idx_beyond_s"] = x["idx_beyond"] / (1 + x["lin_all"])
    x["cos_s"] = x["cosine"] * s
    x["idxp_ratio"] = x["idx_p"] / (1 + x["lin_all"])
    x["r2_idx"] = x["r2"] * x["idx_share"]
    x["r2_s"] = x["r2"] * s
    x["score_r2"] = x["score"] * x["r2"]
    x["steep_excess"] = np.maximum(x["steep_max"] - 1, 0)
    return x


def predict_mechanism(f: pd.DataFrame) -> pd.DataFrame:
    """Probabilities of MCAR, MAR and MNAR per row of features."""
    x = model_inputs(f)[_model.INPUTS].to_numpy(dtype=float)
    z = (x - np.array(_model.CENTER)) / np.array(_model.SCALE)
    z1 = np.column_stack([np.ones(len(z)), z])
    eta = np.column_stack([np.zeros(len(z)), z1 @ np.array(_model.COEF_MAR), z1 @ np.array(_model.COEF_MNAR)])
    p = np.exp(eta - eta.max(axis=1, keepdims=True))
    p /= p.sum(axis=1, keepdims=True)
    return pd.DataFrame(p, index=f.index, columns=MECHANISMS)


def empty_columns() -> pd.DataFrame:
    return pd.DataFrame(
        {"variable": pd.Series(dtype=object), "likely": pd.Series(dtype=object),
         "MCAR": pd.Series(dtype=float), "MAR": pd.Series(dtype=float),
         "MNAR": pd.Series(dtype=float), "reason": pd.Series(dtype=object)}
    )  # fmt: skip


def likely_mechanism(df: pd.DataFrame, mcar_res, mar_res, alpha: float):
    """The learned model's view per column, adjusted by the formal tests, and
    one mechanism for the data frame (as R's likely_mechanism()). None if no
    column can be classified."""
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            f = mechanism_features(df)
    except Exception:  # noqa: BLE001 - mirrors R's tryCatch
        return None
    if f.empty:
        return None
    p = predict_mechanism(f).to_numpy().copy()
    names = list(f.index)
    tests = mar_res.tests

    def renorm(row):
        if row.sum() <= 0:
            row = np.array([0.0, 0.5, 0.5])
        return row / row.sum()

    link = mar_res.link
    for i, v in enumerate(names):
        inst = tests.loc[(tests["variable"] == v) & (tests["test"] == "instrument"), "conclusion"]
        if len(inst) and inst.iloc[0] == "Evidence of MNAR":
            p[i] = [0.0, 0.0, 1.0]
        elif len(inst) and inst.iloc[0] == "MNAR ruled out":
            p[i, 2] = 0.0
        link_p = link.loc[link["variable"] == v, "p_adjusted"]
        if len(link_p) and not math.isnan(float(link_p.iloc[0])) and float(link_p.iloc[0]) < alpha:
            p[i, 0] = 0.0
        p[i] = renorm(p[i])
    likely = [MECHANISMS[int(np.argmax(row))] for row in p]
    little_rejects = not math.isnan(mcar_res.p_value) and mcar_res.p_value < alpha
    if little_rejects and all(m == "MCAR" for m in likely):
        i = int(np.argmin(p[:, 0]))
        p[i, 0] = 0.0
        p[i] = renorm(p[i])
        likely[i] = MECHANISMS[int(np.argmax(p[i]))]

    prep = prepare_data(df)
    reasons = []
    for v, m in zip(names, likely):
        try:
            with warnings.catch_warnings():
                warnings.simplefilter("ignore")
                reasons.append(column_reason(v, m, prep))
        except Exception:  # noqa: BLE001 - mirrors R's tryCatch
            reasons.append(None)
    columns = pd.DataFrame(
        {
            "variable": names,
            "likely": likely,
            "MCAR": p[:, 0],
            "MAR": p[:, 1],
            "MNAR": p[:, 2],
            "reason": reasons,
        }
    )
    if "MNAR" in likely:
        mechanism = "MNAR"
    elif "MAR" in likely:
        mechanism = "MAR"
    else:
        mechanism = "MCAR"
    deciding = [m == mechanism for m in likely]
    k = MECHANISMS.index(mechanism)
    if mechanism == "MCAR":
        probability = float(p[:, 0].min())
    else:
        probability = float(p[deciding, k].max())
    return {
        "mechanism": mechanism,
        "probability": probability,
        "driven_by": [v for v, dec in zip(names, deciding) if dec],
        "columns": columns,
    }


def fmt_value(x: float) -> str:
    """A number for a sentence, as R's fmt_value(): 3 significant digits,
    thousands separated."""
    x = float(x)
    if x == 0 or not math.isfinite(x):
        v = x
    else:
        v = round(x, 3 - int(math.floor(math.log10(abs(x)))) - 1)
    if v == round(v) and abs(v) < 1e15:
        return f"{int(round(v)):,}"
    return str(v)


def strongest_driver(miss: np.ndarray, prep: Prepared):
    """The fully recorded column that best predicts where a column is missing,
    by a likelihood ratio test of missingness on that column alone."""
    d = miss.astype(float)
    null = _fit(np.ones((len(d), 1)), d)
    best, best_p = None, math.inf
    for col in prep.complete:
        X = build_design(prep, [col], spline_df=0)
        if X.shape[1] < 2:
            continue
        p = lr_test_p(null, _fit(X, d))
        if not math.isnan(p) and p < best_p:
            best, best_p = col, p
    return best


def column_reason(g: str, likely: str, prep: Prepared) -> str:
    """One sentence on why the model sees column `g` as `likely` (as R's
    column_reason())."""
    vals = prep.values[g]
    if prep.kinds[g] == "numeric":
        y = np.asarray(vals, dtype=float)
        miss = np.isnan(y)
    else:
        y = None
        miss = np.asarray(pd.isna(vals))
    gb = f"`{g}`"
    if likely == "MCAR":
        return f"Rows where {gb} is missing look much like the rest, so its gaps look random."
    if likely == "MAR":
        drv = strongest_driver(miss, prep)
        if drv is None:
            return f"The gaps in {gb} follow the recorded columns."
        db = f"`{drv}`"
        if prep.kinds[drv] == "categorical":
            cat = prep.values[drv].remove_unused_categories()
            codes = np.asarray(cat.codes)
            rates = [float(miss[codes == k].mean()) for k in range(len(cat.categories))]
            k = int(np.argmax(rates))
            top = cat.categories[k]
            rest = float(miss[codes != k].mean())
            return (
                f'{gb} is missing more often when {db} is "{top}" '
                f"({fmt.fmt_pct(max(rates))[0]} of those rows, against "
                f"{fmt.fmt_pct(rest)[0]} of the rest)."
            )
        x = np.asarray(prep.values[drv], dtype=float)
        m1, m0 = float(x[miss].mean()), float(x[~miss].mean())
        if abs(m1 - m0) < 0.1 * _sd(x):
            return (
                f"The gaps in {gb} follow {db}, mostly at its highest or "
                "lowest values or in its middle."
            )
        return (
            f"{gb} is missing more often where {db} is "
            f"{'higher' if m1 > m0 else 'lower'} ({db} averages {fmt_value(m1)} "
            f"where {gb} is missing, against {fmt_value(m0)} where it was recorded)."
        )
    vague = f"Whether {gb} is missing seems to depend on its own values."
    if y is None:
        return vague
    X = build_design(prep, prep.complete, spline_df=0)
    obs = ~miss
    if X.shape[1] < 2 or obs.sum() <= X.shape[1] + 1:
        return vague
    theta, _ = lsfit(X[obs], y[obs])
    theta = np.where(np.isnan(theta), 0.0, theta)
    mu = X @ theta
    y_obs = y[obs]
    tss = float(((y_obs - y_obs.mean()) ** 2).sum())
    r2 = 1 - float(((y_obs - mu[obs]) ** 2).sum()) / tss if tss > 0 else math.nan
    if not math.isfinite(r2) or r2 < 0.05:
        return (
            f"{vague} The other columns predict it too loosely to say whether "
            "high or low values go missing."
        )
    m1, m0 = float(mu[miss].mean()), float(y_obs.mean())
    if abs(m1 - m0) < 0.1 * _sd(y_obs):
        return (
            f"{vague} Going by the other columns, the missing values would "
            "average about the same as the recorded ones, so the highest and "
            "lowest values may be the ones going missing."
        )
    low = m1 < m0
    return (
        f"Going by the other columns, the missing values of {gb} would be "
        f"{'lower' if low else 'higher'} than the recorded ones (about "
        f"{fmt_value(m1)} on average, against {fmt_value(m0)}), so "
        f"{'low' if low else 'high'} values seem to be the ones going missing."
    )


def likely_verdict(likely: dict) -> str:
    prob = likely["probability"]
    if prob >= 0.8:
        lead = "Most likely"
    elif prob >= 0.6:
        lead = "Probably"
    else:
        lead = "Leaning towards"
    pct = fmt.fmt_pct(prob)[0]
    cols = fmt.backtick(likely["driven_by"])
    mech = likely["mechanism"]
    if mech == "MCAR":
        head = f"{lead} MCAR (estimated probability {pct}): the gaps look random."
    elif mech == "MAR":
        head = (
            f"{lead} MAR (estimated probability {pct}): whether a value of {cols} is "
            "missing seems to depend on values that were recorded, not on the "
            "missing values."
        )
    else:
        head = (
            f"{lead} MNAR in {cols} (estimated probability {pct}): whether a value "
            "is missing seems to depend on the missing value itself."
        )
    parts = [head]
    if mech != "MCAR":
        cols_df = likely["columns"]
        rows = cols_df[cols_df["variable"].isin(likely["driven_by"])]
        parts += [r for r in rows["reason"] if isinstance(r, str)]
    if prob < 0.6:
        cols_df = likely["columns"]
        row = cols_df[cols_df["variable"] == likely["driven_by"][0]].iloc[0]
        others = [m for m in MECHANISMS if m != mech]
        vals = [float(row[m]) for m in others]
        j = int(np.argmax(vals))
        parts.append(f"{others[j]} is also possible ({fmt.fmt_pct(vals[j])[0]}).")
    parts.append(
        "This is a best guess learned from thousands of datasets with known "
        "mechanisms, not a proof: the data alone can't settle it."
    )
    return " ".join(parts)


def step_summary_model(columns: pd.DataFrame) -> list[str]:
    """"`y`: MNAR 87% (MAR 10%, MCAR 3%)", one line per column."""
    out = []
    for _, row in columns.iterrows():
        probs = {m: float(row[m]) for m in MECHANISMS}
        others = sorted((m for m in MECHANISMS if m != row["likely"]), key=lambda m: -probs[m])
        rest = ", ".join(f"{m} {fmt.fmt_pct(probs[m])[0]}" for m in others)
        out.append(f"`{row['variable']}`: {row['likely']} {fmt.fmt_pct(probs[row['likely']])[0]} ({rest})")
    return out
