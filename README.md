# missr <img src="r/man/figures/logo.png" align="right" height="138" alt="missr logo" />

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
#> Not MCAR, consistent with MAR: the recorded values differ between rows with
#> and without missing values, but there is no evidence of MNAR (this does not
#> prove MAR).
```

Python (with a pandas DataFrame):

```python
from missr import missr, load_dataset

missr(load_dataset("healthcheck"))
#> Not MCAR, consistent with MAR: the recorded values differ between rows with
#> and without missing values, but there is no evidence of MNAR (this does not
#> prove MAR).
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

```r
missr(companydata, instrument = c(employees = "employees_last_year"))
```

```python
missr(load_dataset("companydata"), instrument={"employees": "employees_last_year"})
```

Add `verbose = TRUE` (R) or `verbose=True` (Python) to see the statistics
behind the verdict. You can also run the individual tests with `mcar()` and
`mar()`.

## Learn more

- [Website and full documentation](https://noahhellen.github.io/missr/)
  (written for R; the methods and verdicts are the same in Python)
- R package: source in [`r/`](r/), on [CRAN](https://cran.r-project.org/package=missr)
- Python package: source in [`python/`](python/), on [PyPI](https://pypi.org/project/missr/)
