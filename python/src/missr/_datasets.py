"""Example and benchmark datasets shipped with missr."""

from __future__ import annotations

import gzip
import json
from importlib import resources

import pandas as pd

DATASETS = {
    "animalhealth": "Heart rates of various animals; `heart_rate` is MCAR (200 x 2).",
    "companydata": (
        "Company metrics (1000 x 6). `employees` is MNAR: firms with fewer employees "
        "leave it blank more often. `product_rating` is MCAR. `employees_last_year` "
        "is fully recorded and a valid instrument for `employees`."
    ),
    "healthcheck": "Health check-up metrics; MAR (200 x 5).",
    "pollutionlevels": "Pollution levels of settlements; MCAR (200 x 4).",
    "testscores": "Students' test scores, with no missing values (200 x 2).",
}


def _data_file(name: str):
    return resources.files("missr").joinpath("data", name)


def list_datasets() -> dict:
    """Names and one-line descriptions of the example datasets."""
    return dict(DATASETS)


def load_dataset(name: str) -> pd.DataFrame:
    """Load an example dataset by name.

    Available: ``animalhealth`` (MCAR), ``companydata`` (MNAR, with an
    instrument), ``healthcheck`` (MAR), ``pollutionlevels`` (MCAR) and
    ``testscores`` (no missing values). See :func:`list_datasets`.

    >>> from missr import load_dataset
    >>> load_dataset("healthcheck").shape
    (200, 5)
    """
    if name not in DATASETS:
        raise ValueError(f"Unknown dataset {name!r}. Available: {', '.join(DATASETS)}.")
    with _data_file(f"{name}.csv").open("rb") as f:
        return pd.read_csv(f)


def load_benchmarks() -> pd.DataFrame:
    """Sixty benchmark datasets with a known missing data mechanism.

    Twenty each of MCAR, MAR and MNAR. Each is a real, complete dataset
    (``quakes`` from R's datasets package, ``Boston`` and ``nlschools`` from
    R's MASS package) with values removed by a known rule, so the true
    mechanism is certain. Under MCAR every row is equally likely to lose its
    value; under MAR the chance follows a logistic curve in a fully recorded
    column; under MNAR it follows a logistic curve in the value itself (slope
    2 per standard deviation, so the MNAR datasets are clear-cut).

    Each dataset also names a valid instrument for its column(s) with gaps.
    With it, :func:`mar` catches every MNAR dataset; without it, about half.

    Returns
    -------
    pandas.DataFrame
        One row per dataset with columns ``id``, ``mechanism`` (the true
        mechanism), ``source``, ``gappy`` (the column(s) given missing values),
        ``rule``, ``seed``, ``instrument`` (a dict, ready to pass to
        :func:`mar`) and ``data`` (the dataset itself, a DataFrame).

    >>> from missr import load_benchmarks, mar
    >>> b = load_benchmarks()
    >>> row = b[b["id"] == "mnar_quakes_01"].iloc[0]
    >>> mar(row["data"], instrument=row["instrument"]).result
    'evidence_of_mnar'
    """
    with _data_file("benchmarks.json").open("rb") as f:
        meta = json.load(f)
    by_source = {}
    for source in sorted({m["source"] for m in meta}):
        with _data_file(f"benchmarks_{source}.csv.gz").open("rb") as raw:
            with gzip.open(raw) as f:
                by_source[source] = pd.read_csv(f)
    rows = []
    for m in meta:
        frame = by_source[m["source"]]
        data = frame.loc[frame["id"] == m["id"], m["columns"]].reset_index(drop=True)
        rows.append(
            {
                "id": m["id"],
                "mechanism": m["mechanism"],
                "source": m["source"],
                "gappy": m["gappy"],
                "rule": m["rule"],
                "seed": m["seed"],
                "instrument": dict(m["instrument"]),
                "data": data,
            }
        )
    return pd.DataFrame(rows)
