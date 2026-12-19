"""Best guess for data larger than the learned model was trained on: split
each column with gaps into small pieces and average the model's answers.
A port of R's pieces.R.

For each column with gaps, missr takes PIECE_SIZE["reps"] random pieces. Each
piece has, from the rows where the question was asked:

* up to 2,000 rows drawn at random (more when gaps are rare, so a piece holds
  about 25 of them; at most 5,000);
* the 3 fully recorded columns most linked to the column's gaps, always, so
  the columns most likely to drive them are never left out (Collins, Schafer
  & Kam 2001 warn that leaving out a cause of the gaps can make MAR look like
  MNAR);
* 6 other fully recorded columns drawn at random;
* 2 other columns with gaps drawn at random, for the cross check.

A model trained on such pieces of made-up questionnaires gives each piece
probabilities of MCAR, MAR and MNAR, and they are averaged. Averaging over
random sets of columns follows the PKLM test (Spohn, Naef, Michel &
Meinshausen 2025, Psychometrika), which does this to test MCAR in data with
many columns.

The pieces are drawn with R's own random number generator and the same fixed
seeds as the R package, so both give the same pieces and the same answer,
every time. NumPy's global random state is not touched.
"""

from __future__ import annotations

import math

import numpy as np
import pandas as pd

from . import _format as fmt
from . import _model_pieces
from ._checks import Prepared, prepare_data
from ._gaps import fmt_count
from ._likely import (
    MECHANISMS,
    MODEL_RANGE_TEXT,
    _fit,
    column_features,
    column_numbers,
    lr_test_p,
    predict_mechanism,
)
from ._mar import build_design

PIECE_SIZE = {
    "rows": 2000, "max_rows": 5000, "gaps": 25, "keep": 3, "n_cov": 9,
    "other": 2, "reps": 5,
}  # fmt: skip

# From pieces, a column is called MNAR only when its averaged probability is
# at least this. Tested on 1,179 columns of 200 made-up questionnaires and
# 240 of a real questionnaire with gaps added: at 50% about 1 in 20 columns
# that were not MNAR were called MNAR, so in a questionnaire with 100 columns
# some would be; at 80%, about 1 in 950 were, and 66 of the 67 columns called
# MNAR were MNAR, but only 14% of MNAR columns were found.
PIECES_MNAR_BAR = 0.8


class RRandom:
    """R's default random numbers (Mersenne-Twister, Rejection sampling), as
    after set.seed(seed): the same draws as R's sample.int()."""

    _I2_32M1 = 2.328306437080797e-10

    def __init__(self, seed: int):
        s = seed & 0xFFFFFFFF
        for _ in range(50):
            s = (69069 * s + 1) & 0xFFFFFFFF
        key = []
        for _ in range(625):
            s = (69069 * s + 1) & 0xFFFFFFFF
            key.append(s)
        # key[0] is R's position in the state; set.seed() resets it to 624.
        self._bg = np.random.MT19937()
        self._bg.state = {
            "bit_generator": "MT19937",
            "state": {"key": np.array(key[1:], dtype=np.uint32), "pos": 624},
        }
        self._buf = np.empty(0, dtype=np.uint64)
        self._i = 0

    def unif(self) -> float:
        if self._i >= len(self._buf):
            self._buf = self._bg.random_raw(1024)
            self._i = 0
        x = float(self._buf[self._i]) * 2.3283064365386963e-10
        self._i += 1
        if x <= 0.0:
            return 0.5 * self._I2_32M1
        if 1.0 - x <= 0.0:
            return 1.0 - 0.5 * self._I2_32M1
        return x

    def _rbits(self, bits: int) -> int:
        v = 0
        for _ in range(0, bits + 1, 16):
            v = 65536 * v + int(math.floor(self.unif() * 65536))
        return v & ((1 << bits) - 1)

    def unif_index(self, n: int) -> int:
        if n <= 0:
            return 0
        bits = int(math.ceil(math.log2(n)))
        while True:
            dv = self._rbits(bits)
            if dv < n:
                return dv

    def sample_int(self, n: int, size: int) -> list[int]:
        """sample.int(n, size): `size` of 0, ..., n - 1 without replacement."""
        x = list(range(n))
        out = []
        for _ in range(size):
            j = self.unif_index(n)
            out.append(x[j])
            n -= 1
            x[j] = x[n]
        return out


def linked_order(miss: np.ndarray, prep: Prepared, cols: list) -> list:
    """The fully recorded columns from most to least linked to `miss`
    (likelihood ratio test of missingness on each column alone)."""
    d = miss.astype(float)
    null = _fit(np.ones((len(d), 1)), d)
    p = []
    for col in cols:
        X = build_design(prep, [col], spline_df=0)
        p.append(math.nan if X.shape[1] < 2 else lr_test_p(null, _fit(X, d)))
    # R's order(p, na.last = TRUE): stable, missing last.
    idx = sorted(range(len(cols)), key=lambda i: (math.isnan(p[i]), 0 if math.isnan(p[i]) else p[i]))
    return [cols[i] for i in idx]


def _classifiable(prep: Prepared, z) -> bool:
    if prep.kinds[z] == "numeric":
        x = prep.values[z]
        return bool(np.isnan(x).any() and not np.isnan(x).all())
    if prep.kinds[z] == "categorical":
        cat = prep.values[z]
        codes = np.asarray(cat.codes)
        return len(cat.remove_unused_categories().categories) == 2 and bool(
            (codes < 0).any() and not (codes < 0).all()
        )
    return False


def column_pieces(g, prep: Prepared, rows, rng: RRandom, reps: int = PIECE_SIZE["reps"]):
    """The pieces of column `g`: a list of small data frames, each with `g`
    (as numbers), its covariates and other columns with gaps. `rows`: where
    `g` was asked (None for all rows). None if `g` can't be classified."""
    pg = prep.subset(rows)
    y = column_numbers(pg, g)
    if y is None:
        return None
    miss = np.isnan(y)
    if miss.sum() < 5:
        return None
    n = len(y)
    ordered = linked_order(miss, pg, pg.complete)
    keep = ordered[: PIECE_SIZE["keep"]]
    rest = [c for c in pg.complete if c not in keep]
    others = [z for z in prep.gappy if z != g and _classifiable(pg, z)]
    size = min(
        n,
        PIECE_SIZE["max_rows"],
        max(PIECE_SIZE["rows"], math.ceil(PIECE_SIZE["gaps"] * n / miss.sum())),
    )
    pieces = []
    for _ in range(reps):
        k_rest = min(len(rest), PIECE_SIZE["n_cov"] - len(keep))
        cols = keep + [rest[i] for i in rng.sample_int(len(rest), k_rest)]
        k_other = min(len(others), PIECE_SIZE["other"])
        cols += [others[i] for i in rng.sample_int(len(others), k_other)]
        take = np.array(rng.sample_int(n, size)) if size < n else np.arange(n)
        piece = {g: y[take]}
        for c in cols:
            piece[c] = pg.values[c][take]
        piece = pd.DataFrame(piece)
        if np.isnan(piece[g].to_numpy(dtype=float)).sum() >= 5:
            pieces.append(piece)
    return pieces


def piece_features(piece: pd.DataFrame, g):
    """Features of column `g` in one piece (a dict), or None."""
    try:
        prep = prepare_data(piece)
        X_lin = build_design(prep, prep.complete, spline_df=0)
        X_spl = build_design(prep, prep.complete, spline_df=3)
        return column_features(np.asarray(prep.values[g], dtype=float), g, prep, X_lin, X_spl)
    except Exception:  # noqa: BLE001 - mirrors R's tryCatch
        return None


def pieces_mechanism(df: pd.DataFrame, asked: dict | None = None, model=_model_pieces):
    """Averaged probabilities of MCAR, MAR and MNAR for every column with gaps
    that can be classified, from the pieces model: a DataFrame with a row per
    column and a column "spread", the largest standard deviation across
    pieces of the three probabilities. None if no column can be classified."""
    asked = asked or {}
    prep = prepare_data(df)
    rows, spread = {}, {}
    for i, g in enumerate(prep.gappy, start=1):
        rng = RRandom(20240 + i)
        pieces = column_pieces(g, prep, asked.get(g), rng)
        if not pieces:
            continue
        feats = [f for f in (piece_features(pc, g) for pc in pieces) if f is not None]
        if not feats:
            continue
        p = predict_mechanism(pd.DataFrame(feats), model)
        rows[g] = p.mean(axis=0)
        spread[g] = float(p.std(axis=0, ddof=1).max()) if len(p) > 1 else math.nan
    if not rows:
        return None
    out = pd.DataFrame.from_dict(rows, orient="index", columns=MECHANISMS)
    out["spread"] = pd.Series(spread)
    return out


def pieces_lines(over: list, leaning: list | None = None) -> list[str]:
    """What missr assumed when it guessed from pieces: `over`, how the data
    go beyond the main model's limits; `leaning`, columns whose MNAR
    probability was highest but below the bar."""

    def wrap(s):
        return fmt.wrap(s, indent="  ", exdent="    ")

    bar = fmt.fmt_pct(PIECES_MNAR_BAR)[0]
    out = wrap(
        f"- Best guess from pieces: {MODEL_RANGE_TEXT} Your data has "
        f"{fmt.and_list(over)}. So for each column with gaps missr took "
        f"{PIECE_SIZE['reps']} random pieces of about {fmt_count(PIECE_SIZE['rows'])} "
        f"rows, each with the {PIECE_SIZE['keep']} fully recorded columns most "
        f"linked to its gaps, {PIECE_SIZE['n_cov'] - PIECE_SIZE['keep']} others at "
        f"random and {PIECE_SIZE['other']} other columns with gaps, and averaged "
        "the answers of a second model trained on such pieces of made-up "
        "questionnaires (averaging over random sets of columns, as the PKLM test "
        "of Spohn et al. 2025 does)."
    )
    out += wrap(
        "- MNAR only when clear: a column is called MNAR only when its averaged "
        f"probability is at least {bar}. Tested on made-up questionnaires and a "
        "real one with gaps added, a column called MNAR this way was MNAR 98% of "
        "the time, but only about 1 in 7 MNAR columns was found; the others came "
        "out as MAR or MCAR. So MAR or MCAR here means no column is clearly MNAR, "
        "not that none is."
    )
    if leaning:
        out += wrap(
            f"- Leaning MNAR, below {bar}: "
            f"{fmt.backtick_some(leaning, fmt.MAX_LISTED)} (probabilities in `columns`)."
        )
    return out
