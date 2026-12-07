# missr <img src="r/man/figures/logo.png" align="right" height="138" alt="missr logo" />

[![CRAN version](https://img.shields.io/cran/v/missr?label=Version&color=blue)](https://cran.r-project.org/package=missr)
[![PyPI version](https://img.shields.io/pypi/v/missr?label=PyPI&color=blue)](https://pypi.org/project/missr/)
[![R downloads](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fcranlogs.r-pkg.org%2Fdownloads%2Ftotal%2F2000-01-01%3Alast-day%2Fmissr&query=%24%5B0%5D.downloads&label=R%20downloads&color=blue)](https://r-pkg.org/pkg/missr)
[![Python downloads](https://img.shields.io/pepy/dt/missr?label=Python%20downloads&color=blue)](https://pepy.tech/project/missr)
[![codecov](https://codecov.io/gh/NoahHellen/missr/graph/badge.svg)](https://app.codecov.io/gh/NoahHellen/missr)
[![R-CMD-check](https://github.com/NoahHellen/missr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/NoahHellen/missr/actions/workflows/R-CMD-check.yaml)
[![python-tests](https://github.com/NoahHellen/missr/actions/workflows/python-tests.yaml/badge.svg)](https://github.com/NoahHellen/missr/actions/workflows/python-tests.yaml)

missr tells you how your data went missing: missing completely at
random (MCAR), missing at random (MAR), or missing not at random (MNAR).

missr is available for both R and Python. The two packages run the same
tests and give the same answers.

## Install

R, from [CRAN](https://cran.r-project.org/package=missr):

```r
install.packages("missr")
```

Python, from [PyPI](https://pypi.org/project/missr/):

```sh
uv add missr   # or: pip install missr
```

## Use

Give `missr()` a data frame with missing values.

R:

```r
library(missr)

missr(healthcheck)
#> Not MCAR, but can't tell whether it is MAR or MNAR. The MNAR check found
#> nothing, but it isn't strong enough here to rule MNAR out.
#> ...
#> What would help:
#> - An instrument for `rbc`. An instrument is a fully recorded column that is
#>   linked to the column with gaps but doesn't itself affect whether values
#>   go missing. For example, last year's staff count is an instrument for
#>   this year's.
```

Python (with a pandas DataFrame):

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

```r
missr(companydata, instrument = c(employees = "employees_last_year"))
#> MNAR in `employees` (confident): whether a value is missing depends on the
#> missing value itself.
```

```python
missr(load_dataset("companydata"), instrument={"employees": "employees_last_year"})
```

### A best guess (experimental)

When missr can't tell, add `model = TRUE` (R) or `model=True` (Python)
for a best guess from a model learned on thousands of datasets with known
mechanisms:

```r
missr(companydata, model = TRUE)
#> Probably MNAR in `employees` (estimated probability 66%): whether a value
#> is missing seems to depend on the missing value itself. Going by the
#> other columns, the missing values of `employees` would be lower than the
#> recorded ones (about 194 on average, against 274), so low values seem to
#> be the ones going missing. This is a best guess learned from thousands
#> of datasets with known mechanisms, not a proof: the data alone can't
#> settle it.
#> ...
#>   Learned model, per column:     `product_rating`: MCAR 72% (MNAR 27%, MAR 1%)
#>                                  `employees`: MNAR 66% (MAR 34%, MCAR 0%)
```

```python
res = missr(load_dataset("companydata"), model=True)
```

It says why in terms of your columns; what that means (small firms not
reporting their staff count, say) is for you to judge. A best guess is
never called confident: the data alone can't tell MAR from
MNAR for certain. On 1,800 test datasets made by removing values, under
known rules, from 16 real datasets the model never saw, it was right 75% of
the time, and answers given at over 90% were right 92% of the time:

| Right, 1,800 held-out datasets, no instrument | MCAR | MAR | MNAR | All |
|---|---|---|---|---|
| missr 2.1.0 | 88% | 64% | 38% | 61% |
| missr 2.3.0 with the model | 82% | 74% | 70% | 75% |

It is experimental because it was checked on simulated gaps in real data,
not yet on real gaps.

Add `verbose = TRUE` (R) or `verbose=True` (Python) to see the statistics
behind the verdict. You can also run the individual tests with `mcar()` and
`mar()`.

## Learn more

- [Website and full documentation](https://noahhellen.github.io/missr/)
  (written for R; the methods and verdicts are the same in Python)
- R package: source in [`r/`](r/), on [CRAN](https://cran.r-project.org/package=missr)
- Python package: source in [`python/`](python/), on [PyPI](https://pypi.org/project/missr/)
