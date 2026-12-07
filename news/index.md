# Changelog

## missr 2.2.0

CRAN release: 2026-12-07

missr now only names a mechanism when it is confident. Otherwise it says
it can’t tell, and what would help. Testing on real datasets and 2,500
simulated ones showed that 2.1.0 often gave wrong answers with
confidence: on the simulated data it was wrong 1,394 times without an
instrument and 976 times with one. 2.2.0 was wrong 11 and 16 times.

### Breaking changes

- `missr()$mechanism` is now `NA` unless missr is confident. Without an
  instrument it is always `NA`, because telling MAR from MNAR, and
  confirming MCAR, needs one. The verdict says why it can’t tell.
- The default `alpha` is now 0.01 in
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md),
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md),
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) and
  [`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md). A
  confident answer is wrong about 1 time in 100 by chance, rather than 1
  in 20.
- A score-test rejection on its own is no longer reported as evidence of
  MNAR. On data from outside the package it was about as common under
  MAR as under MNAR. It is now “MNAR or MAR”
  (`overall$result == "mnar_or_mar"`) with a note, and an instrument is
  suggested to confirm it. Only an instrument test gives
  `"evidence_of_mnar"`.
- New verdict wording. Confident answers say “(confident)”: “MCAR
  (confident)”, “MAR (confident)”, “MNAR in `x` (confident)”. Otherwise:
  “Not MCAR, but can’t tell whether it is MAR or MNAR”, “The gaps look
  random (MCAR), but this isn’t certain”, or “Not enough data to tell”.
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) now
  says “Not MCAR” instead of “Evidence the data are not MCAR”.

### New features

- “What would help”: when missr can’t tell, it lists what would let it,
  per column: an instrument (with an explanation of what one is and a
  suggested candidate), more rows or a more closely linked instrument,
  or that the column can’t be tested and why.
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  returns these lines as `next_steps`.
- “Not enough data to tell”.
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) now
  reports `power`: the chance Little’s test had of finding a difference
  of half a standard deviation between rows with and without gaps. Below
  80%, finding nothing is not treated as an answer.
- MNAR can now be ruled out. An instrument test that finds nothing rules
  MNAR out when its power to find MNAR (odds of a value going missing
  doubling per standard deviation of the value) is at least 80%. New
  result `"mnar_ruled_out"`, and a `power` column in `mar()$tests`. This
  is what lets
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md) say
  “MCAR (confident)” or “MAR (confident)”.
- The instrument test now also catches values going missing at both
  extremes: the instrument enters as a straight line and a square.
- New check of whether the gaps follow any fully recorded column, in a
  straight line or a curve (`mar()$link`).
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  uses it as well as Little’s test to decide whether data are MCAR, so
  gaps at both extremes of a recorded column, which Little’s test
  misses, are no longer called MCAR. Its result is shown in
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)’s
  printout.
- When the score test finds MNAR but an instrument test with enough
  power rules it out, the result is “MNAR or MAR”: the tests disagree.
- New result `"MNAR or MAR"` when the score test rejects but missingness
  bends with the fully recorded columns, as in data missing by design
  below some age. The score test assumes a straight line on the logistic
  scale, so each score test is paired with a goodness-of-fit check.

### Bug fixes

- [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) (and
  so [`missr()`](https://noahhellen.github.io/missr/reference/missr.md))
  no longer crashes when a column has only one recorded value, e.g. a
  factor where only one level was ever recorded. Such columns are left
  out of Little’s test with a warning. A covariance matrix that still
  cannot be inverted now gives an `NA` p-value instead of an error.
- [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) no
  longer crashes on rows where every column is missing. That pattern
  adds nothing to the statistic, as in Little (1988).
- When the fully recorded columns almost perfectly separate missing from
  recorded rows (e.g. a column is never missing in one year), the score
  test now says so, instead of “the model could not be fitted (singular
  matrix)”.
- Warnings from [`splines::ns()`](https://rdrr.io/r/splines/ns.html)
  about moving knots no longer reach the user.

## missr 2.1.0

CRAN release: 2026-12-05

### New features

- New
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md):
  one call that runs
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) and
  reports whether the data are consistent with MCAR, MAR or MNAR,
  e.g. “Not MCAR, consistent with MAR”. The result’s `mechanism` element
  holds `"MCAR"`, `"MAR"` or `"MNAR"`, and the full
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) results
  are kept inside it. It takes the same `instrument`, `alpha` and
  `verbose` arguments as
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md).
- With instruments,
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  labels 59 of the 60 `missr_benchmarks` datasets correctly, and the
  test suite now checks this.

### Note

- 2.0.0 was not released to CRAN. Its changes, listed below, are first
  released in 2.1.0.

## missr 2.0.0

### Breaking changes

- [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) has
  been rewritten. The old version ran one regression per column and
  could only show that data were not MCAR. It now tests MAR against MNAR
  with the score test of Wang, Lu & Liu (2023), and optionally an
  instrument test after Breunig (2019) when you name an instrument with
  `instrument = c(column = "instrument_column")`.
- [`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md) runs
  the same tests as
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) and
  returns the same result. It no longer labels data MNAR “by
  elimination”, which was not valid reasoning.
- [`mar()`](https://noahhellen.github.io/missr/reference/mar.md),
  [`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md) and
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) now
  return result objects that print a plain-English verdict,
  e.g. “Evidence of MNAR in `employees`” or “No evidence of MNAR: the
  data are consistent with MAR”. All the numbers are still in the
  returned object. Use `verbose = TRUE` to print them.
- [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md)’s
  `p_val` is renamed `p_value`. Its statistics are unchanged.
- `companydata` has been rebuilt so that `employees` really is MNAR, and
  gains an instrument column, `employees_last_year`.

### New features

- New `alpha` and `verbose` arguments for
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md),
  [`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md) and
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md).
- [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) works
  best with an instrument: a fully recorded column linked to the column
  with gaps that does not affect whether values go missing. When none is
  given, [`mar()`](https://noahhellen.github.io/missr/reference/mar.md)
  prints a short tip suggesting candidates from your data, or suggesting
  you add one. It never uses a candidate without being asked, because
  whether a column is a valid instrument cannot be checked from the
  data.
- New `missr_benchmarks` dataset: 60 datasets (20 MCAR, 20 MAR, 20 MNAR)
  built from real data shipped with R (`quakes`,
  [`MASS::Boston`](https://rdrr.io/pkg/MASS/man/Boston.html),
  [`MASS::nlschools`](https://rdrr.io/pkg/MASS/man/nlschools.html)),
  with values removed by known rules and a valid instrument recorded for
  each. The test suite requires
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) to
  classify them correctly: with an instrument,
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) must
  catch every MNAR dataset.

### Thanks

- Thanks to Amr Mahmoud for suggesting categorical predictors and
  adjusted p-values for
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md), both
  of which shaped this release.

## missr 1.0.1

CRAN release: 2025-06-04

- Added `skip_on_cran()` to some tests to prevent CRAN check failures.

## missr 1.0.0

CRAN release: 2025-05-27

### New features

- [`mar()`](https://noahhellen.github.io/missr/reference/mar.md)
  function is added to statistically test for MAR in a dataset.

- [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md)
  function is added to statistically test for MCAR in a dataset.

- [`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md)
  function is added to determine if a dataset is MNAR.
