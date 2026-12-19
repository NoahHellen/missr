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
mnar(data, instrument = NULL, alpha = 0.01, verbose = FALSE)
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

  Significance level, default `0.01`. missr only gives a confident
  answer when a test passes this level.

- verbose:

  If `TRUE`, print the statistics, hypotheses and assumptions as well as
  the verdict. Only affects printing: the returned object always holds
  every number.

## Value

An object of class `missr_mar`, a list with:

- verdict:

  The verdict.

- overall:

  A one-row
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with `result` and `driven_by`. `result` is `"evidence_of_mnar"` (an
  instrument test found MNAR), `"mnar_ruled_out"` (instrument tests
  ruled MNAR out for every column with gaps), `"mnar_or_mar"` (a score
  test found signs of MNAR that are not confirmed),
  `"no_evidence_of_mnar"` (nothing found, but MNAR not ruled out) or
  `"not_testable"`. `driven_by` lists the columns with evidence of MNAR,
  or for `"mnar_or_mar"` the columns where it is unclear.

- tests:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per test: `variable`, `test` (`"score"` or
  `"instrument"`), `instrument`, `statistic` (z for the score test,
  likelihood ratio for the instrument test), `p_value`, `p_adjusted`
  (Holm), `power` (instrument test only), `conclusion` and `note`.
  `conclusion` is "Not asked" for a column whose every gap is a question
  not asked.

- link:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per column with gaps: `variable`, `p_value` and
  `p_adjusted` (Holm) of a check of whether its gaps follow any fully
  recorded column, in a straight line or a curve.
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  uses it to tell MCAR from MAR.

- candidates:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  of suggested instruments that were not used.

- skips:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per column with questions not asked (see "Before
  testing"): `variable`, `asked_when` (the rule), `not_asked` (rows
  where it was not asked) and `missing_answers` (gaps where it was
  asked). Empty for most data.

- assumptions:

  What missr assumed about the data before testing, as lines of text,
  printed with the result. Empty for most data.

- alpha, instrument, verbose:

  The arguments used.

## Examples

``` r
mnar(companydata, instrument = c(employees = "employees_last_year"))
#> MNAR in `employees` (confident): whether a value is missing depends on the
#> missing value itself.
#> 
#> For the statistics behind this, use verbose = TRUE.
```
