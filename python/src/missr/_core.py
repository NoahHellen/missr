"""missr(): the one-call entry point."""

from __future__ import annotations

import math
import warnings
from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from . import _format as fmt
from ._explain import plain_lines
from ._findings import findings_lines
from ._checks import check_alpha, check_input, check_model, check_verbose
from ._likely import empty_columns, likely_mechanism, likely_verdict, step_summary_model
from ._mar import MarResult, mar
from ._mcar import McarResult, mcar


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
            "",
            f"  {labels[0].ljust(width)} {_step_summary_mcar(self.mcar)}",
            f"  {labels[1].ljust(width)} {_step_summary_link(self.mar)}",
            f"  {labels[2].ljust(width)} {_step_summary_mar(self.mar)}",
        ]
        for i, line in enumerate(step_summary_model(self.columns)):
            label = labels[3] if i == 0 else ""
            lines.append(f"  {label.ljust(width)} {line}")
        lines += self.next_steps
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
    check_input(data)
    check_alpha(alpha)
    check_model(model)
    check_verbose(verbose)

    mar_res = mar(data, instrument=instrument, alpha=alpha)
    mcar_res = mcar(data, alpha=alpha)
    mechanism, verdict, show_help, _ = combine_results(mcar_res, mar_res, alpha)
    likely = likely_mechanism(check_input(data), mcar_res, mar_res, alpha) if model else None
    confident = mechanism is not None
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            findings = findings_lines(check_input(data), mcar_res, mar_res, alpha)
    except Exception:  # noqa: BLE001 - mirrors R's tryCatch
        findings = []
    probability = math.nan
    if not confident and likely is not None:
        mechanism = likely["mechanism"]
        probability = likely["probability"]
        verdict = likely_verdict(likely)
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
    )
