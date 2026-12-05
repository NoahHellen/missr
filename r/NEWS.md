# missr 2.1.0

## New features

* New `missr()`: one call that runs `mcar()` and `mar()` and reports whether
  the data are consistent with MCAR, MAR or MNAR, e.g. "Not MCAR, consistent
  with MAR". The result's `mechanism` element holds `"MCAR"`, `"MAR"` or
  `"MNAR"`, and the full `mcar()` and `mar()` results are kept inside it.
  It takes the same `instrument`, `alpha` and `verbose` arguments as `mar()`.
* With instruments, `missr()` labels 59 of the 60 `missr_benchmarks` datasets
  correctly, and the test suite now checks this.

## Note

* 2.0.0 was not released to CRAN. Its changes, listed below, are first
  released in 2.1.0.

# missr 2.0.0

## Breaking changes

* `mar()` has been rewritten. The old version ran one regression per column
  and could only show that data were not MCAR. It now tests MAR against MNAR
  with the score test of Wang, Lu & Liu (2023), and optionally an instrument
  test after Breunig (2019) when you name an instrument with
  `instrument = c(column = "instrument_column")`.
* `mnar()` runs the same tests as `mar()` and returns the same result. It no
  longer labels data MNAR "by elimination", which was not valid reasoning.
* `mar()`, `mnar()` and `mcar()` now return result objects that print a
  plain-English verdict, e.g. "Evidence of MNAR in `employees`" or "No
  evidence of MNAR: the data are consistent with MAR". All the numbers are
  still in the returned object. Use `verbose = TRUE` to print them.
* `mcar()`'s `p_val` is renamed `p_value`. Its statistics are unchanged.
* `companydata` has been rebuilt so that `employees` really is MNAR, and
  gains an instrument column, `employees_last_year`.

## New features

* New `alpha` and `verbose` arguments for `mar()`, `mnar()` and `mcar()`.
* `mar()` works best with an instrument: a fully recorded column linked to
  the column with gaps that does not affect whether values go missing. When
  none is given, `mar()` prints a short tip suggesting candidates from your
  data, or suggesting you add one. It never uses a candidate without being
  asked, because whether a column is a valid instrument cannot be checked
  from the data.
* New `missr_benchmarks` dataset: 60 datasets (20 MCAR, 20 MAR, 20 MNAR)
  built from real data shipped with R (`quakes`, `MASS::Boston`,
  `MASS::nlschools`), with values removed by known rules and a valid
  instrument recorded for each. The test suite requires `mcar()` and `mar()`
  to classify them correctly: with an instrument, `mar()` must catch every
  MNAR dataset.

## Thanks

* Thanks to Amr Mahmoud for suggesting categorical predictors and adjusted
  p-values for `mar()`, both of which shaped this release.

# missr 1.0.1

* Added `skip_on_cran()` to some tests to prevent CRAN check failures.

# missr 1.0.0

## New features

* `mar()` function is added to statistically test for MAR in a dataset.

* `mcar()` function is added to statistically test for
MCAR in a dataset.

* `mnar()` function is added to determine if a dataset
is MNAR.
