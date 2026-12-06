"""missr(): the one-call entry point."""

from __future__ import annotations

import math
from dataclasses import dataclass, field

import numpy as np

from . import _format as fmt
from ._checks import check_alpha, check_input, check_verbose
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
        ``"MCAR"``, ``"MAR"`` or ``"MNAR"`` when missr is confident, otherwise
        None.
    next_steps : list of str
        What would let missr give a confident answer, as lines of text (empty
        when nothing would help or it is already confident).
    mcar : McarResult
        The full :func:`mcar` result.
    mar : MarResult
        The full :func:`mar` result.
    alpha, instrument, verbose
        The arguments used.
    """

    verdict: str
    mechanism: str | None
    next_steps: list
    mcar: McarResult
    mar: MarResult
    alpha: float
    instrument: dict = field(default_factory=dict)
    verbose: bool = False

    def summary(self, verbose: bool | None = None) -> str:
        """The printed report. `verbose` defaults to the value used in the call."""
        verbose = self.verbose if verbose is None else verbose
        labels = [
            "MCAR (Little's test):",
            "Gaps follow a recorded column:",
            f"MNAR ({_mnar_test_label(self.mar)}):",
        ]
        width = max(len(s) for s in labels)
        lines = [
            *fmt.wrap(self.verdict),
            "",
            f"  {labels[0].ljust(width)} {_step_summary_mcar(self.mcar)}",
            f"  {labels[1].ljust(width)} {_step_summary_link(self.mar)}",
            f"  {labels[2].ljust(width)} {_step_summary_mar(self.mar)}",
            *self.next_steps,
        ]
        if verbose:
            lines += ["", "-- MCAR: Little's test " + "-" * 52]
            lines += fmt.mcar_details(self.mcar)
            lines += ["", "-- MAR vs MNAR " + "-" * 60]
            lines += fmt.mar_details(self.mar)
        else:
            lines += ["", fmt.VERBOSE_HINT]
        return "\n".join(lines)

    def __str__(self) -> str:
        return self.summary()

    __repr__ = __str__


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
    """Combine an mcar() and a mar() result into (mechanism, verdict, help).

    `mechanism` is set only when missr is confident; otherwise it is None and
    the verdict says what is unclear. `help` says whether the "What would
    help" lines from next_steps() apply (they don't when the only fix is more
    rows).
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
        return "MNAR", mar_res.verdict, False
    if mar_result == "mnar_ruled_out" and not_mcar:
        return "MAR", (
            "MAR (confident): whether a value is missing depends on values that "
            "were recorded, not on the missing values. The gaps follow recorded "
            "columns, and the instrument test ruled out MNAR."
        ), False
    if mar_result == "mnar_ruled_out" and little_ok:
        return "MCAR", (
            "MCAR (confident): the gaps are random. They don't follow any "
            "recorded column, Little's test found no difference between rows with "
            "and without missing values, and the instrument test ruled out MNAR."
        ), False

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
        return None, "Not MCAR, but can't tell whether it is MAR or MNAR. " + mnar_part, True
    if math.isnan(mcar_p):
        return None, "Can't tell. Little's test statistic could not be computed. " + mnar_part, True
    if not little_ok:
        return None, (
            "Not enough data to tell. Little's test found no difference between "
            "rows with and without missing values, but with this few rows it "
            "would likely miss one. More rows would help."
        ), False
    verdict = (
        "The gaps look random (MCAR), but this isn't certain. They don't follow "
        "any recorded column, and Little's test found no difference between "
        "rows with and without missing values. But gaps that depend on the "
        "missing values themselves, such as the highest and lowest values going "
        "missing, can still look random."
    )
    if mar_result == "not_testable":
        verdict += " " + mnar_part
    return None, verdict, True


def missr(data, instrument: dict | None = None, alpha: float = 0.01, verbose: bool = False) -> MissrResult:
    """Find how data went missing: MCAR, MAR or MNAR.

    Runs :func:`mcar` and :func:`mar` on the same data and combines them into
    a single verdict. It only names a mechanism when it is confident;
    otherwise it says it can't tell, and what would help:

    * "MCAR (confident)", "MAR (confident)" or "MNAR in `x` (confident)".
    * "Not MCAR, but can't tell whether it is MAR or MNAR": the gaps are not
      random, but nothing rules MNAR in or out. An instrument would help.
    * "The gaps look random (MCAR), but this isn't certain": no test found a
      problem, but gaps that depend on the missing values themselves can look
      random. An instrument would help.
    * "Not enough data to tell": too few rows for the tests to find a
      difference. More rows would help; an instrument would not.
    * "Can't tell": a test could not be run, with the reason.

    Without an instrument, missr never gives a confident MAR or MNAR, because
    telling them apart needs one.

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

    Each test runs at level `alpha`, default 0.01. On 2,500 simulated
    datasets, missr gave a wrong confident answer on fewer than 1%; when it
    said "MNAR (confident)" with an instrument, it was right about 96% of the
    time. An instrument is a fully recorded column that is linked to the
    column with gaps but doesn't itself affect whether values go missing,
    such as the same measurement from last year. See :func:`mar` for how the
    tests work.

    Parameters
    ----------
    data : pandas.DataFrame
        The data.
    instrument : dict, optional
        e.g. ``{"employees": "employees_last_year"}``. See :func:`mar`.
    alpha : float
        Significance level, default 0.01.
    verbose : bool
        If True, also print the statistics, hypotheses and assumptions of both
        tests. Only affects printing.

    Returns
    -------
    MissrResult

    Examples
    --------
    >>> from missr import missr, load_dataset
    >>> res = missr(load_dataset("companydata"),
    ...             instrument={"employees": "employees_last_year"})
    >>> res.mechanism
    'MNAR'
    """
    check_input(data)
    check_alpha(alpha)
    check_verbose(verbose)

    mar_res = mar(data, instrument=instrument, alpha=alpha)
    mcar_res = mcar(data, alpha=alpha)
    mechanism, verdict, show_help = combine_results(mcar_res, mar_res, alpha)
    return MissrResult(
        verdict=verdict,
        mechanism=mechanism,
        next_steps=fmt.next_steps(mar_res, "missr") if show_help else [],
        mcar=mcar_res,
        mar=mar_res,
        alpha=alpha,
        instrument=mar_res.instrument,
        verbose=bool(verbose),
    )
