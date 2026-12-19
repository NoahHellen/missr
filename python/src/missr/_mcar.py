"""Little's test of missing completely at random (MCAR)."""

from __future__ import annotations

import warnings
from dataclasses import dataclass, field

import numpy as np
import pandas as pd

from . import _format as fmt
from ._checks import check_alpha, check_input, check_verbose, is_logical
from ._stats import (
    em_norm,
    pchisq_upper,
    power_chisq,
    quiet_fp,
    r_solve,
    select_columns,
)

# Effect size Little's test must be able to detect before missr calls the
# gaps random: rows with and without gaps differ by half a standard deviation
# (a "medium" difference) in one recorded column.
MCAR_EFFECT = 0.5


@dataclass(repr=False)
class McarResult:
    """The result of :func:`mcar`.

    Attributes
    ----------
    verdict : str
        The verdict.
    statistic : float
        Little's d² statistic.
    degrees_freedom : int or None
        Degrees of freedom of the chi-squared reference distribution (None if
        no column with gaps is left to test).
    p_value : float
        P-value of the test (NaN if it could not be computed).
    power : float
        The test's chance of detecting a medium difference (half a standard
        deviation) between rows with and without gaps. Below 0.8, there is not
        enough data to call the gaps random.
    missing_patterns : int
        Number of distinct missing-data patterns.
    alpha, verbose
        The arguments used.
    left_out : list
        Columns left out of the test because some of their gaps are
        questions not asked (see "Before testing" in :func:`mar`). Empty for
        most data.
    assumptions : list of str
        What missr assumed about the data, as lines of text, printed with the
        result. Empty for most data.
    """

    verdict: str
    statistic: float
    degrees_freedom: int | None
    p_value: float
    power: float
    missing_patterns: int | None
    alpha: float
    verbose: bool = False
    left_out: list = field(default_factory=list)
    assumptions: list = field(default_factory=list)

    def summary(self, verbose: bool | None = None) -> str:
        """The printed report. `verbose` defaults to the value used in the call."""
        from ._gaps import assumptions_block

        verbose = self.verbose if verbose is None else verbose
        lines = [*fmt.wrap(self.verdict), *assumptions_block(self.assumptions), ""]
        lines += fmt.mcar_details(self) if verbose else [fmt.VERBOSE_HINT]
        return "\n".join(lines)

    def __str__(self) -> str:
        return self.summary()

    __repr__ = __str__


def data_matrix(df: pd.DataFrame) -> tuple[np.ndarray, bool]:
    """Numeric matrix like R's data.matrix(); text and categories become codes.

    Returns the matrix and whether any text or categorical column was encoded.
    """
    cols, encoded = [], False
    for col in df.columns:
        s = df[col]
        if is_logical(s):
            cols.append(s.map(lambda v: np.nan if pd.isna(v) else float(bool(v))).to_numpy(float))
        elif pd.api.types.is_numeric_dtype(s) and not pd.api.types.is_complex_dtype(s):
            cols.append(s.to_numpy(dtype=float, na_value=np.nan))
        elif pd.api.types.is_datetime64_any_dtype(s):
            days = (s - pd.Timestamp("1970-01-01", tz=getattr(s.dt, "tz", None))) / pd.Timedelta(days=1)
            cols.append(days.to_numpy(dtype=float, na_value=np.nan))
        else:
            encoded = True
            cat = s if isinstance(s.dtype, pd.CategoricalDtype) else s.astype(object).where(s.notna(), None)
            codes = pd.Categorical(cat).codes.astype(float)
            codes[codes < 0] = np.nan
            cols.append(codes + 1)
    return np.column_stack(cols), encoded


def aliased_columns(y: np.ndarray) -> list[int]:
    """Columns that are exact linear combinations of earlier columns.

    Judged on the rows where every column is recorded, centred, with R's
    default QR (as R's aliased_columns()). Needs more fully recorded rows than
    columns plus one; otherwise nothing is flagged.
    """
    cc = y[~np.isnan(y).any(axis=1)]
    if cc.shape[0] <= cc.shape[1] + 1:
        return []
    cc = cc - cc.mean(axis=0)
    kept = set(select_columns(cc, 1e-7))
    return [j for j in range(cc.shape[1]) if j not in kept]


def mcar_power(observed: np.ndarray, dof, alpha: float) -> float:
    """Little's test's chance of detecting a difference of size MCAR_EFFECT.

    With m rows that have gaps out of n, a shift of d standard deviations in
    one column adds about d² m (n - m) / n to the statistic, which is then
    noncentral chi-squared with the test's degrees of freedom.
    """
    if dof is None or dof < 1:
        return float("nan")
    counts = observed.sum(axis=1)
    any_recorded = counts > 0
    n = int(any_recorded.sum())
    m = int((any_recorded & (counts < observed.shape[1])).sum())
    ncp = MCAR_EFFECT**2 * m * (n - m) / n
    return power_chisq(dof, ncp, alpha)


@quiet_fp
def little_test(y: np.ndarray):
    """Little's d² (equation 5 of Little 1988), degrees of freedom, patterns."""
    n, p = y.shape
    observed = ~np.isnan(y)
    mu, sigma = em_norm(y)
    if not (np.all(np.isfinite(mu)) and np.all(np.isfinite(sigma))):
        raise ValueError("EM did not give finite estimates")
    keys, inverse = np.unique(observed, axis=0, return_inverse=True)
    inverse = np.asarray(inverse).ravel()
    d2, sum_pj = 0.0, 0
    for k, key in enumerate(keys):
        rows = y[inverse == k]
        cols = np.flatnonzero(key)  # Q_j: the observed columns in pattern j
        sum_pj += cols.size
        if cols.size == 0:
            continue
        diff = rows[:, cols].mean(axis=0) - mu[cols]
        inv = r_solve(sigma[np.ix_(cols, cols)])
        if inv is None:
            # Singular: the statistic is undefined, but keep counting the
            # degrees of freedom over every pattern, as in R.
            d2 = float("nan")
            continue
        d2 += rows.shape[0] * float(diff @ inv @ diff)
    return d2, sum_pj - p, len(keys)


def mcar(data, alpha: float = 0.01, verbose: bool = False) -> McarResult:
    """Little's test of whether missing data are missing completely at random.

    Prints one verdict:

    * "Not MCAR": the recorded values differ between rows with and without
      missing values.
    * "Not enough data to tell": no difference found, but the test had less
      than an 80% chance of finding a difference of half a standard deviation.
    * "The gaps look random (MCAR), but this isn't certain": no difference
      found with enough data. Little's test only compares averages, so it
      misses values going missing at both extremes; :func:`missr` with an
      instrument can check for that.

    The null hypothesis is that the data are MCAR. The mean and covariance
    are estimated by maximum likelihood with the EM algorithm, and the d²
    statistic of Little (1988, equation 5) is compared with a chi-squared
    distribution.

    Parameters
    ----------
    data : pandas.DataFrame
        The data. Text and categorical columns are encoded as integer codes
        (with a warning): check the result is interpretable.
    alpha : float
        Significance level, default 0.01. missr only gives a confident answer
        when a test passes this level.
    verbose : bool
        If True, print the statistics as well as the verdict. Only affects
        printing: the result always holds every number.

    Returns
    -------
    McarResult

    References
    ----------
    Little RJA. A Test of Missing Completely at Random for Multivariate Data
    with Missing Values. Journal of the American Statistical Association.
    1988;83(404):1198-202. doi:10.1080/01621459.1988.10478722

    Examples
    --------
    >>> from missr import mcar, load_dataset
    >>> mcar(load_dataset("pollutionlevels"))  # doctest: +ELLIPSIS
    Not enough data to tell...
    """
    df = check_input(data)
    check_alpha(alpha)
    check_verbose(verbose)
    return mcar_test(df, alpha=alpha, verbose=verbose, _stacklevel=3)


def mcar_test(df: pd.DataFrame, alpha: float = 0.01, verbose: bool = False, gaps=None,
              _stacklevel: int = 2) -> McarResult:
    """Little's test. `gaps` holds the questions not asked (see _gaps.py):
    found from the data if None; False to skip that step (for one column at
    a time, as in little_column())."""
    from ._gaps import assumption_lines, inspect_gaps

    if gaps is None:
        gaps = inspect_gaps(df)
    # A question not asked in some rows makes its gaps follow the column
    # that decides whether it is asked, which Little's test would read as
    # "not MCAR". Its rows can't be left out for one column only, so the
    # column is left out of the test.
    left_out = list(gaps.asked) if gaps else []
    df = df[[c for c in df.columns if c not in left_out]]
    if df.shape[1] == 0:
        nan = float("nan")
        return McarResult(
            verdict=fmt.mcar_verdict(nan, nan, alpha),
            statistic=nan,
            degrees_freedom=None,
            p_value=nan,
            power=nan,
            missing_patterns=None,
            alpha=alpha,
            verbose=bool(verbose),
            left_out=left_out,
            assumptions=assumption_lines(left_out=left_out),
        )
    y, encoded = data_matrix(df)
    if encoded:
        warnings.warn(
            "Non-numeric columns encoded as integers - verify interpretable.",
            UserWarning,
            stacklevel=_stacklevel,
        )
    # A column with only one recorded value has zero variance, which makes
    # Sigma singular. Its recorded mean cannot differ between patterns, so it
    # adds nothing to d²: leave it out.
    constant = [
        len(np.unique(y[~np.isnan(y[:, j]), j])) < 2 for j in range(y.shape[1])
    ]
    if any(constant):
        names = [f"`{c}`" for c, k in zip(df.columns, constant) if k]
        warnings.warn(
            "Left out of Little's test (only one recorded value): " + ", ".join(names) + ".",
            UserWarning,
            stacklevel=_stacklevel,
        )
        y = y[:, [not k for k in constant]]
        names_left = [c for c, k in zip(df.columns, constant) if not k]
    else:
        names_left = list(df.columns)
    # A column that is an exact combination of others (e.g. a total next to
    # its parts) makes Sigma singular too, and adds nothing to d². Find such
    # columns on the fully recorded rows and leave them out.
    aliased = aliased_columns(y)
    if aliased:
        warnings.warn(
            "Left out of Little's test (an exact combination of other columns): "
            + ", ".join(f"`{names_left[j]}`" for j in aliased)
            + ".",
            UserWarning,
            stacklevel=_stacklevel,
        )
        y = np.delete(y, aliased, axis=1)
    if y.shape[1] == 0 or not np.isnan(y).any():
        nan = float("nan")
        return McarResult(
            verdict=fmt.mcar_verdict(nan, nan, alpha),
            statistic=nan,
            degrees_freedom=None,
            p_value=nan,
            power=nan,
            missing_patterns=None,
            alpha=alpha,
            verbose=bool(verbose),
            left_out=left_out,
            assumptions=assumption_lines(left_out=left_out),
        )
    try:
        d2, dof, patterns = little_test(y)
    except (np.linalg.LinAlgError, ValueError, FloatingPointError):
        # The EM fit failed (as R's tryCatch around em.norm()).
        nan = float("nan")
        return McarResult(
            verdict=fmt.mcar_verdict(nan, nan, alpha),
            statistic=nan,
            degrees_freedom=None,
            p_value=nan,
            power=nan,
            missing_patterns=None,
            alpha=alpha,
            verbose=bool(verbose),
            left_out=left_out,
            assumptions=assumption_lines(left_out=left_out),
        )
    p_value = pchisq_upper(d2, dof)
    power = mcar_power(~np.isnan(y), dof, alpha)
    return McarResult(
        verdict=fmt.mcar_verdict(p_value, power, alpha),
        statistic=d2,
        degrees_freedom=int(dof),
        p_value=p_value,
        power=power,
        missing_patterns=int(patterns),
        alpha=alpha,
        verbose=bool(verbose),
        left_out=left_out,
        assumptions=assumption_lines(left_out=left_out),
    )
