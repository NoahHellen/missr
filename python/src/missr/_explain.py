"""The default print-out of a missr() result, in plain words.

For readers who may not know what MCAR, MAR and MNAR mean. A port of R's
explain.R; ``summary(verbose=True)`` shows the tests and numbers instead.
"""

from __future__ import annotations

from . import _format as fmt
from ._gaps import assumptions_block

GLOSSARY = [
    "Values can go missing in three ways:",
    "  MCAR  Missing completely at random: pure chance decides which values",
    "        are lost, like a coin toss.",
    "  MAR   Missing at random (despite the name, not pure chance): the gaps",
    "        depend on other columns you recorded. For example, older people",
    "        skip a question more often.",
    "  MNAR  Missing not at random: the gaps depend on the missing values",
    "        themselves. For example, people with high incomes don't report",
    "        their income.",
]


def plain_lines(res, state: str) -> list[str]:
    lines = [*GLOSSARY, "", *fmt.wrap(plain_answer(state, res))]
    lines += plain_guess(res)
    lines += list(res.story)
    lines += assumptions_block(res.assumptions)
    lines += ["", "What missr found:", ""]
    lines += res.findings if res.findings else ["Nothing to describe."]
    lines += ["", "What this means for you:", *fmt.wrap(plain_advice(state), indent="  ", exdent="  ")]
    if res.next_steps:
        lines += fmt.next_steps(res.mar, "missr", untested=False)
    lines.append("")
    if not res.model and not res.confident:
        lines.append("For missr's best guess, use model=True.")
    lines.append("For the tests and numbers behind this, use verbose=True.")
    return lines


def plain_answer(state: str, res) -> str:
    if state == "MCAR":
        return "Answer: MCAR. The values went missing by pure chance."
    if state == "MAR":
        return (
            "Answer: MAR. The gaps depend on other columns you recorded, not on the "
            "missing values themselves."
        )
    if state == "MNAR":
        return (
            f"Answer: MNAR in {fmt.backtick(res.mar.driven_by)}. Whether a value is "
            "missing depends on the value itself."
        )
    if state == "not_mcar":
        return (
            "Answer: not pure chance, so not MCAR. Something decides which values go "
            "missing, but missr can't tell whether it is other columns you recorded "
            "(MAR) or the missing values themselves (MNAR)."
        )
    if state == "looks_mcar":
        return (
            "Answer: probably pure chance (MCAR), but missr can't be sure. Gaps "
            "caused by the missing values themselves (MNAR), such as only the "
            "highest and lowest values going missing, can look like chance too."
        )
    if state == "low_power":
        return (
            "Answer: can't tell yet. With this few rows, missr can't tell pure "
            "chance from a pattern."
        )
    return "Answer: can't tell. missr couldn't compare rows with and without missing values."


def plain_guess(res) -> list[str]:
    """The learned model's best guess, when it gave one. The data behind it
    are under "What missr found"."""
    if res.confident or res.mechanism is None or len(res.columns) == 0:
        return []
    prob = res.probability
    pieces = from_pieces(res) and res.mechanism != "MNAR"
    if pieces:
        lead = "leaning towards"
    else:
        lead = "most likely" if prob >= 0.8 else "probably" if prob >= 0.6 else "leaning towards"
    cols = res.columns
    mech = res.mechanism
    deciding = list(cols["variable"][cols["likely"] == mech])
    if mech == "MCAR":
        meaning = "the gaps look like pure chance."
    elif mech == "MAR":
        meaning = (
            f"the gaps in {fmt.backtick_some(deciding, fmt.MAX_LISTED)} seem to depend on other columns "
            "you recorded."
        )
    else:
        meaning = (
            f"whether a value of {fmt.backtick_some(deciding, fmt.MAX_LISTED)} is missing seems to depend "
            "on the value itself."
        )
    parts = [f"Best guess: {lead} {mech} ({fmt.fmt_pct(prob)[0]} likely): {meaning}"]
    if prob < 0.6:
        row = cols[cols["variable"] == deciding[0]].iloc[0]
        others = [m for m in ("MCAR", "MAR", "MNAR") if m != mech]
        vals = [float(row[m]) for m in others]
        j = max(range(len(vals)), key=lambda k: vals[k])
        parts.append(f"{others[j]} is also possible ({fmt.fmt_pct(vals[j])[0]}).")
    if pieces:
        parts.append(
            "No column is clearly MNAR, but on data this large missr can't rule MNAR "
            "out (see what missr assumed)."
        )
    parts.append(
        "This guess comes from a model trained on thousands of datasets where the "
        "cause was known. It is not proof."
    )
    return ["", *fmt.wrap(" ".join(parts)), *plain_per_column(cols)]


def plain_per_column(cols) -> list[str]:
    """ "`y`: MNAR 59%, MAR 41%, MCAR 0%" per column, shortening long lists of
    columns that all look random."""
    if len(cols) < 2:
        return []

    def line(i):
        row = cols.iloc[i]
        probs = sorted(
            [("MCAR", row["MCAR"]), ("MAR", row["MAR"]), ("MNAR", row["MNAR"])],
            key=lambda kv: -kv[1],
        )
        body = ", ".join(f"{m} {fmt.fmt_pct(p)[0]}" for m, p in probs)
        return f"  `{row['variable']}`: {body}"

    if len(cols) <= 6:
        return ["", "Per column:", *(line(i) for i in range(len(cols)))]
    odd = [i for i in range(len(cols)) if cols["likely"].iloc[i] != "MCAR"]
    rest = [i for i in range(len(cols)) if cols["likely"].iloc[i] == "MCAR"]
    more = []
    if len(odd) > fmt.MAX_LINES:
        more = [f"  ... and {len(odd) - fmt.MAX_LINES} more columns (see `columns`)"]
        odd = odd[: fmt.MAX_LINES]
    out = ["", "Per column:", *(line(i) for i in odd), *more]
    if rest:
        mcar = [float(cols["MCAR"].iloc[i]) for i in rest]
        out.append(
            f"  {'The other ' if odd else 'All '}{len(rest)} columns: most likely MCAR "
            f"({fmt.fmt_pct(min(mcar))[0]} to {fmt.fmt_pct(max(mcar))[0]})"
        )
    return out


def plain_advice(state: str) -> str:
    if state in ("MCAR", "looks_mcar"):
        return (
            "Dropping the rows with gaps is fine: the rows left still represent the "
            "whole data, there are just fewer of them."
        )
    if state == "MAR":
        return (
            "Don't just drop the rows with gaps: the rows left would not represent the "
            "whole data. Fill the gaps in using the other columns instead, for "
            "example with multiple imputation (scikit-learn's IterativeImputer)."
        )
    if state == "MNAR":
        return (
            "Neither dropping rows nor filling gaps in from the other columns fully "
            "fixes this, because the missing values differ in a way the data can't "
            "show. Check how much your results change under different guesses about "
            "the missing values (a sensitivity analysis)."
        )
    if state == "not_mcar":
        return (
            "Don't just drop the rows with gaps: the rows left may not represent the "
            "whole data. Filling the gaps in using the other columns (multiple "
            "imputation, e.g. scikit-learn's IterativeImputer) handles MAR. In case it "
            "is MNAR, also check how much your results change if the missing values "
            "were higher or lower than the filled-in ones (a sensitivity analysis)."
        )
    return (
        "Think about why values could be missing in your study: knowing how the data "
        "were collected often settles it."
    )


def from_pieces(res) -> bool:
    """Whether the best guess in `res` (from missr()) came from pieces of the
    data (_pieces.py), because the data are larger than the main model's
    range."""
    return any(a.startswith("  - Best guess from pieces") for a in (res.assumptions or []))
