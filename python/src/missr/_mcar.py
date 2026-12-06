"""Little's test of missing completely at random (MCAR)."""

from __future__ import annotations

import warnings
from dataclasses import dataclass

import numpy as np
import pandas as pd

from . import _format as fmt
from ._checks import check_alpha, check_input, check_verbose, is_logical
from ._stats import em_norm, pchisq_upper, quiet_fp, r_solve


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
    missing_patterns : int
        Number of distinct missing-data patterns.
    alpha, verbose
        The arguments used.
    """

    verdict: str
    statistic: float
    degrees_freedom: int | None
    p_value: float
    missing_patterns: int | None
    alpha: float
    verbose: bool = False

    def summary(self, verbose: bool | None = None) -> str:
        """The printed report. `verbose` defaults to the value used in the call."""
        verbose = self.verbose if verbose is None else verbose
        lines = [*fmt.wrap(self.verdict), ""]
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


@quiet_fp
def little_test(y: np.ndarray):
    """Little's d² (equation 5 of Little 1988), degrees of freedom, patterns."""
    n, p = y.shape
    observed = ~np.isnan(y)
    mu, sigma = em_norm(y)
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


def mcar(data, alpha: float = 0.05, verbose: bool = False) -> McarResult:
    """Little's test of whether missing data are missing completely at random.

    Prints one verdict:

    * "Evidence the data are not MCAR": the recorded values differ between
      rows with and without missing values.
    * "No evidence against MCAR". This does not prove MCAR.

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
        Significance level, default 0.05.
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
    No evidence against MCAR (this does not prove MCAR).
    ...
    """
    df = check_input(data)
    check_alpha(alpha)
    check_verbose(verbose)
    y, encoded = data_matrix(df)
    if encoded:
        warnings.warn(
            "Non-numeric columns encoded as integers - verify interpretable.",
            UserWarning,
            stacklevel=2,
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
            stacklevel=2,
        )
        y = y[:, [not k for k in constant]]
    if y.shape[1] == 0 or not np.isnan(y).any():
        nan = float("nan")
        return McarResult(
            verdict=fmt.mcar_verdict(nan, alpha),
            statistic=nan,
            degrees_freedom=None,
            p_value=nan,
            missing_patterns=None,
            alpha=alpha,
            verbose=bool(verbose),
        )
    d2, dof, patterns = little_test(y)
    p_value = pchisq_upper(d2, dof)
    return McarResult(
        verdict=fmt.mcar_verdict(p_value, alpha),
        statistic=d2,
        degrees_freedom=int(dof),
        p_value=p_value,
        missing_patterns=int(patterns),
        alpha=alpha,
        verbose=bool(verbose),
    )
