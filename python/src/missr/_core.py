"""missr(): the one-call entry point."""

from __future__ import annotations

import math
import warnings
from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from . import _format as fmt
from ._checks import check_alpha, check_input, check_model, check_verbose
from ._explain import plain_lines
from ._findings import findings_lines
from ._gaps import assumptions_block, inspect_gaps
from ._likely import empty_columns, likely_mechanism, likely_verdict, step_summary_model
from ._mar import MarResult, run_mar_tests
from ._mcar import McarResult, mcar_test
from ._story import check_labels, story_lines


@dataclass(repr=False)
class MissrResult:
    """The result of :func:`missr`.

    Attributes
    ----------
    verdict : str
        The verdict.
    mechanism : str or None
        ``"MCAR"``, ``"MAR"`` or ``"MNAR"``: the confident answer if there is
        one, otherwise the model's best guess with ``model=True``. None if
        neither gives an answer.
    probability : float
        The estimated probability of `mechanism` for a best guess; NaN when
        missr is confident or ``model=False``.
    confident : bool
        True when formal tests back `mechanism`.
    columns : pandas.DataFrame
        One row per classified column with gaps: ``variable``, ``likely`` (its
        most likely mechanism) and the probabilities ``MCAR``, ``MAR`` and
        ``MNAR``, and ``reason``: why, in terms of the data. Empty when
        ``model=False``.
    next_steps : list of str
        What would let missr give a confident answer, as lines of text (empty
        when nothing would help or it is already confident).
    findings : list of str
        What missr found in the gaps, in plain words, as the lines printed
        under "What missr found": which column each column's gaps follow,
        whether the missing values were probably high or low, which columns
        go missing together, and what each pattern means for MCAR, MAR and
        MNAR.
    mcar : McarResult
        The full :func:`mcar` result.
    mar : MarResult
        The full :func:`mar` result.
    alpha, instrument, model, verbose
        The arguments used.
    assumptions : list of str
        What missr assumed about the data before testing (see "Before
        testing" in :func:`mar`), as lines of text, printed with the result.
        Empty for most data.
    story : list of str
        A likely story behind the gaps, as lines of text, printed with the
        result (see "A likely story"). Empty when missr names no mechanism.
    """

    verdict: str
    mechanism: str | None
    probability: float
    confident: bool
    columns: pd.DataFrame
    next_steps: list
    findings: list
    mcar: McarResult
    mar: MarResult
    alpha: float
    instrument: dict = field(default_factory=dict)
    model: bool = False
    verbose: bool = False
    assumptions: list = field(default_factory=list)
    story: list = field(default_factory=list)

    def summary(self, verbose: bool | None = None) -> str:
        """The printed report. `verbose` defaults to the value used in the call.

        By default it is in plain words: what MCAR, MAR and MNAR mean, the
        answer, what missr found and what it means for handling the gaps.
        With `verbose`, it shows the tests and their numbers instead.
        """
        verbose = self.verbose if verbose is None else verbose
        if not verbose:
            state = combine_results(self.mcar, self.mar, self.alpha)[3]
            return "\n".join(plain_lines(self, state))
        labels = [
            "MCAR (Little's test):",
            "Gaps follow a recorded column:",
            f"MNAR ({_mnar_test_label(self.mar)}):",
            "Learned model, per column:",
        ]
        width = max(len(s) for s in labels)
        lines = [
            *fmt.wrap(self.verdict),
            *self.story,
            "",
            f"  {labels[0].ljust(width)} {_step_summary_mcar(self.mcar)}",
            f"  {labels[1].ljust(width)} {_step_summary_link(self.mar)}",
            f"  {labels[2].ljust(width)} {_step_summary_mar(self.mar)}",
        ]
        for i, line in enumerate(step_summary_model(self.columns)):
            label = labels[3] if i == 0 else ""
            lines.append(f"  {label.ljust(width)} {line}")
        lines += self.next_steps
        lines += assumptions_block(self.assumptions)
        if not self.model and not self.confident:
            lines += ["", MODEL_HINT]
        lines += ["", "-- MCAR: Little's test " + "-" * 52]
        lines += fmt.mcar_details(self.mcar)
        lines += ["", "-- MAR vs MNAR " + "-" * 60]
        lines += fmt.mar_details(self.mar)
        return "\n".join(lines)

    def __str__(self) -> str:
        return self.summary()

    __repr__ = __str__


MODEL_HINT = "For a best guess from a learned model, use model=True."


def _mnar_test_label(mar_res: MarResult) -> str:
    return "score + instrument tests" if (mar_res.tests["test"] == "instrument").any() else "score test"


def _step_summary_mcar(res: McarResult) -> str:
    if math.isnan(res.p_value):
        return "could not test"
    p = fmt.fmt_p_eq(res.p_value)
    if res.p_value < res.alpha:
        return f"not MCAR ({p})"
    power = fmt.fmt_pct(res.power)[0]
    if math.isnan(res.power) or res.power < fmt.ENOUGH_POWER:
        return f"no difference found, too little data ({p}, power {power})"
    return f"no difference found ({p}, power {power})"


def _step_summary_link(res: MarResult) -> str:
    p = res.link["p_adjusted"].to_numpy(dtype=float)
    if not np.any(~np.isnan(p)):
        return "could not test"
    p = float(np.nanmin(p))
    word = "yes" if p < res.alpha else "none found"
    return f"{word} (smallest adjusted {fmt.fmt_p_eq(p)})"


def _step_summary_mar(res: MarResult) -> str:
    p = res.tests["p_adjusted"].to_numpy(dtype=float)
    p = float(np.nanmin(p)) if np.any(~np.isnan(p)) else math.inf
    if res.result == "evidence_of_mnar":
        return f"evidence of MNAR (smallest adjusted {fmt.fmt_p_eq(p)})"
    if res.result == "no_evidence_of_mnar":
        return f"no evidence of MNAR, not ruled out (smallest adjusted {fmt.fmt_p_eq(p)})"
    if res.result == "mnar_ruled_out":
        return f"MNAR ruled out (smallest adjusted {fmt.fmt_p_eq(p)})"
    if res.result == "mnar_or_mar":
        return f"MNAR or MAR, unclear (smallest adjusted {fmt.fmt_p_eq(p)})"
    return "could not test"


def combine_results(mcar_res: McarResult, mar_res: MarResult, alpha: float):
    """Combine an mcar() and a mar() result into (mechanism, verdict, help, state).

    `mechanism` is set only when missr is confident; otherwise it is None and
    the verdict says what is unclear. `help` says whether the "What would
    help" lines from next_steps() apply (they don't when the only fix is more
    rows). `state` names the case for the plain print-out: the mechanism, or
    "not_mcar", "no_little", "low_power" or "looks_mcar".
    """
    mar_result = mar_res.result
    mcar_p = mcar_res.p_value
    mcar_power = mcar_res.power
    # Not MCAR if Little's test finds a difference in averages, or if whether
    # a value is missing follows a recorded column (link check, which also
    # catches gaps at both extremes of a recorded column).
    link_adj = mar_res.link["p_adjusted"].to_numpy(dtype=float)
    link_found = bool(np.any(link_adj[~np.isnan(link_adj)] < alpha))
    not_mcar = (not math.isnan(mcar_p) and mcar_p < alpha) or link_found
    little_ok = (
        not not_mcar
        and not math.isnan(mcar_p)
        and not math.isnan(mcar_power)
        and mcar_power >= fmt.ENOUGH_POWER
    )

    if mar_result == "evidence_of_mnar":
        return "MNAR", mar_res.verdict, False, "MNAR"
    if mar_result == "mnar_ruled_out" and not_mcar:
        return "MAR", (
            "MAR (confident): whether a value is missing depends on values that "
            "were recorded, not on the missing values. The gaps follow recorded "
            "columns, and the instrument test ruled out MNAR."
        ), False, "MAR"
    if mar_result == "mnar_ruled_out" and little_ok:
        return "MCAR", (
            "MCAR (confident): the gaps are random. They don't follow any "
            "recorded column, Little's test found no difference between rows with "
            "and without missing values, and the instrument test ruled out MNAR."
        ), False, "MCAR"

    # Not confident from here on.
    if mar_result == "mnar_or_mar":
        mnar_part = fmt.mnar_or_mar_reasons(mar_res.driven_by, mar_res.tests)
    elif mar_result == "no_evidence_of_mnar":
        mnar_part = (
            "The MNAR check found nothing, but it isn't strong enough here to "
            "rule MNAR out."
        )
    elif mar_result == "mnar_ruled_out":
        mnar_part = "The instrument test ruled out MNAR."
    else:
        mnar_part = "No column could be tested for MNAR."

    if not_mcar or mar_result == "mnar_or_mar":
        return None, "Not MCAR, but can't tell whether it is MAR or MNAR. " + mnar_part, True, "not_mcar"
    if math.isnan(mcar_p):
        return None, "Can't tell. Little's test statistic could not be computed. " + mnar_part, True, "no_little"
    if not little_ok:
        return None, (
            "Not enough data to tell. Little's test found no difference between "
            "rows with and without missing values, but with this few rows it "
            "would likely miss one. More rows would help."
        ), False, "low_power"
    verdict = (
        "The gaps look random (MCAR), but this isn't certain. They don't follow "
        "any recorded column, and Little's test found no difference between "
        "rows with and without missing values. But gaps that depend on the "
        "missing values themselves, such as the highest and lowest values going "
        "missing, can still look random."
    )
    if mar_result == "not_testable":
        verdict += " " + mnar_part
    return None, verdict, True, "looks_mcar"


def missr(
    data,
    instrument: dict | None = None,
    alpha: float = 0.01,
    model: bool = False,
    verbose: bool = False,
    labels: dict | None = None,
) -> MissrResult:
    """Find how data went missing: MCAR, MAR or MNAR.

    Runs :func:`mcar` and :func:`mar` on the same data and gives one verdict.
    It names a mechanism only when formal tests back it: "MCAR (confident)",
    "MAR (confident)" or "MNAR in `x` (confident)". MAR and MNAR need an
    instrument for this. Otherwise it says what is unclear and what would
    help.

    With ``model=True``, missr also runs a model learned from thousands of
    datasets with known mechanisms. When the formal tests can't settle it, it
    then gives the most likely mechanism with its estimated probability, e.g.
    "Most likely MNAR in `x` (estimated probability 87%)". The data alone
    can't prove MAR or MNAR, so this best guess is never called confident.
    ``model=True`` is experimental: the model was checked on simulated gaps
    in real data, not yet on real gaps.

    When missr is confident:

    * **Not MCAR**: Little's test finds a difference between rows with and
      without missing values, or the gaps follow a fully recorded column (see
      ``link`` in :func:`mar`).
    * **MNAR**: an instrument test finds MNAR (:func:`mar`).
    * **MAR**: not MCAR, and instrument tests rule MNAR out for every column
      with gaps.
    * **MCAR**: Little's test finds no difference and had at least 80% power
      to find a difference of half a standard deviation, the gaps follow no
      recorded column, and instrument tests rule MNAR out.

    Each test runs at level `alpha`, default 0.01.

    The model: for each column with gaps, missr computes 18 statistics
    (Little's test on the column, the link check, the score test, index
    sufficiency after Miao & Tchetgen Tchetgen 2016, steepness, and the cross
    check of Mohan & Pearl 2014), and a multinomial logistic model turns them
    into probabilities of MCAR, MAR and MNAR (``columns``). Trained on 4,500
    datasets made from 32 real datasets, it was right on 75% of 1,800 test
    datasets made from 16 other real datasets (missr 2.1.0: 61%); answers
    given at over 90% were right 92% of the time. Formal results override
    the model for their column. The data frame gets the "worst" mechanism
    among its columns. See the R documentation of ``missr()`` for details and
    limits.

    **Large data.** The model was trained on data with 150 to 2,000 rows, up
    to about 10 fully recorded covariates and 1 to 3 columns with gaps. Far
    beyond that (more than 5,000 rows, 20 fully recorded covariates or 6
    columns with gaps) its guesses can't be trusted. Such data, if they have
    at least 2,000 rows, are guessed from pieces instead: for each column
    with gaps, 5 random pieces of about 2,000 rows, each with the 3 fully
    recorded columns most linked to its gaps, 6 others at random and 2 other
    columns with gaps, go to a second model trained on such pieces of
    made-up questionnaires, and its answers are averaged (averaging over
    random sets of columns, as the PKLM test of Spohn et al. 2025 does). A
    column is called MNAR only when its averaged probability is at least
    80%: on test questionnaires, 98% of columns called MNAR this way were
    MNAR, but only about 1 in 7 MNAR columns was found. So from pieces, MAR
    or MCAR means "no column is clearly MNAR", and is always worded "leaning
    towards". Smaller data beyond the range get no best guess. Either way
    missr says what it did under "What missr assumed about your data". The
    pieces are drawn as in the R package, with R's random numbers and the
    same seeds, so both give the same answer.

    **A likely story.** Whenever missr names a mechanism, it also tells a
    likely story behind the gaps in everyday words, clearly marked as a
    guess. For MAR: which recorded column the gaps follow most, in which
    group they are more common (e.g. "people with higher hours worked"),
    other columns the gaps follow, and a plausible reason. For MNAR: whether
    high or low values seem to be going missing and why that might be, and,
    if the gaps also follow a recorded column, the MAR story that would
    explain them instead. For MCAR: the kinds of chance events that look
    like it. Reasons are picked from common topics recognised in a column's
    name or label (age, sex, education, income, work, migration or language,
    health, region), otherwise a general one. missr can't know why values
    went missing: check whether the story fits how the data were collected.
    When the columns a story names have no labels, it ends with a tip
    showing how to add them.

    Parameters
    ----------
    data : pandas.DataFrame
        The data.
    instrument : dict, optional
        e.g. ``{"employees": "employees_last_year"}``. See :func:`mar`.
    alpha : float
        Significance level, default 0.01.
    model : bool
        If True, also run the learned model and give its best guess when the
        formal tests can't settle the mechanism. Experimental. Default False.
    verbose : bool
        If True, also print the statistics, hypotheses and assumptions of both
        tests. Only affects printing.
    labels : dict, optional
        What columns mean, e.g. ``{"wage": "Monthly wage", "hours": "Hours
        worked per week"}``. Used only for the likely story. For SPSS or Stata
        files read with pyreadstat, pass ``meta.column_names_to_labels``.

    Returns
    -------
    MissrResult

    Examples
    --------
    >>> from missr import missr, load_dataset
    >>> res = missr(load_dataset("companydata"))
    >>> res.mechanism, res.confident
    (None, False)
    >>> res = missr(load_dataset("companydata"), model=True)
    >>> res.mechanism, res.confident
    ('MNAR', False)
    >>> res = missr(load_dataset("companydata"),
    ...             instrument={"employees": "employees_last_year"})
    >>> res.mechanism, res.confident
    ('MNAR', True)
    """
    df = check_input(data)
    check_alpha(alpha)
    check_model(model)
    check_verbose(verbose)
    labels = check_labels(labels, df)

    # Questions not asked (see _gaps.py), found once for all the tests.
    gaps = inspect_gaps(df)
    mar_res = MarResult(**run_mar_tests(df, instrument=instrument, alpha=alpha, gaps=gaps))
    mcar_res = mcar_test(df, alpha=alpha, gaps=gaps, _stacklevel=3)
    mechanism, verdict, show_help, _ = combine_results(mcar_res, mar_res, alpha)
    likely = likely_mechanism(df, mcar_res, mar_res, alpha, asked=gaps.asked) if model else None
    # Data too far beyond the model's training data get no guess, only the
    # reason (an assumption line).
    model_note = likely["assumptions"] if likely is not None else []
    if likely is not None and likely.get("skipped"):
        likely = None
    confident = mechanism is not None
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            findings = findings_lines(df, mcar_res, mar_res, alpha, asked=gaps.asked)
    except Exception:  # noqa: BLE001 - mirrors R's tryCatch
        findings = []
    probability = math.nan
    if not confident and likely is not None:
        mechanism = likely["mechanism"]
        probability = likely["probability"]
        verdict = likely_verdict(likely)

    # The columns the likely story is about.
    if not confident and likely is not None:
        if mechanism == "MCAR":
            story_cols = list(likely["columns"]["variable"])
        else:
            story_cols = list(likely["driven_by"])
    elif mechanism == "MNAR":
        story_cols = list(mar_res.driven_by)
    elif mechanism == "MAR":
        lk = mar_res.link
        followed = list(lk["variable"][lk["p_adjusted"].notna() & (lk["p_adjusted"] < alpha)])
        story_cols = followed or list(dict.fromkeys(mar_res.tests["variable"]))
    elif mechanism == "MCAR":
        story_cols = ["all"]
    else:
        story_cols = []
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            story = story_lines(
                df, mechanism, story_cols, asked=gaps.asked, labels=labels, confident=confident
            )
    except Exception:  # noqa: BLE001 - mirrors R's tryCatch
        story = []
    return MissrResult(
        verdict=verdict,
        mechanism=mechanism,
        probability=probability,
        confident=confident,
        columns=empty_columns() if likely is None else likely["columns"],
        next_steps=fmt.next_steps(mar_res, "missr") if show_help else [],
        findings=findings,
        mcar=mcar_res,
        mar=mar_res,
        alpha=alpha,
        instrument=mar_res.instrument,
        model=bool(model),
        verbose=bool(verbose),
        assumptions=[*mar_res.assumptions, *mcar_res.assumptions, *model_note],
        story=story,
    )
