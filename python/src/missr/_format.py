"""Verdicts and text formatting shared by the result classes."""

from __future__ import annotations

import json
import math
import textwrap

import numpy as np


def wrap(text: str, width: int = 76, indent: str = "", exdent: str = "") -> list[str]:
    """Wrap like R's strwrap(): every line is shorter than `width`."""
    return textwrap.wrap(
        text,
        width=width - 1,
        initial_indent=indent,
        subsequent_indent=exdent,
        break_long_words=False,
        break_on_hyphens=False,
    )


def backtick(items) -> str:
    items = [f"`{x}`" for x in items]
    if len(items) <= 1:
        return "".join(items)
    return ", ".join(items[:-1]) + " and " + items[-1]


def is_missing(x) -> bool:
    return x is None or (isinstance(x, float) and math.isnan(x))


def _sig_decimals(v: float, digits: int) -> int:
    """Decimals R's format(v, digits) needs to show `v` to `digits` sig. digits."""
    if v == 0:
        return 0
    mant, exp = f"{abs(v):.{digits - 1}e}".split("e")
    sig = len(mant.replace(".", "").rstrip("0")) or 1
    return max(0, sig - 1 - int(exp))


def _format_fixed(values, digits: int) -> list[str]:
    """R's format() of a numeric vector: one shared number of decimals."""
    decimals = max((_sig_decimals(v, digits) for v in values), default=0)
    return [f"{v:.{decimals}f}" for v in values]


def fmt_p(p) -> list[str]:
    """R's format.pval(p, digits = 2, eps = 0.001), with "-" for missing."""
    p = [float("nan") if is_missing(x) else float(x) for x in np.atleast_1d(p)]
    out = ["-"] * len(p)
    ok = [i for i, x in enumerate(p) if not math.isnan(x) and x >= 0.001]
    for i, s in zip(ok, _format_fixed([p[i] for i in ok], 2)):
        out[i] = s
    for i, x in enumerate(p):
        if not math.isnan(x) and x < 0.001:
            out[i] = "<0.001"
    return out


def fmt_p_eq(p: float) -> str:
    """ "p = 0.03" or "p < 0.001"."""
    f = fmt_p(p)[0]
    return "p < " + f[1:] if f.startswith("<") else "p = " + f


def fmt_num(x) -> list[str]:
    return ["-" if is_missing(v) or math.isnan(v) else f"{v:.2f}" for v in np.atleast_1d(x)]


def fmt_alpha(alpha: float) -> str:
    return f"{alpha:g}"


def py_literal(x) -> str:
    return json.dumps(x) if isinstance(x, str) else repr(x)


# Verdicts ---------------------------------------------------------------------


def mcar_verdict(p_value: float, alpha: float) -> str:
    if math.isnan(p_value):
        return "Could not test: Little's test statistic could not be computed."
    if p_value < alpha:
        return (
            "Evidence the data are not MCAR: the recorded values differ "
            "between rows with and without missing values."
        )
    return "No evidence against MCAR (this does not prove MCAR)."


def untested_variables(tests) -> list:
    seen = []
    for v, c in zip(tests["variable"], tests["conclusion"]):
        if c == "Not testable" and v not in seen:
            seen.append(v)
    return seen


def mar_verdict(result: str, driven_by: list, tests) -> str:
    if result == "evidence_of_mnar":
        return (
            f"Evidence of MNAR in {backtick(driven_by)}: whether a value is "
            "missing appears to depend on the missing value itself."
        )
    if result == "mnar_or_mar":
        return (
            f"MNAR or MAR in {backtick(driven_by)}: whether a value is missing "
            "depends either on the missing value itself (MNAR) or on the fully "
            "recorded columns in a way the score test cannot model (MAR). An "
            "instrument can tell them apart."
        )
    if result == "no_evidence_of_mnar":
        untested = untested_variables(tests)
        out = "No evidence of MNAR: the data are consistent with MAR (this does not prove MAR)."
        if untested:
            out += f" Could not test {backtick(untested)}."
        return out
    notes = []
    for note in tests["note"]:
        if not is_missing(note) and note not in notes:
            notes.append(note)
    return "Could not test: " + "; ".join(notes) + "."


# Printing ---------------------------------------------------------------------


def instrument_advice(res, fn: str = "mar") -> list[str]:
    """A short tip on instruments, shown when it would help.

    Shown when no MNAR was found without an instrument (the check is weak
    alone), or to confirm a finding when a candidate exists.
    """
    tests = res.tests
    score = tests[tests["test"] == "score"]
    lacking = [
        v
        for v, inst, p in zip(score["variable"], score["instrument"], score["p_value"])
        if is_missing(inst) and not math.isnan(p)
    ]
    cand = res.candidates[res.candidates["variable"].isin(lacking)]
    cand = cand.drop_duplicates("variable")
    try_line = []
    if len(cand) > 0:
        v, c = cand["variable"].iloc[0], cand["candidate"].iloc[0]
        try_line = [f"  Try: {fn}(data, instrument={{{py_literal(v)}: {py_literal(c)}}})"]

    if res.result == "no_evidence_of_mnar" and lacking:
        no_cand = [v for v in lacking if v not in set(cand["variable"])]
        lines = [""]
        lines += wrap(
            "Tip: this check is much more reliable with an instrument: a fully "
            "recorded column linked to the column with gaps that doesn't affect "
            "whether it is missing (e.g. the same measurement from last year).",
            exdent="  ",
        )
        lines += try_line
        if no_cand:
            lines += wrap(
                f"No candidate for {backtick(no_cand)}: consider adding one to your data.",
                indent="  ",
                exdent="  ",
            )
        return lines
    # Suggest an instrument for a column the verdict is about.
    cand_driven = cand[cand["variable"].isin(res.driven_by)]
    try_driven = []
    if len(cand_driven) > 0:
        v, c = cand_driven["variable"].iloc[0], cand_driven["candidate"].iloc[0]
        try_driven = [f"  Try: {fn}(data, instrument={{{py_literal(v)}: {py_literal(c)}}})"]
    if res.result == "evidence_of_mnar" and try_driven:
        return ["", "Tip: to confirm with a second test, name an instrument.", *try_driven]
    if res.result == "mnar_or_mar" and any(v in lacking for v in res.driven_by):
        no_cand = [
            v for v in res.driven_by if v in lacking and v not in set(cand_driven["variable"])
        ]
        lines = [""]
        lines += wrap(
            "Tip: an instrument can tell these apart: a fully recorded column "
            "linked to the column with gaps that doesn't affect whether it is "
            "missing (e.g. the same measurement from last year).",
            exdent="  ",
        )
        if try_driven:
            lines += try_driven
            lines += wrap(
                f"Only if `{c}` does not itself affect whether `{v}` is missing.",
                indent="  ",
                exdent="  ",
            )
        if no_cand:
            lines += wrap(
                f"No candidate for {backtick(no_cand)}: consider adding one to your data.",
                indent="  ",
                exdent="  ",
            )
        return lines
    return []


def table_lines(columns: dict) -> list[str]:
    """A left-aligned text table from {header: [cells]}."""
    widths = {h: max([len(h), *(len(c) for c in cells)]) for h, cells in columns.items()}
    heads = list(columns)
    n = len(next(iter(columns.values()))) if columns else 0
    lines = [" " + " ".join(h.ljust(widths[h]) for h in heads).rstrip()]
    for i in range(n):
        lines.append(" " + " ".join(columns[h][i].ljust(widths[h]) for h in heads).rstrip())
    return lines


def mar_details(res) -> list[str]:
    tests = res.tests
    n_tests = int(tests["p_value"].notna().sum())
    lines = wrap(
        "Null hypothesis: the data are MAR. One test per column with gaps "
        "(plus instrument tests if given)."
    )
    lines.append(
        f"P-values are Holm-adjusted across {n_tests} test{'' if n_tests == 1 else 's'}; "
        f"alpha = {fmt_alpha(res.alpha)}."
    )
    lines.append("")
    test_labels = [
        t if is_missing(i) else f"{t} ({i})" for t, i in zip(tests["test"], tests["instrument"])
    ]
    lines += table_lines(
        {
            "variable": [str(v) for v in tests["variable"]],
            "test": test_labels,
            "statistic": fmt_num(tests["statistic"].to_numpy(dtype=float)),
            "p_value": fmt_p(tests["p_value"].to_numpy(dtype=float)),
            "p_adjusted": fmt_p(tests["p_adjusted"].to_numpy(dtype=float)),
            "conclusion": list(tests["conclusion"]),
        }
    )
    notes = [
        (v, t, note)
        for v, t, note in zip(tests["variable"], tests["test"], tests["note"])
        if not is_missing(note)
    ]
    if notes:
        lines += ["", "Notes:"]
        lines += [f"  {v} ({t}): {note}" for v, t, note in notes]
    lines += ["", "Assumptions:"]
    lines += wrap(
        "- Score test: the chance a value is missing follows a logistic model in "
        "the fully recorded columns and the value itself, and the column's "
        "average is a smooth function of the fully recorded columns. It has "
        "little power if those columns do not predict the column. A rejection "
        "can also mean these working models are wrong.",
        indent="  ",
        exdent="    ",
        width=72,
    )
    lines += wrap(
        "- Instrument test: the instrument affects missingness only through the "
        "column with gaps.",
        indent="  ",
        exdent="    ",
        width=72,
    )
    return lines


def mcar_details(res) -> list[str]:
    lines = [
        "Little's MCAR test. Null hypothesis: the data are MCAR.",
        f"  statistic (d^2):    {fmt_num(res.statistic)[0]}",
        f"  degrees of freedom: {'NA' if res.degrees_freedom is None else res.degrees_freedom}",
        f"  p-value:            {fmt_p(res.p_value)[0]} (alpha = {fmt_alpha(res.alpha)})",
        f"  missing patterns:   {'NA' if res.missing_patterns is None else res.missing_patterns}",
        "",
        "Assumptions:",
    ]
    lines += wrap(
        "- The columns are roughly multivariate normal. The test compares the "
        "averages of recorded values across missing-data patterns, so it can "
        "miss departures from MCAR that do not shift those averages.",
        indent="  ",
        exdent="    ",
        width=72,
    )
    return lines


VERBOSE_HINT = "For the statistics behind this, use verbose=True."
