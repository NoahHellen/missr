# Changelog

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
