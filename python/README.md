# missr

[![PyPI](https://img.shields.io/pypi/v/missr)](https://pypi.org/project/missr/)
[![CRAN status](https://www.r-pkg.org/badges/version/missr)](https://cran.r-project.org/package=missr)

missr tells you how your data went missing: missing completely at
random (MCAR), missing at random (MAR), or missing not at random (MNAR).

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
#> Not MCAR, but can't tell whether it is MAR or MNAR. The MNAR check found
#> nothing, but it isn't strong enough here to rule MNAR out.
#> ...
#> What would help:
#> - An instrument for `rbc`. An instrument is a fully recorded column that is
#>   linked to the column with gaps but doesn't itself affect whether values
#>   go missing. For example, last year's staff count is an instrument for
#>   this year's.
```

missr only names a mechanism when it is confident. Otherwise it says it
can't tell, and what would help:

| Verdict | What it means |
|---|---|
| MCAR, MAR or MNAR (confident) | missr is confident in this answer. |
| Not MCAR, but can't tell whether it is MAR or MNAR | The gaps aren't random. An instrument would tell MAR from MNAR. |
| The gaps look random (MCAR), but this isn't certain | No test found a problem, but gaps that depend on the missing values themselves can look random. An instrument would check. |
| Not enough data to tell | Too few rows for the tests to find a difference. More rows would help. |

Without an instrument, missr can't tell MAR from MNAR, so name one if you
can. An *instrument* is a fully recorded column that's linked to the column
with gaps but doesn't affect whether it goes missing, such as the same
measurement from last year.

```python
res = missr(load_dataset("companydata"),
            instrument={"employees": "employees_last_year"})
res.mechanism        # 'MNAR' (None when missr can't tell)
res.verdict          # the verdict
res.next_steps       # what would help, when missr can't tell
res.mar.tests        # a DataFrame of every test
```

### A best guess (experimental)

When missr can't tell, add `model=True` for a best guess from a model
learned on thousands of datasets with known mechanisms:

```python
res = missr(load_dataset("companydata"), model=True)
res.mechanism        # 'MNAR'
res.probability      # 0.66, its estimated probability
res.columns          # per column with gaps: probabilities, and the reason
```

It says why, in terms of the data: here, going by the other columns, the
missing values of `employees` would be lower than the recorded ones, so low
values seem to be the ones going missing. A best guess is never called
confident: the data alone can't tell MAR from
MNAR for certain. On 1,800 test datasets made by removing values, under
known rules, from 16 real datasets the model never saw, it was right 75% of
the time, and answers given at over 90% were right 92% of the time:

| Right, 1,800 held-out datasets, no instrument | MCAR | MAR | MNAR | All |
|---|---|---|---|---|
| missr 2.1.0 | 88% | 64% | 38% | 61% |
| missr 2.3.0, `model=True` | 82% | 74% | 70% | 75% |

It is experimental because it was checked on simulated gaps in real data,
not yet on real gaps.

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
