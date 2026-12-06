# Benchmark datasets with a known missing data mechanism

Sixty datasets, 20 each missing completely at random (MCAR), missing at
random (MAR) and missing not at random (MNAR). Each is a real, complete
dataset that ships with R, with values removed by a rule we chose, so
the true mechanism is known for certain. missr's own tests require
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) and
[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) to
classify them correctly. You can use them to see how the functions
behave, or to check other methods.

## Usage

``` r
missr_benchmarks
```

## Format

A
[`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
with 60 rows:

- id:

  Identifier, e.g. `"mnar_quakes_01"`

- mechanism:

  The true mechanism: `"MCAR"`, `"MAR"` or `"MNAR"`

- source:

  The complete dataset the benchmark was built from

- gappy:

  The column(s) given missing values

- rule:

  How the values were removed

- seed:

  The random seed used

- instrument:

  A valid instrument, ready to pass to
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) (a list
  column of named character vectors)

- data:

  The dataset itself (a list column of data frames)

## Details

Sources:

- `quakes`: 1000 earthquakes near Fiji, from the datasets package
  (Harvard PRIM-H project).

- `Boston`: housing values in 506 Boston suburbs, from the MASS package
  (Harrison & Rubinfeld 1978).

- `nlschools`: language test scores of 2287 Dutch pupils, from the MASS
  package (Snijders & Bosker 1999). The class identifier is dropped and
  `COMB` is stored as 0/1.

Rules: under MCAR every row is equally likely to lose its value. Under
MAR the chance follows a logistic curve in a fully recorded column.
Under MNAR it follows a logistic curve in the value itself. The MAR and
MNAR slopes are 2 per standard deviation, so the MNAR datasets are
clear-cut. The exact rule and seed for each dataset are stored with it.
See `data-raw/missr_benchmarks.R` in the package source.

Each dataset also names a valid instrument for its column(s) with gaps:
a fully recorded column linked to the gappy column that, by
construction, does not affect whether values go missing. With it,
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) catches
every MNAR dataset. Without it,
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) catches
about half.

## Examples

``` r
table(missr_benchmarks$mechanism)
#> 
#>  MAR MCAR MNAR 
#>   20   20   20 
i <- which(missr_benchmarks$id == "mnar_quakes_01")
d <- missr_benchmarks$data[[i]]
mar(d)
#> Can't tell whether the data are MAR or MNAR. The MNAR check found nothing,
#> but it isn't strong enough here to rule MNAR out.
#> 
#> What would help:
#> - An instrument for `mag`. An instrument is a fully recorded column that is
#>   linked to the column with gaps but doesn't itself affect whether values
#>   go missing. For example, last year's staff count is an instrument for
#>   this year's.
#>   Try: mar(data, instrument = c(mag = "stations"))
#>   Only if `stations` doesn't itself affect whether `mag` is missing.
#> 
#> For the statistics behind this, use verbose = TRUE.
mar(d, instrument = missr_benchmarks$instrument[[i]])
#> MNAR in `mag` (confident): whether a value is missing depends on the
#> missing value itself.
#> 
#> For the statistics behind this, use verbose = TRUE.
```
