"""Numerical building blocks, written to match the R functions missr uses.

* `select_columns()` / `lsfit()`: R's LINPACK QR (dqrdc2) rank detection, as in
  `qr()`, `lm.fit()` and `glm.fit()`.
* `glm_binomial()`: R's `glm.fit(family = binomial())` IRLS.
* `ns_basis()`: R's `splines::ns()`.
* `em_norm()`: the EM algorithm of R's norm package (`em.norm()`).
* `holm()`: `p.adjust(method = "holm")`.
"""

from __future__ import annotations

import functools

import numpy as np
from scipy import stats
from scipy.interpolate import BSpline

EPS = np.finfo(float).eps


def quiet_fp(fn):
    """Silence numpy floating-point warnings inside `fn`.

    Results are checked for non-finite values explicitly, so these warnings
    are not actionable for users. (numpy 2.1-2.2 also raises spurious ones
    from matrix products on Apple silicon.)
    """

    @functools.wraps(fn)
    def wrapper(*args, **kwargs):
        with np.errstate(divide="ignore", over="ignore", invalid="ignore", under="ignore"):
            return fn(*args, **kwargs)

    return wrapper


# Least squares with R's rank detection -------------------------------------


def select_columns(X: np.ndarray, tol: float = 1e-7) -> list[int]:
    """Columns kept by R's limited-pivoting QR (LINPACK dqrdc2).

    Columns are taken left to right. A column is dropped (pivoted to the end
    in R) when the part of it orthogonal to the columns already kept has a
    norm below `tol` times its original norm.
    """
    n, p = X.shape
    kept: list[int] = []
    Q = np.empty((n, 0))
    for j in range(p):
        if len(kept) >= n:
            break
        x = X[:, j]
        nx = np.linalg.norm(x)
        if not np.isfinite(nx) or nx == 0:
            continue
        r = x.copy()
        if kept:
            for _ in range(2):  # re-orthogonalise for stability
                r -= Q @ (Q.T @ r)
        nr = np.linalg.norm(r)
        if nr < tol * nx:
            continue
        kept.append(j)
        Q = np.column_stack([Q, r / nr])
    return kept


def lsfit(X: np.ndarray, y: np.ndarray, tol: float = 1e-7):
    """Least squares like R's lm.fit(): NaN coefficients for aliased columns."""
    kept = select_columns(X, tol)
    coef = np.full(X.shape[1], np.nan)
    if kept:
        sol, *_ = np.linalg.lstsq(X[:, kept], y, rcond=None)
        coef[kept] = sol
    return coef, len(kept)


# Logistic regression (R's glm.fit with binomial family) --------------------

_THRESH = 30.0
_MTHRESH = -30.0
_INVEPS = 1.0 / EPS


def _linkinv(eta):
    tmp = np.where(
        eta < _MTHRESH,
        EPS,
        np.where(eta > _THRESH, _INVEPS, np.exp(np.clip(eta, _MTHRESH, _THRESH))),
    )
    return tmp / (1.0 + tmp)


def _mu_eta(eta):
    e = np.exp(np.clip(eta, _MTHRESH, _THRESH))
    out = e / (1.0 + e) ** 2
    return np.where((eta > _THRESH) | (eta < _MTHRESH), EPS, out)


def _deviance(y, mu):
    return float(np.sum(np.where(y == 1, -2.0 * np.log(mu), -2.0 * np.log(1.0 - mu))))


_PROBIT_THRESH = -stats.norm.ppf(EPS)


def _probit_linkinv(eta):
    return stats.norm.cdf(np.clip(eta, -_PROBIT_THRESH, _PROBIT_THRESH))


def _probit_mu_eta(eta):
    return np.maximum(stats.norm.pdf(eta), EPS)


def glm_binomial(
    X: np.ndarray, y: np.ndarray, maxit: int = 25, epsilon: float = 1e-8, link: str = "logit"
):
    """Fit a binomial regression of 0/1 `y` on `X` by IRLS, as R's glm.fit().

    `link` is "logit" (R's binomial()) or "probit" (binomial("probit")).
    Returns a dict with `coef` (NaN for aliased columns), `fitted`,
    `deviance`, `rank` and `converged`.
    """
    if link == "logit":
        linkinv, mu_eta_fn = _linkinv, _mu_eta
        linkfun = lambda m: np.log(m / (1.0 - m))  # noqa: E731
    elif link == "probit":
        linkinv, mu_eta_fn, linkfun = _probit_linkinv, _probit_mu_eta, stats.norm.ppf
    else:
        raise ValueError(f"Unknown link: {link}")
    y = np.asarray(y, dtype=float)
    n, p = X.shape
    mustart = (y + 0.5) / 2.0
    eta = linkfun(mustart)
    mu = linkinv(eta)
    devold = _deviance(y, mu)
    start = np.zeros(p)
    conv = False
    kept: list[int] = []
    dev = devold
    tol = min(1e-7, epsilon / 1000)
    for _ in range(maxit):
        mu_eta = mu_eta_fn(eta)
        z = eta + (y - mu) / mu_eta
        w = np.sqrt(mu_eta**2 / (mu * (1.0 - mu)))
        Xw = X * w[:, None]
        kept = select_columns(Xw, tol)
        coef = np.zeros(p)
        if kept:
            sol, *_ = np.linalg.lstsq(Xw[:, kept], z * w, rcond=None)
            coef[kept] = sol
        if not np.all(np.isfinite(coef)):
            break
        start = coef
        eta = X @ start
        mu = linkinv(eta)
        dev = _deviance(y, mu)
        if abs(dev - devold) / (abs(dev) + 0.1) < epsilon:
            conv = True
            break
        devold = dev
    coef = start.copy()
    dropped = np.setdiff1d(np.arange(p), kept)
    coef[dropped] = np.nan
    return {
        "coef": coef,
        "fitted": mu,
        "deviance": dev,
        "rank": len(kept),
        "converged": conv,
    }


# Natural cubic splines (R's splines::ns) ------------------------------------


def ns_basis(x: np.ndarray, df: int = 3):
    """Natural cubic spline basis as R's `splines::ns(x, df)` (no intercept).

    Returns None where R's ns() raises an error (interior knots all at a
    boundary). Built exactly as R does: B-splines with the second derivative
    constrained to zero at both boundary knots.
    """
    x = np.asarray(x, dtype=float)
    n_inner = df - 1
    probs = np.linspace(0.0, 1.0, n_inner + 2)[1:-1]
    knots = np.sort(np.quantile(x, probs))  # type 7, as R's quantile()
    lo, hi = float(np.min(x)), float(np.max(x))
    if lo == hi:
        return None
    # As R: interior knots that match a boundary knot are shoved inside, and
    # it is an error if they all do.
    if n_inner > 0:
        at_lo, at_hi = knots == lo, knots == hi
        if at_lo.all() or at_hi.all():
            return None
        if at_lo.any():
            knots[at_lo] += (knots[~at_lo].min() - lo) / 8
        if at_hi.any():
            knots[at_hi] -= (hi - knots[~at_hi].max()) / 8
        knots = np.sort(knots)
    t = np.concatenate([[lo] * 4, knots, [hi] * 4])
    nb = len(t) - 4
    spl = BSpline(t, np.eye(nb), 3, extrapolate=True)
    basis = spl(x)
    const = np.vstack([_second_derivative(spl, lo, t[4]), _second_derivative(spl, hi, t[-5])])
    basis, const = basis[:, 1:], const[:, 1:]  # intercept = FALSE
    q, _ = np.linalg.qr(const.T, mode="complete")
    out = basis @ q[:, 2:]
    if not np.all(np.isfinite(out)):
        return None
    return out


def _second_derivative(spl: BSpline, at: float, other: float) -> np.ndarray:
    """Second derivative of every basis function at the boundary knot `at`.

    Each basis function is a single cubic between `at` and the nearest other
    knot, `other`, so it is recovered exactly from four points there. (Unlike
    BSpline.derivative(), this works when interior knots are repeated.)
    """
    h = other - at
    u = np.array([0.0, 1 / 3, 2 / 3, 1.0])
    vals = spl(at + u * h)  # (4, nb)
    coef = np.linalg.solve(np.vander(u, 4, increasing=True), vals)
    return 2.0 * coef[2] / h**2


# Linear algebra --------------------------------------------------------------


def r_solve(A: np.ndarray, b: np.ndarray | None = None):
    """np.linalg.solve, but None where R's solve() would call A singular."""
    A = np.asarray(A, dtype=float)
    try:
        if A.size and 1.0 / np.linalg.cond(A, 1) < EPS:
            return None
        return np.linalg.solve(A, np.eye(A.shape[0]) if b is None else b)
    except (np.linalg.LinAlgError, ZeroDivisionError, FloatingPointError):
        return None


def cor(a: np.ndarray, b: np.ndarray) -> float:
    """Pearson correlation; NaN when either has no variance (as R's cor())."""
    if len(a) < 2:
        return float("nan")
    a = a - a.mean()
    b = b - b.mean()
    den = np.sqrt((a @ a) * (b @ b))
    return float(a @ b / den) if den > 0 else float("nan")


def holm(p: np.ndarray) -> np.ndarray:
    p = np.asarray(p, dtype=float)
    n = len(p)
    if n == 0:
        return p
    o = np.argsort(p, kind="stable")
    adj = np.minimum(1.0, np.maximum.accumulate((n - np.arange(n)) * p[o]))
    out = np.empty(n)
    out[o] = adj
    return out


def power_chisq(df: float, ncp: float, alpha: float) -> float:
    """Chance a chi-squared test at level `alpha` rejects when the statistic is
    noncentral chi-squared with `df` and noncentrality `ncp`. R's
    pchisq(qchisq(1 - alpha, df), df, ncp = ncp, lower.tail = FALSE)."""
    if not np.isfinite(df) or df < 1 or not np.isfinite(ncp) or ncp < 0:
        return float("nan")
    crit = stats.chi2.ppf(1.0 - alpha, df)
    if ncp == 0:
        return float(stats.chi2.sf(crit, df))
    return float(stats.ncx2.sf(crit, df, ncp))


def pchisq_upper(x: float, df: float) -> float:
    """R's pchisq(x, df, lower.tail = FALSE), including df = 0."""
    if not np.isfinite(x) or not np.isfinite(df) or df < 0:
        return float("nan")
    if df == 0:
        return 0.0 if x > 0 else 1.0
    return float(stats.chi2.sf(x, df))


# EM for the multivariate normal (R's norm package) -------------------------


def em_norm(X: np.ndarray, maxits: int = 1000, criterion: float = 1e-4):
    """Maximum likelihood mean and covariance of incomplete normal data.

    Follows norm::prelim.norm() and norm::em.norm(): the data are first
    centred and scaled column by column; EM starts from mean 0 and identity
    covariance and stops when no parameter (on the scaled data) changes by
    more than `criterion`.
    """
    n, p = X.shape
    obs = ~np.isnan(X)
    xbar = np.zeros(p)
    sdv = np.ones(p)
    Z = X.copy()
    for j in range(p):
        v = X[obs[:, j], j]
        count = v.size
        if count > 0:
            s1, s2 = v.sum(), (v**2).sum()
            xbar[j] = s1 / count
            var = (s2 - s1**2 / count) / count
            sd = np.sqrt(var) if var > 0 else 0.0
            Z[:, j] = X[:, j] - xbar[j]
            if sd > 0:
                Z[:, j] /= sd
                sdv[j] = sd

    keys, inverse = np.unique(obs, axis=0, return_inverse=True)
    inverse = np.asarray(inverse).ravel()
    patterns = []
    for k, key in enumerate(keys):
        rows = inverse == k
        o = np.flatnonzero(key)
        m = np.flatnonzero(~key)
        patterns.append((o, m, Z[np.ix_(rows, o)], int(rows.sum())))

    mu = np.zeros(p)
    sigma = np.eye(p)
    for _ in range(maxits):
        t1 = np.zeros(p)
        t2 = np.zeros((p, p))
        for o, m, Zo, cnt in patterns:
            xhat = np.zeros((cnt, p))
            xhat[:, o] = Zo
            if m.size:
                cond = np.zeros((p, p))
                if o.size:
                    B = np.linalg.solve(sigma[np.ix_(o, o)], sigma[np.ix_(o, m)])
                    xhat[:, m] = mu[m] + (Zo - mu[o]) @ B
                    cond[np.ix_(m, m)] = sigma[np.ix_(m, m)] - sigma[np.ix_(m, o)] @ B
                else:
                    xhat[:, m] = mu[m]
                    cond[np.ix_(m, m)] = sigma[np.ix_(m, m)]
                t2 += cnt * cond
            t1 += xhat.sum(axis=0)
            t2 += xhat.T @ xhat
        new_mu = t1 / n
        new_sigma = t2 / n - np.outer(new_mu, new_mu)
        change = max(np.max(np.abs(new_mu - mu)), np.max(np.abs(new_sigma - sigma)))
        mu, sigma = new_mu, new_sigma
        if change <= criterion:
            break

    return mu * sdv + xbar, sigma * np.outer(sdv, sdv)
