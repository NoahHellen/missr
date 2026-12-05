# missr <img src="r/man/figures/logo.png" align="right" height="138" alt="missr logo" />

[![CRAN status](https://www.r-pkg.org/badges/version/missr)](https://cran.r-project.org/package=missr)
[![Total downloads](https://cranlogs.r-pkg.org/badges/grand-total/missr?color=blue)](https://r-pkg.org/pkg/missr)
[![Monthly downloads](https://cranlogs.r-pkg.org/badges/last-month/missr?color=blue)](https://r-pkg.org/pkg/missr)
[![R-CMD-check](https://github.com/NoahHellen/missr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/NoahHellen/missr/actions/workflows/R-CMD-check.yaml)
[![Codecov test coverage](https://codecov.io/gh/NoahHellen/missr/graph/badge.svg)](https://app.codecov.io/gh/NoahHellen/missr)

missr tells you how your data went missing, in plain English: missing
completely at random (MCAR), missing at random (MAR), or missing not at
random (MNAR).

## Install

```r
install.packages("missr")
```

missr is also available for Python, with the same tests and verdicts:

```sh
uv add missr   # or: pip install missr
```

```python
from missr import missr
missr(df)
```

## Use

Give `missr()` a data frame with missing values:

```r
library(missr)

missr(healthcheck)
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

Add `verbose = TRUE` to see the statistics behind the verdict. You can also
run the individual tests with `mcar()` and `mar()`.

## Learn more

- [Website and full documentation](https://noahhellen.github.io/missr/)
- The R package source lives in [`r/`](r/), and the Python package in
  [`python/`](python/).
