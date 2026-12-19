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


# Longest list of columns printed in full in a sentence, and most per-column
# reasons or lines shown; beyond that, "... and 12 more columns". Data with a
# handful of columns with gaps are never shortened.
MAX_LISTED = 8
MAX_REASONS = 3
MAX_LINES = 10


def backtick_some(x: list, n: int = 3) -> str:
    """Up to n columns in backticks, then "and k more columns"."""
    x = list(x)
    if len(x) > n + 1:
        return ", ".join(f"`{v}`" for v in x[:n]) + f" and {len(x) - n} more columns"
    return backtick(x)


def and_list(x: list) -> str:
    x = list(x)
    if len(x) <= 1:
        return "".join(x)
    return ", ".join(x[:-1]) + " and " + x[-1]


def or_list(x: list) -> str:
    x = list(x)
    if len(x) <= 1:
        return "".join(x)
    return ", ".join(x[:-1]) + " or " + x[-1]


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


# Power a test needs before missr treats "found nothing" as an answer.
ENOUGH_POWER = 0.8

# Notes on score-test rejections that are not an answer. The verdict reads
# them back to say why (see mnar_or_mar_reasons()).
NOTE_BENDS = "whether values are missing bends with the fully recorded columns"
NOTE_LOW_POWER = "too little data or too weak an instrument to rule out MNAR"
NOTE_SEPARATES = (
    "the fully recorded columns separate missing from recorded rows (almost) perfectly"
)
NOTE_NOT_ASKED = "every gap is a question not asked, so no answers are missing"
NOTE_DISAGREE = "the instrument test ruled out MNAR, so the two tests disagree"
NOTE_UNCONFIRMED = (
    "the score test alone often raises false alarms; an instrument test can confirm it"
)

INSTRUMENT_EXPLAINER = (
    "An instrument is a fully recorded column that is linked to the column "
    "with gaps but doesn't itself affect whether values go missing. For "
    "example, last year's staff count is an instrument for this year's."
)


def fmt_pct(x) -> list[str]:
    """R's paste0(round(100 * x), "%"), with "-" for missing."""
    return [
        "-" if is_missing(v) or math.isnan(v) else f"{int(round(100 * float(v)))}%"
        for v in np.atleast_1d(x)
    ]


def fmt_p_eq_vec(p) -> list[str]:
    """ "p = 0.03" or "p < 0.001" for each value, formatted together."""
    return ["p < " + f[1:] if f.startswith("<") else "p = " + f for f in fmt_p(p)]


# Verdicts ---------------------------------------------------------------------


def mcar_verdict(p_value: float, power: float, alpha: float) -> str:
    if math.isnan(p_value):
        return "Could not test: Little's test statistic could not be computed."
    if p_value < alpha:
        return (
            "Not MCAR: the recorded values differ between rows with and without "
            "missing values."
        )
    if math.isnan(power) or power < ENOUGH_POWER:
        return (
            "Not enough data to tell. Little's test found no difference between "
            "rows with and without missing values, but with this few rows it would "
            "likely miss one. More rows would help."
        )
    return (
        "The gaps look random (MCAR), but this isn't certain. Little's test "
        "found no difference between rows with and without missing values. "
        "It only compares averages, so it misses values going missing at both "
        "extremes (very high and very low). To check for that, run missr() "
        "with an instrument."
    )


def untested_variables(tests) -> list:
    seen = []
    for v, c in zip(tests["variable"], tests["conclusion"]):
        if c == "Not testable" and v not in seen:
            seen.append(v)
    return seen


def mnar_or_mar_reasons(driven_by: list, tests) -> str:
    """Why a "MNAR or MAR" result is not an answer, one sentence per reason."""

    def cols(prefix):
        return [
            v
            for v, t, c, note in zip(tests["variable"], tests["test"], tests["conclusion"], tests["note"])
            if t == "score"
            and c == "MNAR or MAR"
            and v in driven_by
            and not is_missing(note)
            and note.startswith(prefix)
        ]

    bends, disagree, unconfirmed = cols(NOTE_BENDS), cols(NOTE_DISAGREE), cols(NOTE_UNCONFIRMED)
    out = []
    if unconfirmed:
        out.append(
            f"The score test found signs of MNAR in {backtick(unconfirmed)}, but on "
            "its own it often raises false alarms."
        )
    if bends:
        out.append(
            f"The gaps in {backtick(bends)} follow the recorded columns in a curved "
            "way, which the score test can't tell apart from MNAR."
        )
    if disagree:
        out.append(
            f"For {backtick(disagree)}, the score test found MNAR but the instrument "
            "test ruled it out."
        )
    return " ".join(out)


def mar_verdict(result: str, driven_by: list, tests) -> str:
    if result == "evidence_of_mnar":
        return (
            f"MNAR in {backtick(driven_by)} (confident): whether a value is missing "
            "depends on the missing value itself."
        )
    if result == "mnar_ruled_out":
        return (
            "Not MNAR (confident): the instrument test had enough data to find MNAR "
            "and found none. The gaps depend only on recorded values (MAR) or on "
            "nothing at all (MCAR; see mcar())."
        )
    if result == "mnar_or_mar":
        return "Can't tell whether the data are MAR or MNAR. " + mnar_or_mar_reasons(
            driven_by, tests
        )
    if result == "no_evidence_of_mnar":
        return (
            "Can't tell whether the data are MAR or MNAR. The MNAR check found "
            "nothing, but it isn't strong enough here to rule MNAR out."
        )
    return "Can't tell whether the data are MAR or MNAR: no column could be tested for MNAR."


# Printing ---------------------------------------------------------------------


def next_steps(res, fn: str = "mar", untested: bool = True) -> list[str]:
    """What would let missr give a confident answer about MNAR, as lines.

    Three cases per column: no instrument (an instrument would help), an
    instrument with too little power (more rows or a closer instrument would
    help), or not testable (nothing in this data would help; say why).
    """
    if res.result in ("evidence_of_mnar", "mnar_ruled_out"):
        return []
    tests = res.tests
    score = tests[tests["test"] == "score"]
    inst = tests[tests["test"] == "instrument"]
    ruled_out = list(inst["variable"][inst["conclusion"] == "MNAR ruled out"])
    testable = list(score["variable"][score["p_value"].notna()])
    needs_instrument = [
        v
        for v, i, p in zip(score["variable"], score["instrument"], score["p_value"])
        if is_missing(i) and not math.isnan(p) and v not in ruled_out
    ]
    weak = [
        v
        for v, note in zip(inst["variable"], inst["note"])
        if not is_missing(note) and note.startswith(NOTE_LOW_POWER)
    ]
    show_untested = untested
    untested = []
    for v, c in zip(tests["variable"], tests["conclusion"]):
        if c == "Not testable" and v not in testable and v not in ruled_out and v not in untested:
            untested.append(v)

    out = []
    # Columns the verdict is about come first.
    driven = list(res.driven_by)
    needs_instrument = [v for v in driven if v in needs_instrument] + [
        v for v in needs_instrument if v not in driven
    ]
    if needs_instrument:
        cand = res.candidates[res.candidates["variable"].isin(needs_instrument)]
        order = {v: k for k, v in enumerate(needs_instrument)}
        cand = cand.iloc[
            sorted(range(len(cand)), key=lambda k: order[cand["variable"].iloc[k]])
        ]
        cand = cand.drop_duplicates("variable")
        no_cand = [v for v in needs_instrument if v not in set(cand["variable"])]
        out += wrap(
            f"- An instrument for {backtick_some(needs_instrument, MAX_LISTED)}. "
            f"{INSTRUMENT_EXPLAINER}",
            exdent="  ",
        )
        if len(cand) > 0:
            v, c = cand["variable"].iloc[0], cand["candidate"].iloc[0]
            out.append(f"  Try: {fn}(data, instrument={{{py_literal(v)}: {py_literal(c)}}})")
            out += wrap(
                f"Only if `{c}` doesn't itself affect whether `{v}` is missing.",
                indent="  ",
                exdent="  ",
            )
        if no_cand:
            if len(no_cand) == len(needs_instrument) and len(no_cand) > MAX_LISTED:
                which = "any of them"
            else:
                which = backtick_some(no_cand, MAX_LISTED)
            out += wrap(
                f"No candidate in your data for {which}: consider adding one.",
                indent="  ",
                exdent="  ",
            )
    if weak:
        out += wrap(
            f"- More rows, or an instrument more closely linked to "
            f"{backtick_some(weak, MAX_LISTED)}. "
            "The instrument test found no sign of MNAR, but had too little data to "
            "rule it out.",
            exdent="  ",
        )
    if out:
        out = ["", "What would help:", *out]
    if not show_untested:
        return out
    if untested:
        out += ["", "Can't be tested for MNAR:"]
        seen = []
        for v, c, note in zip(tests["variable"], tests["conclusion"], tests["note"]):
            if v in untested and c == "Not testable" and v not in [s for s, _ in seen]:
                seen.append((v, note))
        for v, note in seen[:MAX_LINES]:
            out += wrap(f"`{v}`: {note}", indent="  ", exdent="    ")
        if len(seen) > MAX_LINES:
            out.append(f"  ... and {len(seen) - MAX_LINES} more (see `tests`)")
    return out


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
            "power": fmt_pct(tests["power"].to_numpy(dtype=float)),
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
    link = res.link[res.link["p_value"].notna()]
    if len(link) > 0:
        lines += ["", "Do the gaps follow a recorded column? (Holm-adjusted p)"]
        lines += [
            f"  {v}: {p}"
            for v, p in zip(link["variable"], fmt_p_eq_vec(link["p_adjusted"].to_numpy(dtype=float)))
        ]
    lines += [
        "",
        "Power: the instrument test's chance of finding MNAR where the odds of",
        "a value going missing double for each standard deviation of the value",
        "(rising with the value or at both extremes). MNAR is ruled out only when",
        f"the test finds nothing and power is at least {100 * ENOUGH_POWER:g}%.",
    ]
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
        f"  power:              {fmt_pct(res.power)[0]} (chance of finding a half-SD "
        f"difference; needs {100 * ENOUGH_POWER:g}%)",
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
