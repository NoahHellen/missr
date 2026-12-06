"""missr(): the one-call entry point."""

from __future__ import annotations

import math
import re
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
        ``"MCAR"``, ``"MAR"`` or ``"MNAR"``: the mechanism the data are most
        consistent with. None if the data could not be tested, or if it could
        be MAR or MNAR.
    mcar : McarResult
        The full :func:`mcar` result.
    mar : MarResult
        The full :func:`mar` result.
    alpha, instrument, verbose
        The arguments used.
    """

    verdict: str
    mechanism: str | None
    mcar: McarResult
    mar: MarResult
    alpha: float
    instrument: dict = field(default_factory=dict)
    verbose: bool = False

    def summary(self, verbose: bool | None = None) -> str:
        """The printed report. `verbose` defaults to the value used in the call."""
        verbose = self.verbose if verbose is None else verbose
        labels = ["MCAR (Little's test):", f"MNAR ({_mnar_test_label(self.mar)}):"]
        width = max(len(s) for s in labels)
        lines = [
            *fmt.wrap(self.verdict),
            "",
            f"  {labels[0].ljust(width)} {_step_summary_mcar(self.mcar)}",
            f"  {labels[1].ljust(width)} {_step_summary_mar(self.mar)}",
            *fmt.instrument_advice(self.mar, "missr"),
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
    word = "not MCAR" if res.p_value < res.alpha else "no evidence against"
    return f"{word} ({fmt.fmt_p_eq(res.p_value)})"


def _step_summary_mar(res: MarResult) -> str:
    p = res.tests["p_adjusted"].to_numpy(dtype=float)
    p = float(np.nanmin(p)) if np.any(~np.isnan(p)) else math.inf
    if res.result == "evidence_of_mnar":
        return f"evidence of MNAR (smallest adjusted {fmt.fmt_p_eq(p)})"
    if res.result == "no_evidence_of_mnar":
        return f"no evidence of MNAR (smallest adjusted {fmt.fmt_p_eq(p)})"
    if res.result == "mnar_or_mar":
        return f"MNAR or MAR, unclear (smallest adjusted {fmt.fmt_p_eq(p)})"
    return "could not test"


def combine_results(mcar_res: McarResult, mar_res: MarResult, alpha: float):
    """Combine an mcar() and a mar() result into (mechanism, verdict)."""
    mar_result = mar_res.result
    mcar_p = mcar_res.p_value

    if mar_result == "evidence_of_mnar":
        return "MNAR", mar_res.verdict
    if mar_result == "mnar_or_mar":
        if math.isnan(mcar_p):
            lead = "Could not test for MCAR. "
        elif mcar_p < alpha:
            lead = "Not MCAR. "
        else:
            lead = "No evidence against MCAR from Little's test. "
        return None, lead + mar_res.verdict

    if mar_result == "not_testable":
        mar_note = " Could not test MAR against MNAR: " + re.sub(
            r"^Could not test: ", "", mar_res.verdict
        )
    else:
        untested = fmt.untested_variables(mar_res.tests)
        mar_note = f" Could not test {fmt.backtick(untested)} for MNAR." if untested else ""

    if math.isnan(mcar_p):
        if mar_result == "not_testable":
            return None, "Could not test: Little's test statistic could not be computed." + mar_note
        return None, (
            "Could not test for MCAR: Little's test statistic could not be "
            "computed. No evidence of MNAR (this does not prove MAR)." + mar_note
        )

    if mcar_p >= alpha:
        both = " and no evidence of MNAR" if mar_result == "no_evidence_of_mnar" else ""
        return "MCAR", (
            f"Consistent with MCAR: no evidence against MCAR{both} "
            "(this does not prove MCAR)." + mar_note
        )

    if mar_result == "not_testable":
        return None, "Not MCAR." + mar_note

    return "MAR", (
        "Not MCAR, consistent with MAR: the recorded values differ between "
        "rows with and without missing values, but there is no evidence of "
        "MNAR (this does not prove MAR)." + mar_note
    )


def missr(data, instrument: dict | None = None, alpha: float = 0.05, verbose: bool = False) -> MissrResult:
    """Find how data went missing: MCAR, MAR or MNAR.

    Runs :func:`mcar` and :func:`mar` on the same data and combines them into
    a single verdict:

    * "Consistent with MCAR": no evidence against MCAR and no evidence of MNAR.
    * "Not MCAR, consistent with MAR": the data are not MCAR, but there is no
      evidence of MNAR.
    * "Evidence of MNAR in `x`": whether a value of `x` is missing appears to
      depend on the missing value itself.
    * "MNAR or MAR in `x`": the MNAR check found a pattern that could be
      either, because whether `x` is missing bends with the fully recorded
      columns (see :func:`mar`). `mechanism` is None; an instrument can
      settle it.
    * "Could not test": with the reason.

    None of these is proof. A test can only find evidence *against* a
    mechanism, so "consistent with" means the tests found no problem, not
    that the mechanism is confirmed.

    ==========================  ===================  =========
    mcar()                      mar()                missr()
    ==========================  ===================  =========
    no evidence against MCAR    no evidence of MNAR  MCAR
    evidence data are not MCAR  no evidence of MNAR  MAR
    either                      evidence of MNAR     MNAR
    either                      MNAR or MAR          None
    ==========================  ===================  =========

    Evidence of MNAR always wins, because Little's test can miss departures
    from MCAR that do not shift the averages of the recorded values. Each test
    is run at level `alpha`, so when the data are MCAR the chance that
    missr() reports something else is somewhat above `alpha` (up to about
    twice it).

    Naming an `instrument` makes the MNAR check much more reliable: a fully
    recorded column that is linked to the column with gaps but doesn't affect
    whether it goes missing, such as the same measurement from last year. See
    :func:`mar` for how the tests work.

    Parameters
    ----------
    data : pandas.DataFrame
        The data.
    instrument : dict, optional
        e.g. ``{"employees": "employees_last_year"}``. See :func:`mar`.
    alpha : float
        Significance level, default 0.05.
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
    mechanism, verdict = combine_results(mcar_res, mar_res, alpha)
    return MissrResult(
        verdict=verdict,
        mechanism=mechanism,
        mcar=mcar_res,
        mar=mar_res,
        alpha=alpha,
        instrument=mar_res.instrument,
        verbose=bool(verbose),
    )
