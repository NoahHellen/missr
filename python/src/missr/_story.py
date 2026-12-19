"""A likely story behind the gaps, in everyday words: who skips, and a
plausible reason why. A port of R's story.R.

Built from the patterns in the data (which recorded column the gaps follow
most, and in which group they are more common) and, where missr can know it,
what the columns mean: the `labels` argument of missr(). The reason is picked
from common survey topics recognised in a column's name or label (age, sex,
education, income, work, migration or language, health, region), otherwise a
general one. It is always presented as a guess, with what would make it MNAR
instead.
"""

from __future__ import annotations

import re

import numpy as np
import pandas as pd

from . import _format as fmt
from ._checks import Prepared, prepare_data
from ._gaps import missing_mask, r_character
from ._likely import column_reason, strongest_driver


def column_label(v, labels: dict | None = None) -> str | None:
    """What a column means: the user's label, or None."""
    if labels:
        lab = labels.get(v)
        if isinstance(lab, str) and lab:
            return lab
    return None


STORY_TOPICS = {
    "income": r"income|wage|salary|earn|inkomst|lön\b|pay\b",
    "work": r"work|hours|(^|[^a-z])job|employed|employment|occupation|arbet|jobb|syssels",
    "migration": (
        r"abroad|foreign|migra|immigr|native|language|country|utrikes|född|språk"
    ),
    "age": r"(^|[^a-z])age|agegroup|ålder|alder|birth|born_year",
    "sex": r"(^|[^a-z])sex|gender|female|male|kön",
    "education": r"educ|school|utbild|degree|qualif",
    "health": r"health|illness|disab|sick|hälsa|halsa|sjuk",
    "region": r"region|area|urban|rural|city|county|kommun|district",
}

# Topics about people: their groups are "people", others "rows".
PERSON_TOPICS = ["age", "sex", "education", "income", "work", "migration", "health"]


def story_topic(v, labels: dict | None = None) -> str:
    """The topic of a column, from its name and label, or "other"."""
    text = f"{v} {column_label(v, labels) or ''}".lower()
    for topic, pattern in STORY_TOPICS.items():
        if re.search(pattern, text):
            return topic
    return "other"


def gap_driver(g, prep: Prepared):
    """The recorded column the gaps in `g` follow most, and the group of rows
    in which they are more common. None if they follow none."""
    miss = missing_mask(prep, g)
    if miss.sum() < 5:
        return None
    drv = strongest_driver(miss, prep)
    if drv is None:
        return None
    x = prep.values[drv]
    if prep.kinds[drv] == "categorical" or len(np.unique(x)) <= 10:
        if prep.kinds[drv] == "categorical":
            cat = x.remove_unused_categories()
            codes = np.asarray(cat.codes)
            vals = list(cat.categories)
            groups = [codes == k for k in range(len(vals))]
            numeric = False
        else:
            vals = list(np.unique(x))
            groups = [x == v for v in vals]
            numeric = True
        rates = [float(miss[grp].mean()) for grp in groups]
        k = int(np.argmax(rates))
        in_group = groups[k]
        return {
            "driver": drv, "kind": "value", "value": vals[k], "numeric": numeric,
            "rate_in": float(miss[in_group].mean()), "rate_out": float(miss[~in_group].mean()),
        }  # fmt: skip
    x = np.asarray(x, dtype=float)
    m1, m0 = float(x[miss].mean()), float(x[~miss].mean())
    if abs(m1 - m0) < 0.1 * float(np.std(x, ddof=1)):
        direction = "extreme"
    elif m1 > m0:
        direction = "higher"
    else:
        direction = "lower"
    med = float(np.median(x))
    if direction == "higher":
        in_group = x > med
    elif direction == "lower":
        in_group = x <= med
    else:
        q1, q3 = np.percentile(x, [25, 75])
        in_group = np.abs(x - med) > (q3 - q1) / 2
    return {
        "driver": drv, "kind": "level", "value": direction, "numeric": False,
        "rate_in": float(miss[in_group].mean()), "rate_out": float(miss[~in_group].mean()),
    }  # fmt: skip


def group_text(d: dict, labels: dict | None = None, people: bool = True) -> str:
    """Who is in the group with more gaps, in words. `people`: whether the
    rows are people (otherwise they are called rows)."""
    drv, kind, value = d["driver"], d["kind"], d["value"]
    lab = column_label(drv, labels)
    topic = story_topic(drv, labels)
    name = f"`{drv}`"
    who = "people" if people else "rows"
    if kind == "level":
        # Mid-sentence: "people with higher hours worked (`hours`)".
        if lab is not None:
            lab = lab[:1].lower() + lab[1:]
        named = name if lab is None else f"{lab} ({name})"
        if value == "extreme":
            return f"{who} with the highest or lowest {named}"
        if topic == "age":
            return f"{'older' if value == 'higher' else 'younger'} people"
        if topic == "income":
            return f"people with {value} incomes"
        return f"{who} with {value} {named}"
    shown = r_character(value)
    if lab is None:
        if d["numeric"]:
            return f"{who} with {name} = {shown}"
        return f'{who}{" whose " if people else " where "}{name} is "{shown}"'
    if not people:
        return f'rows where "{lab}" ({name}) is "{shown}"'
    return f'people who answered "{shown}" to "{lab}" ({name})'


def mar_reason(topic: str, who: str, them: str | None = None, people: bool = True) -> str:
    """A plausible reason why values are recorded less often for `who`, by
    topic. Worded to fit questionnaires and measurements alike."""
    them = who if them is None else them
    if not people and topic == "other":
        return (
            f"for {them} the value may have been harder or less important to "
            "record, or may not have applied."
        )
    reasons = {
        "age": f"{who} may see it as less relevant to them, find it harder to give, "
        "or drop out before it is recorded.",
        "sex": f"{who} may feel it applies less to them, or be less comfortable "
        "giving it.",
        "education": f"{who} may find it harder to understand what is asked, and "
        "leave it out.",
        "income": f"{who} may be more guarded about money or their private life.",
        "work": f"{who} may have less time, and rush or stop part way through, as "
        "people who work long hours often do.",
        "migration": f"{who} may be answering in a second language and skip what "
        "they find hard to follow, or feel it doesn't apply to them.",
        "health": f"{who} may tire more easily or miss appointments, so less gets "
        "recorded.",
        "region": "data may have been collected differently in different places "
        f"(other staff, other methods), so less was recorded for {them}.",
    }
    return reasons.get(
        topic,
        f"for {them} there may have been less time, interest or reason to record "
        "it, or it may not have applied to them.",
    )


def labels_hint(cols: list, labels: dict | None = None) -> list[str]:
    """A tip to add labels, when columns the story names have none: with an
    example using those columns, so the user can fill in what they mean."""
    cols = list(dict.fromkeys(c for c in cols if c is not None))
    bare = [c for c in cols if column_label(c, labels) is None][:3]
    if not bare:
        return []
    example = "missr(data, model=True, labels={" + ", ".join(
        f'{fmt.py_literal(c)}: "..."' for c in bare
    ) + "})"
    return [
        "",
        *fmt.wrap(
            "Tip: this story would be clearer if missr knew what your columns "
            "mean. Tell it what each one records, for example:"
        ),
        f"  {example}",
        *fmt.wrap(
            'with the question or measurement in place of each "..." (e.g. "Works '
            'full time"). If your data come from SPSS or Stata, read them with '
            "pyreadstat instead and pass labels=meta.column_names_to_labels."
        ),
    ]


def sentences(*parts) -> str:
    """Join sentences, leaving out empty ones."""
    return " ".join(p for p in parts if p)


def _r_sort_key(s: str):
    """Text order close to R's in an English locale: letters before their
    capitals, otherwise alphabetical."""
    return (s.lower(), s.swapcase())


HEAD = "A likely story (a guess from the patterns, not a finding):"
CHECK = "Check whether this fits how your data were collected."


def story_lines(
    df: pd.DataFrame,
    mechanism,
    cols: list,
    asked: dict | None = None,
    labels: dict | None = None,
    confident: bool = False,
) -> list[str]:
    """The likely story, as lines of text (none if there is nothing to tell).
    `mechanism`: the answer missr gives; `cols`: the columns it is about;
    `confident`: whether formal tests back it."""
    asked = asked or {}
    if mechanism is None or not cols:
        return []
    if mechanism == "MCAR":
        return [
            "",
            HEAD,
            *fmt.wrap(
                sentences(
                    "The gaps look like chance: a question or measurement skipped now "
                    "and then, a page turned too quickly, a sample lost, or a slip when "
                    "the data were entered, unrelated to what the values would have been.",
                    CHECK,
                )
            ),
        ]
    prep = prepare_data(df)

    # Rows are people when the data look like a questionnaire (questions not
    # asked were found) or the column the gaps follow is about people.
    def is_people(drv) -> bool:
        return len(asked) > 0 or story_topic(drv, labels) in PERSON_TOPICS

    def driver_of(g):
        try:
            return gap_driver(g, prep.subset(asked.get(g)))
        except Exception:  # noqa: BLE001 - mirrors R's tryCatch
            return None

    if mechanism == "MAR":
        found = {}
        for g in cols:
            d = driver_of(g)
            if d is not None:
                found[g] = d
        if not found:
            return []
        key = {g: f"{d['driver']}\r{r_character(d['value'])}" for g, d in found.items()}
        counts: dict = {}
        for k in sorted(key.values(), key=_r_sort_key):
            counts[k] = counts.get(k, 0) + 1
        order = sorted(counts, key=lambda k: -counts[k])  # stable: ties alphabetical
        top_key = order[0]
        same = [g for g in found if key[g] == top_key]
        top = found[same[0]]
        people = is_people(top["driver"])
        who = group_text(top, labels, people)
        rate_in = float(np.mean([found[g]["rate_in"] for g in same]))
        rate_out = float(np.mean([found[g]["rate_out"] for g in same]))
        if len(found) == 1:
            first = f"The gaps in `{next(iter(found))}` are"
        else:
            first = (
                f"Of the {len(found)} columns whose gaps follow a recorded column, "
                f"the gaps in {counts[top_key]} are"
            )
        others = None
        rest_drivers = []
        if len(order) > 1:
            rest = order[1:3]
            rest_drivers = [found[next(g for g in found if key[g] == k)]["driver"] for k in rest]
            others = (
                "Others follow "
                + fmt.and_list(
                    [
                        f"`{d}` ({counts[k]} column{'' if counts[k] == 1 else 's'})"
                        for d, k in zip(rest_drivers, rest)
                    ]
                )
                + "."
            )
        mnar_note = "missr's tests found it isn't that." if confident else "The data can't rule that out."
        these = "these people" if people else "these rows"
        text = sentences(
            f"{first} more common among {who} (about {fmt.fmt_pct(rate_in)[0]} missing, "
            f"against {fmt.fmt_pct(rate_out)[0]} for the rest).",
            others,
            "For example, " + mar_reason(story_topic(top["driver"], labels), these, these, people),
            "That would make the gaps depend on something you recorded, whatever the "
            "values would have been: MAR. If instead the values themselves decided (say, "
            "the highest ones going unrecorded), it would be MNAR.",
            mnar_note,
            CHECK,
        )
        return [
            "",
            HEAD,
            *fmt.wrap(text),
            *labels_hint([top["driver"], same[0], *rest_drivers], labels),
        ]

    # MNAR: whether high or low values seem to be the ones going missing.
    g = cols[0]
    pg = prep.subset(asked.get(g))
    try:
        why = column_reason(g, "MNAR", pg) or ""
    except Exception:  # noqa: BLE001 - mirrors R's tryCatch
        why = ""
    if "high values seem" in why:
        direction = "high"
    elif "low values seem" in why:
        direction = "low"
    elif "highest and lowest" in why:
        direction = "extreme"
    else:
        direction = "unknown"
    lab = column_label(g, labels)
    what = f"`{g}`" if lab is None else f'"{lab}" (`{g}`)'
    topic = story_topic(g, labels)
    if topic == "income" and direction == "high":
        reason = "People with high incomes often prefer not to say how much they earn."
    elif direction == "high":
        reason = (
            f"where {what} would be high, it may not have been given (because it is "
            "sensitive or embarrassing), or the measurement may not reach values that high."
        )
    elif direction == "low":
        reason = (
            f"where {what} would be low, it may not have been given (it can feel like an "
            "admission), or the measurement may not detect values that low."
        )
    elif direction == "extreme":
        reason = f"the most extreme values of {what}, high or low, may be the ones left out."
    else:
        reason = (
            f"something about the values of {what} themselves seems to decide whether "
            "they are recorded."
        )
    # The other story: the gaps also follow a recorded column, which would
    # make them MAR if that column is what decides.
    alt = None
    d = None
    if not confident:
        d = driver_of(g)
        if d is not None and d["rate_in"] >= 1.5 * d["rate_out"]:
            people = is_people(d["driver"])
            who = group_text(d, labels, people)
            alt = (
                f"But the gaps also follow `{d['driver']}`: they are more common among "
                f"{who} (about {fmt.fmt_pct(d['rate_in'])[0]} missing, against "
                f"{fmt.fmt_pct(d['rate_out'])[0]}). If that is what decides, not the "
                "values themselves, it is MAR instead: for example, "
                + mar_reason(story_topic(d["driver"], labels), "they", "them", people)
            )
    text = sentences(
        reason if reason.startswith("People") else "For example, " + reason,
        "That would be MNAR: the gaps depend on the missing values themselves.",
        "A column you didn't record that drives the gaps would look the same.",
        alt,
        CHECK,
    )
    return [
        "",
        HEAD,
        *fmt.wrap(text),
        *labels_hint([g, d["driver"] if alt is not None else None], labels),
    ]


def check_labels(labels, df: pd.DataFrame) -> dict | None:
    """`labels` as a dict of column -> label, or an error."""
    if labels is None:
        return None
    if isinstance(labels, pd.Series):
        labels = labels.to_dict()
    ok = isinstance(labels, dict) and all(
        k in df.columns and (v is None or isinstance(v, str)) for k, v in labels.items()
    )
    if not ok:
        raise ValueError(
            "`labels` must be a dict whose keys are columns of `data` and whose "
            'values are text, e.g. {"wage": "Monthly wage"}.'
        )
    return {k: v for k, v in labels.items() if v}
