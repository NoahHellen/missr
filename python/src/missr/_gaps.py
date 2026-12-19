"""Structure in the gaps that missr accounts for before testing, so that more
columns can be tested. A port of R's gaps.R. Each step only changes columns
that missr 2.3.1 could not test at all, and each is written down as an
assumption that is printed with the result:

* Questions not asked (skip logic). A column with gaps is missing in every
  row where a fully recorded column has certain values, e.g. "If yes: ..."
  questions in a questionnaire. Those gaps are not missing answers: there was
  nothing to answer. The column is tested on the rows where it was asked.
  Only used when the fully recorded columns separate missing from recorded
  rows, the case where the score test can't run.
* Ordered categories with gaps (ordered categoricals, or categories that are
  all numbers) are tested as the numbers 1, 2, 3, ... (prepare_data()).
* Other categories with gaps (3 or more) are tested one category at a time,
  as yes/no columns (category_test()).
* Too few missing values for all the fully recorded columns at once (the
  logistic missingness model separates): the score test uses only the columns
  most linked to the gaps (few_gaps_test()).
"""

from __future__ import annotations

import math
import re
from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from . import _format as fmt
from ._checks import Prepared, prepare_data
from ._mar import build_design, untestable
from ._stats import glm_binomial, pchisq_upper, quiet_fp

# Rows where a value of a gate column covers at least this many rows before
# missr reads "always missing there" as "not asked there".
MIN_NOT_ASKED = 20
# Rules of the kind "asked only when ..." found per column, at most.
MAX_SKIP_RULES = 3
# A logistic model needs about this many missing values per covariate.
GAPS_PER_COVARIATE = 10

SKIP_COLUMNS = ["variable", "asked_when", "not_asked", "missing_answers"]


@dataclass
class Gaps:
    """Questions not asked: `asked` maps a column with a skip rule to a
    boolean mask (True where it was asked); `skips` describes the rules;
    `recoded` lists the ordered categories tested as numbers."""

    asked: dict = field(default_factory=dict)
    skips: pd.DataFrame = field(default_factory=lambda: empty_skips())
    recoded: list = field(default_factory=list)


def empty_skips() -> pd.DataFrame:
    return pd.DataFrame(
        {
            "variable": pd.Series(dtype=object),
            "asked_when": pd.Series(dtype=object),
            "not_asked": pd.Series(dtype=int),
            "missing_answers": pd.Series(dtype=int),
        }
    )


def missing_mask(prep: Prepared, col) -> np.ndarray:
    v = prep.values[col]
    if isinstance(v, pd.Categorical):
        return np.asarray(v.codes) < 0
    if prep.kinds[col] == "numeric":
        return np.isnan(np.asarray(v, dtype=float))
    return np.asarray(pd.isna(v))


@quiet_fp
def separates(d: np.ndarray, X: np.ndarray) -> bool:
    """Does a linear logistic model of `d` on `X` separate (fitted
    probabilities pinned at 0 or 1, or no convergence)? Same rule as
    score_test()."""
    fit = glm_binomial(X, np.asarray(d, dtype=float))
    p = fit["fitted"]
    coef = fit["coef"]
    return bool(
        not fit["converged"]
        or np.any((p < 1e-8) | (p > 1 - 1e-8))
        or not np.all(np.isfinite(coef[~np.isnan(coef)]))
    )


def r_character(v) -> str:
    """A value as R's as.character() writes it."""
    if isinstance(v, (bool, np.bool_)):
        return "TRUE" if v else "FALSE"
    if isinstance(v, (float, np.floating)):
        if math.isfinite(v) and v == round(v) and abs(v) < 1e15:
            return str(int(v))
        return format(float(v), ".15g")
    return str(v)


def gate_values(prep: Prepared, col) -> np.ndarray | None:
    """Values a column can gate on, as text: categories, and numeric columns
    with at most 10 distinct values. None otherwise."""
    x = prep.values[col]
    if prep.kinds[col] == "categorical":
        return np.array([r_character(v) for v in np.asarray(x, dtype=object)], dtype=object)
    if prep.kinds[col] == "numeric" and len(np.unique(x)) <= 10:
        return np.array([r_character(v) for v in x], dtype=object)
    return None


def find_gate(miss: np.ndarray, prep: Prepared, cols: list):
    """The fully recorded column whose values mark the most rows where `miss`
    is always True. None if no value covers MIN_NOT_ASKED rows."""
    best = None
    for col in cols:
        key = gate_values(prep, col)
        if key is None:
            continue
        values = sorted(set(key))
        n_all = {v: int(np.sum(key == v)) for v in values}
        n_miss = {v: int(np.sum(key[miss] == v)) for v in values}
        always = [v for v in values if n_miss[v] == n_all[v]]
        if not always or len(always) == len(values):
            continue
        n_out = sum(n_all[v] for v in always)
        if n_out < MIN_NOT_ASKED:
            continue
        if best is None or n_out > best["rows"]:
            best = {
                "column": col,
                "not_asked": always,
                "asked": [v for v in values if v not in always],
                "rows": n_out,
            }
    return best


def asked_when_text(rule: dict) -> str:
    """"`q7` is 1", "`q7` is 1 or 2", or "`q7` is not 0"."""

    def q(vals):
        return " or ".join(v if re.fullmatch(r"-?[0-9.]+", v) else f'"{v}"' for v in vals)

    if len(rule["asked"]) <= 2 or len(rule["asked"]) <= len(rule["not_asked"]):
        return f"`{rule['column']}` is {q(rule['asked'])}"
    return f"`{rule['column']}` is not {q(rule['not_asked'])}"


def find_skips(prep: Prepared) -> Gaps:
    """Skip rules for every column with gaps."""
    n = prep.n
    X_all = None
    asked, rows = {}, []
    for g in prep.gappy:
        keep = np.ones(n, dtype=bool)
        miss_all = missing_mask(prep, g)
        rules = []
        for k in range(MAX_SKIP_RULES):
            miss = miss_all[keep]
            if miss.sum() == 0:
                break
            sub = prep.subset(keep)
            gate = find_gate(miss, sub, prep.complete)
            if gate is None:
                break
            # Only where the score test could not run on these rows anyway.
            if k == 0:
                if X_all is None:
                    X_all = build_design(prep, prep.complete, spline_df=0)
                X = X_all
            else:
                X = build_design(sub, prep.complete, spline_df=0)
            if not separates((~miss).astype(float), X):
                break
            rules.append(gate)
            idx = np.flatnonzero(keep)
            keep[idx] = ~np.isin(gate_values(sub, gate["column"]), gate["not_asked"])
        if not rules:
            continue
        asked[g] = keep
        rows.append(
            {
                "variable": g,
                "asked_when": " and ".join(asked_when_text(r) for r in rules),
                "not_asked": int((~keep).sum()),
                "missing_answers": int(miss_all[keep].sum()),
            }
        )
    skips = pd.DataFrame(rows, columns=SKIP_COLUMNS) if rows else empty_skips()
    return Gaps(asked=asked, skips=skips, recoded=list(prep.recoded))


def inspect_gaps(df: pd.DataFrame) -> Gaps:
    """The skip rules found for `df`, computed once and shared by mar(),
    mcar() and missr(). Columns are prepared as in mar()."""
    return find_skips(prepare_data(df))


# Per-column tests for gappy categories with 3 or more levels -----------------


def category_test(y: pd.Categorical, X: np.ndarray, Xm: np.ndarray, test) -> dict:
    """Score test of each category as a yes/no column (1 = this category).
    The p-value is the smallest one times the number of categories tested
    (Bonferroni), and the statistic is that category's z."""
    cat = y.remove_unused_categories()
    if len(cat.categories) > 20:
        return untestable("too many categories (more than 20)")
    codes = np.asarray(cat.codes)
    res = [
        test(np.where(codes < 0, np.nan, (codes == k).astype(float)), X, Xm)
        for k in range(len(cat.categories))
    ]
    p = np.array([r["p_value"] for r in res], dtype=float)
    if np.all(np.isnan(p)):
        return res[0]
    best = int(np.nanargmin(p))
    return {
        "statistic": res[best]["statistic"],
        "p_value": min(1.0, float(p[best]) * int(np.sum(~np.isnan(p)))),
        "note": None,
    }


@quiet_fp
def few_gaps_test(y, d: np.ndarray, prep: Prepared, cols: list, Xm: np.ndarray, test):
    """The score test with only the fully recorded columns most linked to the
    gaps, when there are too few missing values for all of them (the logistic
    model separates). Keeps one column per GAPS_PER_COVARIATE missing values,
    at least one. `d` is 1 where `y` is recorded. Returns (result, columns
    used), or None if this doesn't apply or doesn't help."""
    n_miss = int(np.sum(d == 0))
    k = max(1, n_miss // GAPS_PER_COVARIATE)
    if n_miss < 5 or k >= len(cols):
        return None
    dev0 = glm_binomial(np.ones((len(d), 1)), d)["deviance"]
    p = []
    for col in cols:
        X1 = build_design(prep, [col], spline_df=0)
        if X1.shape[1] < 2:
            p.append(math.nan)
            continue
        fit = glm_binomial(X1, d)
        p.append(pchisq_upper(max(dev0 - fit["deviance"], 0.0), fit["rank"] - 1))
    p = np.array(p, dtype=float)
    if np.all(np.isnan(p)):
        return None
    # Most linked first, skipping any column that would make the model
    # separate again (with few gaps, the column most linked to them often
    # has a category without any).
    order = [cols[i] for i in sorted(np.flatnonzero(~np.isnan(p)), key=lambda i: p[i])]
    top: list = []
    for col in order:
        if len(top) >= k:
            break
        if not separates(d, build_design(prep, [*top, col], spline_df=0)):
            top.append(col)
    if not top:
        return None
    res = test(y, build_design(prep, top, spline_df=0), Xm)
    if res["p_value"] is None or math.isnan(res["p_value"]):
        return None
    return res, top


# Assumptions, in plain words --------------------------------------------------


def fmt_count(x) -> str:
    """A count with thousands separated: 12,000."""
    return f"{int(x):,}"


def assumption_lines(
    skips: pd.DataFrame | None = None,
    recoded: list | None = None,
    categories: list | None = None,
    reduced: dict | None = None,
    left_out: list | None = None,
) -> list[str]:
    """Lines describing every assumption, for printing. Empty when missr
    assumed nothing beyond its usual tests."""

    def wrap(s, indent=2, exdent=4):
        return fmt.wrap(s, indent=" " * indent, exdent=" " * exdent)

    out: list[str] = []
    if skips is not None and len(skips):
        n = len(skips)
        out += wrap(
            f"- Questions not asked: {n} column{'s are' if n > 1 else ' is'} missing in "
            "every row where another, fully recorded column has certain values, as "
            "when a questionnaire skips questions that don't apply. missr took those "
            "gaps as questions not asked, not as missing answers, and tested each "
            "column only on the rows where it was asked:"
        )
        for w in dict.fromkeys(skips["asked_when"]):
            s = skips[skips["asked_when"] == w]
            out += wrap(
                f"asked only when {w} (not asked in {fmt_count(s['not_asked'].max())} "
                f"rows): {fmt.backtick(list(s['variable']))}",
                indent=4,
                exdent=6,
            )
        none = list(skips["variable"][skips["missing_answers"] == 0])
        if none:
            out += wrap(
                f"Every gap in {fmt.backtick(none)} is a question not asked, so "
                "nothing is missing there.",
                indent=4,
                exdent=6,
            )
    if recoded:
        out += wrap(
            f"- Ordered categories: {fmt.backtick_some(recoded, fmt.MAX_LISTED)} were "
            "tested as the numbers 1, 2, 3, ... in the order of their categories, as "
            "if the steps between categories were equal."
        )
    if categories:
        out += wrap(
            f"- Categories: {fmt.backtick_some(categories, fmt.MAX_LISTED)} have 3 or "
            "more categories with no order missr can use, so each category was "
            "tested as its own yes/no column."
        )
    if reduced:
        cols = list(reduced)
        used = "; ".join(f"{c}: {fmt.backtick(v)}" for c, v in reduced.items())
        out += wrap(
            f"- Fewer columns compared: for {fmt.backtick(cols)}, the fully recorded "
            "columns together predict almost exactly which rows have gaps, usually "
            "because there are too few gaps for that many columns (a model needs "
            f"about {GAPS_PER_COVARIATE} gaps per column). missr compared their gaps "
            "only with the columns most linked to them that don't do this: "
            f"{used}. If a column left out decides which values go missing, this "
            "check can mistake that for MNAR."
        )
    if left_out:
        if len(left_out) > fmt.MAX_LISTED:
            which = f"the {len(left_out)} columns with questions not asked"
        else:
            which = fmt.backtick(left_out)
        out += wrap(
            f"- Little's test left out {which}: it compares whole rows, so it can't "
            "leave out only the rows where a question was not asked."
        )
    return out


def assumptions_block(lines: list[str]) -> list[str]:
    if not lines:
        return []
    return ["", "What missr assumed about your data:", *lines]
