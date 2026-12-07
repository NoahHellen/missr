
<!-- README.md is generated from README.Rmd. Please edit that file -->

# missr <img src="man/figures/logo.png" align="right" height="138" /></a>

<!-- badges: start -->

[![CRAN
status](https://www.r-pkg.org/badges/version/missr)](https://cran.r-project.org/package=missr)
[![R-CMD-check](https://github.com/NoahHellen/missr/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/NoahHellen/missr/actions/workflows/R-CMD-check.yaml)
[![Codecov test
coverage](https://codecov.io/gh/NoahHellen/missr/graph/badge.svg)](https://app.codecov.io/gh/NoahHellen/missr)
[![Lifecycle:
stable](https://img.shields.io/badge/lifecycle-stable-brightgreen.svg)](https://lifecycle.r-lib.org/articles/stages.html#stable)
[![CRAN RStudio mirror
downloads](https://cranlogs.r-pkg.org/badges/grand-total/missr?color=blue)](https://r-pkg.org/pkg/missr)
<!-- badges: end -->

missr tests how your data went missing:

- `missr()`: one call that runs the tests below and reports whether the
  data are MCAR, MAR or MNAR, when it is confident, or what would let it
  tell.
- `mcar()`: are the data missing completely at random (MCAR)?
- `mar()` / `mnar()`: are the data missing at random (MAR), or is there
  evidence they are missing not at random (MNAR)? Both names run the
  same tests.

Every function prints a short verdict. When missr can’t tell, it says so
and says what would help. Add `verbose = TRUE` to see the statistics
behind it.

## Installation

You can install missr from CRAN:

``` r
install.packages("missr")
```

Or you can install the development version on github using remotes:

``` r
# install.packages("remotes")
remotes::install_github("NoahHellen/missr")
```

## Examples

``` r
library(missr)

missr(healthcheck)
#> Not MCAR, but can't tell whether it is MAR or MNAR. The MNAR check found
#> nothing, but it isn't strong enough here to rule MNAR out.
#> 
#>   MCAR (Little's test):          no difference found, too little data (p = 0.029, power 5%)
#>   Gaps follow a recorded column: yes (smallest adjusted p = 0.0066)
#>   MNAR (score test):             no evidence of MNAR, not ruled out (smallest adjusted p = 0.31)
#> 
#> What would help:
#> - An instrument for `rbc`. An instrument is a fully recorded column that is
#>   linked to the column with gaps but doesn't itself affect whether values
#>   go missing. For example, last year's staff count is an instrument for
#>   this year's.
#>   No candidate in your data for `rbc`: consider adding one.
#> 
#> For a best guess from a learned model, use model = TRUE.
#> For the statistics behind this, use verbose = TRUE.
```

`missr()` runs `mcar()` and `mar()` for you. You can also call them on
their own:

``` r
mcar(healthcheck)
#> Not enough data to tell. Little's test found no difference between rows
#> with and without missing values, but with this few rows it would likely
#> miss one. More rows would help.
#> 
#> For the statistics behind this, use verbose = TRUE.

mar(healthcheck)
#> Can't tell whether the data are MAR or MNAR. The MNAR check found nothing,
#> but it isn't strong enough here to rule MNAR out.
#> 
#> What would help:
#> - An instrument for `rbc`. An instrument is a fully recorded column that is
#>   linked to the column with gaps but doesn't itself affect whether values
#>   go missing. For example, last year's staff count is an instrument for
#>   this year's.
#>   No candidate in your data for `rbc`: consider adding one.
#> 
#> For the statistics behind this, use verbose = TRUE.
```

`companydata` is MNAR: firms with fewer employees tend to leave
`employees` blank. Without more information missr can’t tell this from
MAR, so it suggests an *instrument*:

``` r
missr(companydata)
#> Not MCAR, but can't tell whether it is MAR or MNAR. The MNAR check found
#> nothing, but it isn't strong enough here to rule MNAR out.
#> 
#>   MCAR (Little's test):          not MCAR (p < 0.001)
#>   Gaps follow a recorded column: yes (smallest adjusted p < 0.001)
#>   MNAR (score test):             no evidence of MNAR, not ruled out (smallest adjusted p = 0.84)
#> 
#> What would help:
#> - An instrument for `product_rating` and `employees`. An instrument is a
#>   fully recorded column that is linked to the column with gaps but doesn't
#>   itself affect whether values go missing. For example, last year's staff
#>   count is an instrument for this year's.
#>   Try: missr(data, instrument = c(employees = "employees_last_year"))
#>   Only if `employees_last_year` doesn't itself affect whether `employees`
#>   is missing.
#>   No candidate in your data for `product_rating`: consider adding one.
#> 
#> For a best guess from a learned model, use model = TRUE.
#> For the statistics behind this, use verbose = TRUE.
```

An instrument is a fully recorded column that is linked to the column
with gaps but doesn’t affect whether values go missing. Here, last
year’s headcount predicts this year’s, but it’s this year’s size that
makes a firm skip the question. Naming it lets missr find the MNAR:

``` r
missr(companydata, instrument = c(employees = "employees_last_year"))
#> MNAR in `employees` (confident): whether a value is missing depends on the
#> missing value itself.
#> 
#>   MCAR (Little's test):            not MCAR (p < 0.001)
#>   Gaps follow a recorded column:   yes (smallest adjusted p < 0.001)
#>   MNAR (score + instrument tests): evidence of MNAR (smallest adjusted p < 0.001)
#> 
#> For the statistics behind this, use verbose = TRUE.
```

If your data has no such column, consider adding one, such as the same
measurement from an earlier time or another source.

## A best guess (experimental)

When missr can’t tell, `model = TRUE` adds a best guess from a model
learned on thousands of datasets with known mechanisms:

``` r
missr(companydata, model = TRUE)
#> Probably MNAR in `employees` (estimated probability 66%): whether a value
#> is missing seems to depend on the missing value itself. Going by the other
#> columns, the missing values of `employees` would be lower than the recorded
#> ones (about 194 on average, against 274), so low values seem to be the ones
#> going missing. This is a best guess learned from thousands of datasets with
#> known mechanisms, not a proof: the data alone can't settle it.
#> 
#>   MCAR (Little's test):          not MCAR (p < 0.001)
#>   Gaps follow a recorded column: yes (smallest adjusted p < 0.001)
#>   MNAR (score test):             no evidence of MNAR, not ruled out (smallest adjusted p = 0.84)
#>   Learned model, per column:     `product_rating`: MCAR 72% (MNAR 27%, MAR 1%)
#>                                  `employees`: MNAR 66% (MAR 34%, MCAR 0%)
#> 
#> What would help:
#> - An instrument for `product_rating` and `employees`. An instrument is a
#>   fully recorded column that is linked to the column with gaps but doesn't
#>   itself affect whether values go missing. For example, last year's staff
#>   count is an instrument for this year's.
#>   Try: missr(data, instrument = c(employees = "employees_last_year"))
#>   Only if `employees_last_year` doesn't itself affect whether `employees`
#>   is missing.
#>   No candidate in your data for `product_rating`: consider adding one.
#> 
#> For the statistics behind this, use verbose = TRUE.
```

It says why in terms of your columns: here, going by the other columns,
the missing values of `employees` would be lower than the recorded ones.
What that means (small firms not reporting their staff count) is for you
to judge. A best guess is never called confident: the data alone can’t
tell MAR from MNAR for certain. The model was trained on 4,500 datasets
made by removing values, under known rules, from 32 real datasets, and
tested on 1,800 datasets made from 16 other real datasets. Without an
instrument:

| Datasets right              | MCAR | MAR | MNAR | All |
|-----------------------------|------|-----|------|-----|
| missr 2.1.0                 | 88%  | 64% | 38%  | 61% |
| missr 2.3.0, `model = TRUE` | 82%  | 74% | 70%  | 75% |

When it said a mechanism had over 90% probability, it was right 92% of
the time. It is experimental because it was checked on simulated gaps in
real data, not yet on real gaps. See `?missr` for how it works and where
it is weak.

## What the verdicts mean

missr only names a mechanism when it is confident: “MCAR (confident)”,
“MAR (confident)” or “MNAR in `x` (confident)”. Otherwise it says it
can’t tell, and what would help:

- “Not MCAR, but can’t tell whether it is MAR or MNAR”: an instrument
  would tell them apart.
- “The gaps look random (MCAR), but this isn’t certain”: gaps that
  depend on the missing values themselves can look random. An instrument
  would check.
- “Not enough data to tell”: more rows would help.

Telling MAR from MNAR is impossible from the data alone, because the
evidence is in the values that are missing. So without an instrument,
missr never gives a confident MAR or MNAR. The tests and their
assumptions are explained in `?mar` and `vignette("background")`.

## Checked against known answers

`missr_benchmarks` holds 60 datasets, built from real data that ships
with R, with values removed by known rules: 20 MCAR, 20 MAR and 20 MNAR.
Before each release, missr’s own tests require that:

- `missr()` gives at most one wrong confident answer on the 60 datasets;
- with instruments, it gives a confident, correct answer on most of them
  (at least 16 of 20 MNAR, 9 of 20 MAR and 9 of 20 MCAR);
- without instruments, it never names a mechanism.
- with `model = TRUE` and no instruments, its best guess is right on at
  least 17 of each 20.

On 2,500 further simulated datasets, missr gave a wrong confident answer
on fewer than 1%.

## License

missr has an MIT license, as found in the LICENSE file.
