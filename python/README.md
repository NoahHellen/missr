# missr

[![PyPI](https://img.shields.io/pypi/v/missr)](https://pypi.org/project/missr/)
[![CRAN status](https://www.r-pkg.org/badges/version/missr)](https://cran.r-project.org/package=missr)

missr tells you how your data went missing, in plain English: missing
completely at random (MCAR), missing at random (MAR), or missing not at
random (MNAR).

This is the Python version of the [missr R package](https://cran.r-project.org/package=missr).
It runs the same tests and gives the same answers.

## Install

```sh
uv add missr
# or
pip install missr
```

## Use

Give `missr()` a pandas DataFrame with missing values:

```python
from missr import missr, load_dataset

missr(load_dataset("healthcheck"))
#> Not MCAR, consistent with MAR: the recorded values differ between rows with
#> and without missing values, but there is no evidence of MNAR (this does not
#> prove MAR).
#> ...
```

It answers with one of:

| Verdict | What it means |
|---|---|
| Consistent with MCAR | Nothing links the gaps to the data. |
| Not MCAR, consistent with MAR | The gaps are linked to values you recorded, but not to the missing values themselves. |
| Evidence of MNAR | Whether a value is missing seems to depend on the missing value itself. |

To make the MNAR check much more reliable, name an *instrument*: a fully
recorded column that's linked to the column with gaps but doesn't affect
whether it goes missing, such as the same measurement from last year.

```python
res = missr(load_dataset("companydata"),
            instrument={"employees": "employees_last_year"})
res.mechanism        # 'MNAR'
res.verdict          # the plain-English verdict
res.mar.tests        # a DataFrame of every test
```

Add `verbose=True` (or call `res.summary(verbose=True)`) to see the
statistics behind the verdict. You can also run the individual tests:

- `mcar(df)`: Little's (1988) test of MCAR.
- `mar(df)` / `mnar(df)`: the score test of Wang, Lu & Liu (2023), plus an
  instrument test after Breunig (2019) when you name an instrument.

## Datasets

- `load_dataset(name)`: the example datasets `animalhealth`, `companydata`,
  `healthcheck`, `pollutionlevels` and `testscores` (see `list_datasets()`).
- `load_benchmarks()`: 60 real datasets with values removed by a known
  rule (20 each MCAR, MAR and MNAR), each with a valid instrument.

## Learn more

- [Full documentation](https://noahhellen.github.io/missr/) (written for the
  R package; the methods and verdicts are the same)
- [Source code](https://github.com/NoahHellen/missr)
