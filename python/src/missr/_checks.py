"""Input checks and data preparation shared by mcar(), mar(), mnar() and missr()."""

from __future__ import annotations

import math
import numbers
from collections.abc import Mapping
from dataclasses import dataclass, field

import numpy as np
import pandas as pd


def as_dataframe(data) -> pd.DataFrame:
    """Return `data` as a pandas DataFrame, or raise TypeError."""
    if isinstance(data, pd.DataFrame):
        df = data
    else:
        # polars, pyarrow and friends.
        to_pandas = getattr(data, "to_pandas", None)
        df = to_pandas() if callable(to_pandas) else None
        if not isinstance(df, pd.DataFrame):
            raise TypeError("Expected a data frame (a pandas DataFrame).")
    if df.columns.has_duplicates:
        raise ValueError("Column names must be unique.")
    return df


def check_input(data) -> pd.DataFrame:
    df = as_dataframe(data)
    if not df.isna().to_numpy().any():
        raise ValueError("There is no missing data in this dataset.")
    return df


def check_alpha(alpha) -> None:
    ok = (
        isinstance(alpha, numbers.Real)
        and not isinstance(alpha, (bool, np.bool_))
        and math.isfinite(alpha)
        and 0 < alpha < 1
    )
    if not ok:
        raise ValueError("`alpha` must be a single number between 0 and 1.")


def check_model(model) -> None:
    if not isinstance(model, (bool, np.bool_)):
        raise ValueError("`model` must be True or False.")


def check_verbose(verbose) -> None:
    if not isinstance(verbose, (bool, np.bool_)):
        raise ValueError("`verbose` must be True or False.")


# Column types ---------------------------------------------------------------


def is_logical(s: pd.Series) -> bool:
    if pd.api.types.is_bool_dtype(s):
        return True
    if pd.api.types.is_object_dtype(s):
        values = s.dropna()
        return len(values) > 0 and all(isinstance(v, (bool, np.bool_)) for v in values)
    return False


def column_kind(s: pd.Series) -> str:
    """'numeric', 'categorical' or 'other' (R: numeric, factor, anything else).

    Logical and text columns are treated as categories, as R's factor().
    """
    if is_logical(s):
        return "categorical"
    if pd.api.types.is_numeric_dtype(s) and not pd.api.types.is_complex_dtype(s):
        return "numeric"
    if (
        isinstance(s.dtype, pd.CategoricalDtype)
        or pd.api.types.is_object_dtype(s)
        or pd.api.types.is_string_dtype(s)
    ):
        return "categorical"
    return "other"


def numeric_values(s: pd.Series) -> np.ndarray:
    return s.to_numpy(dtype=float, na_value=np.nan)


def categorical_values(s: pd.Series) -> pd.Categorical:
    if is_logical(s):
        # R: factor(<logical>) has levels FALSE, TRUE.
        return pd.Categorical(s.map(lambda v: v if pd.isna(v) else bool(v)), categories=[False, True])
    if isinstance(s.dtype, pd.CategoricalDtype):
        return pd.Categorical(s)
    return pd.Categorical(s.astype(object).where(s.notna(), None))


@dataclass
class Prepared:
    """Data split into columns with gaps ("gappy") and fully recorded ones."""

    columns: list
    kinds: dict
    values: dict  # numeric -> float ndarray; categorical -> pd.Categorical
    gappy: list = field(default_factory=list)
    complete: list = field(default_factory=list)

    @property
    def n(self) -> int:
        return len(next(iter(self.values.values()))) if self.values else 0


def prepare_data(df: pd.DataFrame) -> Prepared:
    columns = list(df.columns)
    kinds, values = {}, {}
    for col in columns:
        s = df[col]
        kind = column_kind(s)
        kinds[col] = kind
        if kind == "numeric":
            values[col] = numeric_values(s)
        elif kind == "categorical":
            values[col] = categorical_values(s)
        else:
            values[col] = s.to_numpy()
    has_na = df.isna().any(axis=0)
    gappy = [c for c in columns if has_na[c]]
    complete = [c for c in columns if not has_na[c]]
    return Prepared(columns, kinds, values, gappy, complete)


def _bt(cols) -> str:
    return ", ".join(f"`{c}`" for c in cols)


def check_instrument(instrument, prep: Prepared) -> dict:
    if instrument is None:
        return {}
    if isinstance(instrument, pd.Series):
        instrument = instrument.to_dict()
    if not isinstance(instrument, Mapping) or any(
        v is None or (isinstance(v, float) and math.isnan(v)) for v in instrument.values()
    ):
        raise TypeError(
            "`instrument` must be a dict, e.g. "
            '`instrument={"employees": "employees_last_year"}`.'
        )
    instrument = dict(instrument)
    bad_keys = [k for k in instrument if k not in prep.gappy]
    if bad_keys:
        raise ValueError(
            "`instrument` keys must be columns with missing values. "
            f"Not a column with missing values: {_bt(bad_keys)}."
        )
    bad_values = [v for v in instrument.values() if v not in prep.complete]
    if bad_values:
        raise ValueError(
            "An instrument must be a fully recorded column (no missing values). "
            f"Not fully recorded or not found: {_bt(bad_values)}."
        )
    not_numeric = [v for v in instrument.values() if prep.kinds[v] != "numeric"]
    if not_numeric:
        raise ValueError(
            f"An instrument must be a numeric column. Not numeric: {_bt(not_numeric)}."
        )
    return instrument
