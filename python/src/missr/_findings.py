"""What missr found: the patterns in the gaps, in plain words.

Each finding says which mechanism the pattern points to and gives a possible
cause in terms of the columns. A port of R's findings.R: missr() computes
these lines from the data and the printed result shows them.
"""

from __future__ import annotations

import math
import warnings

import numpy as np

from . import _format as fmt
from ._checks import prepare_data
from ._likely import _fit, little_column, lr_test_p

# Categorical columns are compared against only up to this many levels.
MAX_LEVELS = 10
# Columns with gaps described one by one; the rest are summarised.
MAX_DETAILED = 3
# Missing values count as "probably high (low)" when, going by the column
# their gaps follow, they would average this many SDs above (below) the
# recorded ones.
MIN_SHIFT = 0.25


def findings_lines(df, mcar_res, mar_res, alpha: float, asked: dict | None = None) -> list[str]:
    """`asked`: for columns with questions not asked (see _gaps.py), the rows
    where they were asked; only those rows are looked at."""
    asked = asked or {}
    # The columns as they are (R's findings use the data, not the ordered
    # categories turned into numbers).
    prep = prepare_data(df, recode=False)
    gappy = [g for g in prep.gappy if _missing(prep.subset(asked.get(g)), g).any()]
    if not gappy:
        return []
    drivers = gap_drivers(prep, gappy, alpha, asked)
    pairs = missing_together(prep, gappy, asked)

    items: list[dict] = []
    followed = [g for g in gappy if drivers[g] is not None]
    for g in followed[:MAX_DETAILED]:
        items += driver_items(g, prep.subset(asked.get(g)), drivers[g], mar_res)
    if len(followed) > MAX_DETAILED:
        rest = followed[MAX_DETAILED:]
        items.append({"head": f"The gaps in {backtick_some(rest)} also follow other columns."})
    for g, h, same in pairs:
        items.append(together_item(g, h, same))
    in_pairs = {g for g, _, _ in pairs} | {h for _, h, _ in pairs}
    even = [g for g in gappy if g not in followed and g not in in_pairs]
    if even:
        items += even_items(even, df, prep, mcar_res, mar_res, alpha, asked)
    return format_items(items)


def format_items(items: list[dict]) -> list[str]:
    """Number the findings and indent their sub-points and tables."""
    out: list[str] = []
    for i, it in enumerate(items, start=1):
        num = f"{i}. "
        if i > 1:
            out.append("")
        out += fmt.wrap(num + it["head"], exdent=" " * len(num))
        out += it.get("table") or []
        for s in it.get("subs") or []:
            out += fmt.wrap("- " + s, indent="   ", exdent="     ")
        if it.get("after"):
            out += ["", *fmt.wrap(it["after"])]
    return out


backtick_some = fmt.backtick_some
and_list = fmt.and_list
or_list = fmt.or_list


def fmt_avg(x: float) -> str:
    """An average for a sentence: one decimal place, or 2 significant digits
    below 1 (R: formatC(x, format = "f", digits = 1, big.mark = ",") or
    formatC(signif(x, 2), format = "fg", digits = 2))."""
    x = float(x)
    if abs(x) >= 1:
        return f"{x:,.1f}"
    if x == 0:
        return "0"
    v = float(f"{x:.2g}")
    d = max(0, 1 - math.floor(math.log10(abs(v))))
    s = f"{v:.{d}f}"
    return s.rstrip("0").rstrip(".") if "." in s else s


# Groups of a categorical column ---------------------------------------------


def _labels(prep, col) -> np.ndarray:
    """A categorical column as an object array of level labels, None for gaps."""
    cat = prep.values[col]
    labels = []
    for v in np.asarray(cat, dtype=object):
        if v is None or (isinstance(v, float) and math.isnan(v)):
            labels.append(None)
        elif isinstance(v, (bool, np.bool_)):
            labels.append("TRUE" if v else "FALSE")
        else:
            labels.append(str(v))
    return np.array(labels, dtype=object)


def group_levels(prep, col) -> list:
    """Its levels in order (unused ones dropped), then None (its gaps) if any."""
    cat = prep.values[col]
    codes = np.asarray(cat.codes)
    levels = []
    for i, c in enumerate(cat.categories):
        if (codes == i).any():
            if isinstance(c, (bool, np.bool_)):
                levels.append("TRUE" if c else "FALSE")
            else:
                levels.append(str(c))
    if (codes < 0).any():
        levels.append(None)
    return levels


def in_group(labels: np.ndarray, level) -> np.ndarray:
    if level is None:
        return np.array([v is None for v in labels])
    return np.array([v == level for v in labels])


# Which column the gaps follow ------------------------------------------------


def gap_drivers(prep, gappy: list, alpha: float, asked: dict | None = None) -> dict:
    """The column each column's gaps follow most closely, if any.

    Every column is compared with every other: categorical ones (their gaps
    as a group of their own) by a G-test, numeric ones by a logistic
    regression on the rows where they are recorded. Bonferroni-adjusted
    across all comparisons.
    """
    asked = asked or {}
    res = {}
    for g in gappy:
        pg = prep.subset(asked.get(g))
        miss = _missing(pg, g)
        tests = []
        for cn in prep.columns:
            if cn == g:
                continue
            try:
                r = driver_test(miss, pg, cn)
            except Exception:  # noqa: BLE001 - mirrors R's tryCatch
                r = None
            if r is not None and not math.isnan(r["p"]):
                r["column"] = cn
                tests.append(r)
        res[g] = tests
    n_tests = sum(len(t) for t in res.values())
    out = {}
    for g in gappy:
        out[g] = None
        if res[g]:
            best = res[g][int(np.argmin([r["p"] for r in res[g]]))]
            if best["p"] * n_tests < alpha:
                out[g] = best
    return out


def _missing(prep, col) -> np.ndarray:
    v = prep.values[col]
    if prep.kinds[col] == "numeric":
        return np.isnan(v)
    if prep.kinds[col] == "categorical":
        return np.asarray(v.codes) < 0
    return np.array([x is None or (isinstance(x, float) and math.isnan(x)) for x in v])


def driver_test(miss: np.ndarray, prep, col):
    kind = prep.kinds[col]
    if kind == "categorical":
        labels = _labels(prep, col)
        lev = group_levels(prep, col)
        if len(lev) < 2 or sum(lv is not None for lv in lev) > MAX_LEVELS:
            return None
        n = np.array([in_group(labels, lv).sum() for lv in lev], dtype=float)
        m = np.array([miss[in_group(labels, lv)].sum() for lv in lev], dtype=float)
        rate = m.sum() / n.sum()
        if rate == 0 or rate == 1:
            return None
        obs = np.concatenate([m, n - m])
        expd = np.concatenate([n * rate, n * (1 - rate)])
        with np.errstate(divide="ignore", invalid="ignore"):
            terms = np.where(obs > 0, obs * np.log(obs / expd), 0.0)
        g2 = 2 * float(terms.sum())
        from ._stats import pchisq_upper

        return {
            "type": "cat",
            "p": pchisq_upper(g2, len(lev) - 1),
            "level": lev,
            "n": n,
            "missing": m,
        }
    if kind != "numeric":
        return None
    x = prep.values[col]
    keep = ~np.isnan(x)
    d = miss[keep].astype(float)
    if keep.sum() < 10 or len(np.unique(d)) < 2 or np.std(x[keep], ddof=1) == 0:
        return None
    v = (x[keep] - x[keep].mean()) / np.std(x[keep], ddof=1)
    null = _fit(np.ones((len(d), 1)), d)
    full = _fit(np.column_stack([np.ones(len(d)), v]), d)
    return {
        "type": "num",
        "p": lr_test_p(null, full),
        "m1": float(x[keep & miss].mean()),
        "m0": float(x[keep & ~miss].mean()),
    }


def fmt_group(col, level) -> str:
    return f"`{col}` is missing" if level is None else f'`{col}` is "{level}"'


# The MNAR check -------------------------------------------------------------


def mnar_status(g, mar_res, what: str = "this") -> str:
    """Where the MNAR check stands for column g, as a sentence. `what` names
    what was checked: "this" after a sentence about MNAR, or "MNAR"."""
    t = mar_res.tests[mar_res.tests["variable"] == g]
    conc = list(t["conclusion"])
    if "Evidence of MNAR" in conc:
        return "missr's instrument check confirms MNAR."
    if "MNAR ruled out" in conc:
        return "But missr's instrument check ruled MNAR out."
    if "MNAR or MAR" in conc:
        return f"missr's check found hints of {what}, but not enough to be sure."
    if "No evidence of MNAR" in conc:
        return (
            f"missr's check found no sign of {what}, but isn't strong enough here "
            "to rule it out."
        )
    notes = [n for n, c in zip(t["note"], t["conclusion"]) if c == "Not testable"]
    lead = "missr can't check which:" if what == "this" else "missr can't check for MNAR:"
    return f"{lead} {plain_note(notes[0] if notes else None)}"


def mnar_settled(g, mar_res) -> bool:
    t = mar_res.tests[mar_res.tests["variable"] == g]
    return bool(t["conclusion"].isin(["Evidence of MNAR", "MNAR ruled out"]).any())


def plain_note(note) -> str:
    if fmt.is_missing(note):
        return "the check could not be run on this data."
    notes = {
        "no fully recorded columns to compare against": (
            "every column has gaps, and the check needs columns without gaps to "
            "predict the missing values from."
        ),
        "the fully recorded columns separate missing from recorded rows (almost) perfectly": (
            "the other columns predict almost exactly which rows have gaps, so "
            "there are no similar rows with and without gaps to compare."
        ),
        "the score test has no information here (it needs fully recorded numeric "
        "columns that predict this column)": (
            "the check predicts the missing values from the columns without gaps, "
            "and those columns don't predict these values."
        ),
        "fewer than 5 missing values": "there are fewer than 5 missing values.",
        "too few recorded values": "there are too few recorded values.",
        "the recorded values are all the same": "the recorded values are all the same.",
        "the score test needs a numeric column": "the check only works on numbers.",
    }
    return notes.get(note, note + ".")


# Findings for a column whose gaps follow another column ---------------------


def driver_items(g, prep, drv, mar_res) -> list[dict]:
    gb, cb = f"`{g}`", f"`{drv['column']}`"
    if drv["type"] == "cat":
        lev, n, m = drv["level"], drv["n"], drv["missing"]
        rate = m / n
        rec = [i for i, lv in enumerate(lev) if lv is not None]
        top = lev[rec[int(np.argmax(rate[rec]))]] if rec else None
        hit = m > 0
        table = None
        if hit.sum() == 1:
            j = int(np.flatnonzero(hit)[0])
            only = lev[j]
            where = f"{cb} is also missing" if only is None else f'{cb} is "{only}"'
            head = (
                f"{gb} is missing only where {where} ({int(m[j])} of {int(n[j])} rows), "
                f"and never otherwise (0 of {int(n[~hit].sum())} rows)."
            )
            not_mcar = "So it isn't MCAR: pure chance would spread the gaps over all rows."
            if only is None:
                top = None
        else:
            head = f"Whether {gb} is missing depends strongly on {cb}:"
            labels = [fmt_group(drv["column"], lv) + ":" for lv in lev]
            ms = [str(int(a)) for a in m]
            ns = [str(int(b)) for b in n]
            lw = max(len(s) for s in labels)
            mw = max(len(s) for s in ms)
            nw = max(len(s) for s in ns)
            table = [
                f"     {lab.ljust(lw)}  {a.rjust(mw)} of {b.ljust(nw)} missing "
                f"({fmt.fmt_pct(r)[0]})"
                for lab, a, b, r in zip(labels, ms, ns, rate)
            ]
            not_mcar = "So it isn't MCAR: pure chance would give similar rates in each group."
        if top is None:
            mar_cause = (
                f"It fits MAR: whatever stops {cb} being recorded may stop {gb} too, "
                "whatever its value."
            )
            cause = f"whatever stops {cb} being recorded"
            direction = None
        else:
            mar_cause = (
                f'It fits MAR: something about rows where {cb} is "{top}" may stop '
                f"{gb} being recorded, whatever its value."
            )
            cause = f'something about rows where {cb} is "{top}"'
            direction = cat_direction(g, prep, drv["column"], top)
    else:
        up = drv["m1"] > drv["m0"]
        hl = "higher" if up else "lower"
        head = (
            f"{gb} is missing more often where {cb} is {hl} ({cb} averages "
            f"{fmt_avg(drv['m1'])} where {gb} is missing, against {fmt_avg(drv['m0'])} "
            "where it was recorded)."
        )
        table = None
        not_mcar = f"So it isn't MCAR: pure chance wouldn't make the gaps follow {cb}."
        mar_cause = (
            f"It fits MAR: something linked to {hl} {cb} may stop {gb} being "
            "recorded, whatever its value."
        )
        cause = f"{hl} {cb}"
        direction = num_direction(g, prep, drv["column"])

    t = mar_res.tests
    if ((t["variable"] == g) & (t["conclusion"] == "Evidence of MNAR")).any():
        mar_cause = mar_cause.replace("It fits MAR:", "On its own, this would fit MAR:", 1)
    first = {"head": head, "table": table, "subs": [not_mcar, mar_cause]}
    if direction is None:
        first["subs"].append(
            f"It could still be MNAR, if the values of {gb} themselves decide what "
            f"goes missing. {mnar_status(g, mar_res)}"
        )
        return [first]
    hl = "high" if direction["up"] else "low"
    second = {
        "head": direction["text"],
        "subs": [
            f"That fits MNAR as well: {hl} values of {gb} themselves may be what "
            "goes unrecorded.",
            mnar_status(g, mar_res),
        ],
    }
    if not mnar_settled(g, mar_res):
        second["after"] = (
            f"Which is right depends on why {gb} is missing: because of {cause} "
            f"(MAR), or because the values were {hl} (MNAR). How the data were "
            "collected usually settles this."
        )
    return [first, second]


def cat_direction(g, prep, col, top):
    """Does the group whose gaps stand out also have high or low values of g?

    Each missing value is guessed as its group's recorded average.
    """
    if prep.kinds[g] != "numeric":
        return None
    y = prep.values[g]
    rec = ~np.isnan(y)
    labels = _labels(prep, col)
    lev = [lv for lv in group_levels(prep, col) if lv is not None]
    means = {}
    for lv in lev:
        sel = rec & in_group(labels, lv)
        means[lv] = float(y[sel].mean()) if sel.any() else math.nan
    if math.isnan(means[top]):
        return None
    guess = [means.get(lab, math.nan) for lab in labels[~rec] if lab is not None]
    guess = [v for v in guess if not math.isnan(v)]
    m0 = float(y[rec].mean())
    s = float(np.std(y[rec], ddof=1)) if rec.sum() > 1 else math.nan
    if not guess or not math.isfinite(s) or s == 0:
        return None
    m1 = float(np.mean(guess))
    up = m1 > m0
    if abs(m1 - m0) < MIN_SHIFT * s or (means[top] > m0) != up:
        return None
    ok = {k: v for k, v in means.items() if not math.isnan(v)}
    others = [k for k in ok if k != top]
    others = sorted(others, key=lambda k: -ok[k] if up else ok[k])[:3]
    extreme = max(ok.values()) if up else min(ok.values())
    if len(ok) >= 3 and means[top] == extreme:
        word = "the highest" if up else "the lowest"
    else:
        word = "higher" if up else "lower"
    against = and_list([f'{fmt_avg(ok[k])} for "{k}"' for k in others])
    text = (
        f'Rows where `{col}` is "{top}" also have {word} recorded `{g}` (average '
        f"{fmt_avg(means[top])}, against {against}). So the missing values of `{g}` "
        f"were probably {'high' if up else 'low'} too."
    )
    return {"text": text, "up": up}


def num_direction(g, prep, col):
    """Does a numeric column the gaps follow also predict the values of g?"""
    if prep.kinds[g] != "numeric":
        return None
    y, x = prep.values[g], prep.values[col]
    both = ~np.isnan(y) & ~np.isnan(x)
    guess_rows = np.isnan(y) & ~np.isnan(x)
    if both.sum() < 10 or not guess_rows.any():
        return None
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        r = float(np.corrcoef(x[both], y[both])[0, 1])
    if not math.isfinite(r) or abs(r) < 0.1:
        return None
    X = np.column_stack([np.ones(both.sum()), x[both]])
    b = np.linalg.lstsq(X, y[both], rcond=None)[0]
    m1 = float(np.mean(b[0] + b[1] * x[guess_rows]))
    m0 = float(np.nanmean(y))
    s = float(np.std(y[~np.isnan(y)], ddof=1))
    if not math.isfinite(s) or s == 0 or abs(m1 - m0) < MIN_SHIFT * s:
        return None
    up = m1 > m0
    text = (
        f"`{col}` also predicts `{g}`: where `{col}` is higher, `{g}` tends to be "
        f"{'higher' if r > 0 else 'lower'}. So the missing values of `{g}` were "
        f"probably {'high' if up else 'low'} (about {fmt_avg(m1)} on average, going "
        f"by `{col}`, against {fmt_avg(m0)} for the recorded ones)."
    )
    return {"text": text, "up": up}


# Columns missing together ----------------------------------------------------


def missing_together(prep, gappy: list, asked: dict | None = None) -> list[tuple]:
    """Pairs (g, h, same) where g is missing wherever h is (same: and nowhere
    else). At most 3."""
    asked = asked or {}
    everywhere = np.ones(prep.n, dtype=bool)
    out = []
    for hh in gappy:
        for gg in gappy:
            if gg == hh:
                continue
            # Only rows where both questions were asked.
            rows = asked.get(hh, everywhere) & asked.get(gg, everywhere)
            mh, mg = _missing(prep, hh)[rows], _missing(prep, gg)[rows]
            if mh.sum() < 5 or not mg[mh].all():
                continue
            same = bool((mh == mg).all())
            if same and gappy.index(gg) < gappy.index(hh):
                continue
            out.append((gg, hh, same))
    return out[:3]


def together_item(g, h, same: bool) -> dict:
    head = (
        f"`{g}` and `{h}` are always missing together."
        if same
        else f"Where `{h}` is missing, `{g}` always is too."
    )
    return {
        "head": head,
        "subs": [
            "Some rows lost both values at once, which suggests one cause behind "
            "both gaps (for example, a whole section of a form left blank). The data "
            "can't show whether that cause was the values themselves (MNAR)."
        ],
    }


# Columns whose gaps follow no other column ----------------------------------


def even_items(even: list, df, prep, mcar_res, mar_res, alpha: float, asked: dict | None = None) -> list[dict]:
    """Each is checked with Little's test on that column and the fully
    recorded numeric columns (the whole data's test when there are none)."""
    asked = asked or {}
    prep_tested = prepare_data(df)
    col_p = {}
    for v in even:
        pv = prep_tested.subset(asked.get(v))
        y = pv.values[v]
        if pv.kinds[v] == "categorical":
            # R's mcar() encodes a factor as its integer codes.
            codes = np.asarray(y.codes)
            y = np.where(codes < 0, np.nan, codes + 1.0)
        try:
            p = little_column(y, pv)
        except Exception:  # noqa: BLE001 - mirrors R's tryCatch
            p = math.nan
        col_p[v] = mcar_res.p_value if math.isnan(p) else p

    # One line per MNAR status. When the columns differ, each line says which
    # columns it is about.
    def status(cols):
        s = {v: mnar_status(v, mar_res, "MNAR") for v in cols}
        u = list(dict.fromkeys(s.values()))
        if len(u) <= 1:
            return u
        out = []
        for x in u:
            x = x[4:] if x.startswith("But ") else x
            which = [v for v in cols if s[v] in (x, "But " + x)]
            out.append(f"For {backtick_some(which)}: {x}")
        return out

    items = []
    differ = [v for v in even if not math.isnan(col_p[v]) and col_p[v] < alpha]
    if differ:
        items.append(
            {
                "head": (
                    f"The gaps in {backtick_some(differ)} don't clearly follow any one "
                    "column, but rows with a gap still differ from complete rows in "
                    "their other values."
                ),
                "subs": [
                    "So it isn't MCAR: pure chance wouldn't make those rows differ.",
                    "Several columns together (MAR) or the missing values themselves "
                    "(MNAR) could decide what goes missing.",
                    *status(differ),
                ],
            }
        )
    even = [v for v in even if v not in differ]
    if not even:
        return items
    all_gappy = len(even) == len(prep.gappy)
    which = "The gaps" if all_gappy and len(even) > 1 else f"The gaps in {backtick_some(even)}"
    others = [c for c in prep.columns if c not in even]
    if len(even) == 1 and 1 <= len(others) <= 3:
        compared = or_list([f"`{c}`" for c in others])
    else:
        compared = "any of the other columns"
    fracs = [float(_missing(prep.subset(asked.get(v)), v).mean()) for v in even]
    lo, hi = fmt.fmt_pct(min(fracs))[0], fmt.fmt_pct(max(fracs))[0]
    if len(even) == 1:
        share = f"About {lo} of its values are missing"
    elif lo == hi:
        share = f"About {lo} of each column is missing"
    else:
        share = f"Between {lo} and {hi} of each column is missing"
    p = mcar_res.p_value
    weak = math.isnan(p) or math.isnan(mcar_res.power) or mcar_res.power < fmt.ENOUGH_POWER
    return items + [
        {
            "head": (
                f"{which} are spread evenly. {share}, and rows with a gap look like "
                "complete rows, with similar values in the other columns."
            ),
            "subs": [
                "That fits MCAR. It's what pure chance looks like: for example, a "
                "recording failing now and then for reasons unrelated to the values."
                + (" But with this few rows, a pattern could be missed." if weak else ""),
                f"No sign of MAR: the gaps don't follow {compared}. If gaps were more "
                "common for some values of another column, that would point to MAR.",
            ],
        },
        {
            "head": (
                "missr can't rule out MNAR"
                + ("" if all_gappy else f" for {backtick_some(even)}")
                + ". If values went missing because they were extreme (say, too high "
                "to measure), the gaps could still look evenly spread."
            ),
            "subs": status(even),
        },
    ]
