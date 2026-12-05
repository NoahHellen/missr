# Test whether missing data are missing not at random (MNAR)

**\[stable\]**

`mnar()` runs exactly the same tests as
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) and
returns the same result. MAR and MNAR are two answers to one question,
so one set of tests covers both. See
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) for how
the tests work and what they assume.

In missr 1.x, `mnar()` labelled data MNAR "by elimination" when they
looked neither MCAR nor MAR. That reasoning is not valid and has been
removed.

## Usage

``` r
mnar(data, instrument = NULL, alpha = 0.05, verbose = FALSE)
```

## Arguments

- data:

  A data frame.

- instrument:

  Optional. A named character vector pairing a column with gaps with a
  fully recorded numeric column to use as its instrument, e.g.
  `c(employees = "employees_last_year")`. If `NULL` (the default) only
  the score test runs, and possible instruments are suggested.

- alpha:

  Significance level, default `0.05`.

- verbose:

  If `TRUE`, print the statistics, hypotheses and assumptions as well as
  the verdict. Only affects printing: the returned object always holds
  every number.

## Value

An object of class `missr_mar`, a list with:

- verdict:

  The plain-English verdict.

- overall:

  A one-row
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with `result` (`"evidence_of_mnar"`, `"no_evidence_of_mnar"` or
  `"not_testable"`) and `driven_by` (the columns with evidence of MNAR).

- tests:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per test: `variable`, `test` (`"score"` or
  `"instrument"`), `instrument`, `statistic` (z for the score test,
  likelihood ratio for the instrument test), `p_value`, `p_adjusted`
  (Holm), `conclusion` and `note`.

- candidates:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  of suggested instruments that were not used.

- alpha, instrument, verbose:

  The arguments used.

## Examples

``` r
mnar(companydata, instrument = c(employees = "employees_last_year"))
#> Evidence of MNAR in `employees`: whether a value is missing appears to depend on the missing value itself.
#> 
#> For the statistics behind this, use verbose = TRUE.
```
