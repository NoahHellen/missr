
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

`missr()` prints in plain words: what MCAR, MAR and MNAR mean, its
answer, what it found in your data (which column the gaps follow,
whether the missing values were probably high or low) and what that
means for how you handle the gaps. When missr can’t tell, it says so and
says what would help. Add `verbose = TRUE` to see the tests and their
numbers instead.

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
#> Values can go missing in three ways:
#>   MCAR  Missing completely at random: pure chance decides which values
#>         are lost, like a coin toss.
#>   MAR   Missing at random (despite the name, not pure chance): the gaps
#>         depend on other columns you recorded. For example, older people
#>         skip a question more often.
#>   MNAR  Missing not at random: the gaps depend on the missing values
#>         themselves. For example, people with high incomes don't report
#>         their income.
#> 
#> Answer: not pure chance, so not MCAR. Something decides which values go
#> missing, but missr can't tell whether it is other columns you recorded
#> (MAR) or the missing values themselves (MNAR).
#> 
#> What missr found:
#> 
#> 1. `rbc` is missing more often where `age` is lower (`age` averages 16.5
#>    where `rbc` is missing, against 49.7 where it was recorded).
#>    - So it isn't MCAR: pure chance wouldn't make the gaps follow `age`.
#>    - It fits MAR: something linked to lower `age` may stop `rbc` being
#>      recorded, whatever its value.
#>    - It could still be MNAR, if the values of `rbc` themselves decide what
#>      goes missing. missr's check found no sign of this, but isn't strong
#>      enough here to rule it out.
#> 
#> What this means for you:
#>   Don't just drop the rows with gaps: the rows left may not represent the
#>   whole data. Filling the gaps in using the other columns (multiple
#>   imputation, e.g. the mice package) handles MAR. In case it is MNAR, also
#>   check how much your results change if the missing values were higher or
#>   lower than the filled-in ones (a sensitivity analysis).
#> 
#> What would help:
#> - An instrument for `rbc`. An instrument is a fully recorded column that is
#>   linked to the column with gaps but doesn't itself affect whether values
#>   go missing. For example, last year's staff count is an instrument for
#>   this year's.
#>   No candidate in your data for `rbc`: consider adding one.
#> 
#> For missr's best guess, use model = TRUE.
#> For the tests and numbers behind this, use verbose = TRUE.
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
#> Values can go missing in three ways:
#>   MCAR  Missing completely at random: pure chance decides which values
#>         are lost, like a coin toss.
#>   MAR   Missing at random (despite the name, not pure chance): the gaps
#>         depend on other columns you recorded. For example, older people
#>         skip a question more often.
#>   MNAR  Missing not at random: the gaps depend on the missing values
#>         themselves. For example, people with high incomes don't report
#>         their income.
#> 
#> Answer: not pure chance, so not MCAR. Something decides which values go
#> missing, but missr can't tell whether it is other columns you recorded
#> (MAR) or the missing values themselves (MNAR).
#> 
#> What missr found:
#> 
#> 1. `employees` is missing more often where `employees_last_year` is lower
#>    (`employees_last_year` averages 189.9 where `employees` is missing,
#>    against 276.9 where it was recorded).
#>    - So it isn't MCAR: pure chance wouldn't make the gaps follow
#>      `employees_last_year`.
#>    - It fits MAR: something linked to lower `employees_last_year` may stop
#>      `employees` being recorded, whatever its value.
#> 
#> 2. `employees_last_year` also predicts `employees`: where
#>    `employees_last_year` is higher, `employees` tends to be higher. So the
#>    missing values of `employees` were probably low (about 194.7 on average,
#>    going by `employees_last_year`, against 274.1 for the recorded ones).
#>    - That fits MNAR as well: low values of `employees` themselves may be
#>      what goes unrecorded.
#>    - missr's check found no sign of this, but isn't strong enough here to
#>      rule it out.
#> 
#> Which is right depends on why `employees` is missing: because of lower
#> `employees_last_year` (MAR), or because the values were low (MNAR). How the
#> data were collected usually settles this.
#> 
#> 3. The gaps in `product_rating` are spread evenly. About 10% of its values
#>    are missing, and rows with a gap look like complete rows, with similar
#>    values in the other columns.
#>    - That fits MCAR. It's what pure chance looks like: for example, a
#>      recording failing now and then for reasons unrelated to the values.
#>    - No sign of MAR: the gaps don't follow any of the other columns. If
#>      gaps were more common for some values of another column, that would
#>      point to MAR.
#> 
#> 4. missr can't rule out MNAR for `product_rating`. If values went missing
#>    because they were extreme (say, too high to measure), the gaps could
#>    still look evenly spread.
#>    - missr's check found no sign of MNAR, but isn't strong enough here to
#>      rule it out.
#> 
#> What this means for you:
#>   Don't just drop the rows with gaps: the rows left may not represent the
#>   whole data. Filling the gaps in using the other columns (multiple
#>   imputation, e.g. the mice package) handles MAR. In case it is MNAR, also
#>   check how much your results change if the missing values were higher or
#>   lower than the filled-in ones (a sensitivity analysis).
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
#> For missr's best guess, use model = TRUE.
#> For the tests and numbers behind this, use verbose = TRUE.
```

An instrument is a fully recorded column that is linked to the column
with gaps but doesn’t affect whether values go missing. Here, last
year’s headcount predicts this year’s, but it’s this year’s size that
makes a firm skip the question. Naming it lets missr find the MNAR:

``` r
missr(companydata, instrument = c(employees = "employees_last_year"))
#> Values can go missing in three ways:
#>   MCAR  Missing completely at random: pure chance decides which values
#>         are lost, like a coin toss.
#>   MAR   Missing at random (despite the name, not pure chance): the gaps
#>         depend on other columns you recorded. For example, older people
#>         skip a question more often.
#>   MNAR  Missing not at random: the gaps depend on the missing values
#>         themselves. For example, people with high incomes don't report
#>         their income.
#> 
#> Answer: MNAR in `employees`. Whether a value is missing depends on the
#> value itself.
#> 
#> What missr found:
#> 
#> 1. `employees` is missing more often where `employees_last_year` is lower
#>    (`employees_last_year` averages 189.9 where `employees` is missing,
#>    against 276.9 where it was recorded).
#>    - So it isn't MCAR: pure chance wouldn't make the gaps follow
#>      `employees_last_year`.
#>    - On its own, this would fit MAR: something linked to lower
#>      `employees_last_year` may stop `employees` being recorded, whatever
#>      its value.
#> 
#> 2. `employees_last_year` also predicts `employees`: where
#>    `employees_last_year` is higher, `employees` tends to be higher. So the
#>    missing values of `employees` were probably low (about 194.7 on average,
#>    going by `employees_last_year`, against 274.1 for the recorded ones).
#>    - That fits MNAR as well: low values of `employees` themselves may be
#>      what goes unrecorded.
#>    - missr's instrument check confirms MNAR.
#> 
#> 3. The gaps in `product_rating` are spread evenly. About 10% of its values
#>    are missing, and rows with a gap look like complete rows, with similar
#>    values in the other columns.
#>    - That fits MCAR. It's what pure chance looks like: for example, a
#>      recording failing now and then for reasons unrelated to the values.
#>    - No sign of MAR: the gaps don't follow any of the other columns. If
#>      gaps were more common for some values of another column, that would
#>      point to MAR.
#> 
#> 4. missr can't rule out MNAR for `product_rating`. If values went missing
#>    because they were extreme (say, too high to measure), the gaps could
#>    still look evenly spread.
#>    - missr's check found no sign of MNAR, but isn't strong enough here to
#>      rule it out.
#> 
#> What this means for you:
#>   Neither dropping rows nor filling gaps in from the other columns fully
#>   fixes this, because the missing values differ in a way the data can't
#>   show. Check how much your results change under different guesses about
#>   the missing values (a sensitivity analysis).
#> 
#> For the tests and numbers behind this, use verbose = TRUE.
```

If your data has no such column, consider adding one, such as the same
measurement from an earlier time or another source.

## A best guess (experimental)

When missr can’t tell, `model = TRUE` adds a best guess from a model
learned on thousands of datasets with known mechanisms:

``` r
missr(companydata, model = TRUE)
#> Values can go missing in three ways:
#>   MCAR  Missing completely at random: pure chance decides which values
#>         are lost, like a coin toss.
#>   MAR   Missing at random (despite the name, not pure chance): the gaps
#>         depend on other columns you recorded. For example, older people
#>         skip a question more often.
#>   MNAR  Missing not at random: the gaps depend on the missing values
#>         themselves. For example, people with high incomes don't report
#>         their income.
#> 
#> Answer: not pure chance, so not MCAR. Something decides which values go
#> missing, but missr can't tell whether it is other columns you recorded
#> (MAR) or the missing values themselves (MNAR).
#> 
#> Best guess: probably MNAR (66% likely): whether a value of `employees` is
#> missing seems to depend on the value itself. This guess comes from a model
#> trained on thousands of datasets where the cause was known. It is not
#> proof.
#> 
#> Per column:
#>   `product_rating`: MCAR 72%, MNAR 27%, MAR 1%
#>   `employees`: MNAR 66%, MAR 34%, MCAR 0%
#> 
#> What missr found:
#> 
#> 1. `employees` is missing more often where `employees_last_year` is lower
#>    (`employees_last_year` averages 189.9 where `employees` is missing,
#>    against 276.9 where it was recorded).
#>    - So it isn't MCAR: pure chance wouldn't make the gaps follow
#>      `employees_last_year`.
#>    - It fits MAR: something linked to lower `employees_last_year` may stop
#>      `employees` being recorded, whatever its value.
#> 
#> 2. `employees_last_year` also predicts `employees`: where
#>    `employees_last_year` is higher, `employees` tends to be higher. So the
#>    missing values of `employees` were probably low (about 194.7 on average,
#>    going by `employees_last_year`, against 274.1 for the recorded ones).
#>    - That fits MNAR as well: low values of `employees` themselves may be
#>      what goes unrecorded.
#>    - missr's check found no sign of this, but isn't strong enough here to
#>      rule it out.
#> 
#> Which is right depends on why `employees` is missing: because of lower
#> `employees_last_year` (MAR), or because the values were low (MNAR). How the
#> data were collected usually settles this.
#> 
#> 3. The gaps in `product_rating` are spread evenly. About 10% of its values
#>    are missing, and rows with a gap look like complete rows, with similar
#>    values in the other columns.
#>    - That fits MCAR. It's what pure chance looks like: for example, a
#>      recording failing now and then for reasons unrelated to the values.
#>    - No sign of MAR: the gaps don't follow any of the other columns. If
#>      gaps were more common for some values of another column, that would
#>      point to MAR.
#> 
#> 4. missr can't rule out MNAR for `product_rating`. If values went missing
#>    because they were extreme (say, too high to measure), the gaps could
#>    still look evenly spread.
#>    - missr's check found no sign of MNAR, but isn't strong enough here to
#>      rule it out.
#> 
#> What this means for you:
#>   Don't just drop the rows with gaps: the rows left may not represent the
#>   whole data. Filling the gaps in using the other columns (multiple
#>   imputation, e.g. the mice package) handles MAR. In case it is MNAR, also
#>   check how much your results change if the missing values were higher or
#>   lower than the filled-in ones (a sensitivity analysis).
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
#> For the tests and numbers behind this, use verbose = TRUE.
```

“What missr found” says why in terms of your columns: here, going by
`employees_last_year`, the missing values of `employees` were probably
low. What that means (small firms not reporting their staff count) is
for you to judge. A best guess is never called confident: the data alone
can’t tell MAR from MNAR for certain. The model was trained on 4,500
datasets made by removing values, under known rules, from 32 real
datasets, and tested on 1,800 datasets made from 16 other real datasets.
Without an instrument:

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
