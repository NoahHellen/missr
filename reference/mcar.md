# Little's missing completely at random (MCAR) test

**\[stable\]** `mcar()` performs Little's test of whether missing data
are missing completely at random (MCAR). It prints one verdict:

- "Not MCAR": the recorded values differ between rows with and without
  missing values.

- "Not enough data to tell": no difference found, but the test had less
  than an 80% chance of finding a difference of half a standard
  deviation.

- "The gaps look random (MCAR), but this isn't certain": no difference
  found with enough data. Little's test only compares averages, so it
  misses values going missing at both extremes;
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  with an instrument can check for that.

Set `verbose = TRUE` to also see the statistics. The null hypothesis is
that the data are MCAR.

## Usage

``` r
mcar(data, alpha = 0.01, verbose = FALSE, debug = FALSE)
```

## Arguments

- data:

  A data frame.

- alpha:

  Significance level, default `0.01`. missr only gives a confident
  answer when a test passes this level.

- verbose:

  If `TRUE`, print the statistics as well as the verdict. Only affects
  printing: the returned object always holds every number.

- debug:

  A logical value used only for unit testing.

## Value

An object of class `missr_mcar`, a list with:

- verdict:

  The verdict.

- statistic:

  The d^2 statistic

- degrees_freedom:

  Degrees of freedom of chi-squared distribution

- p_value:

  P-value of the test

- power:

  The test's chance of detecting a medium difference (half a standard
  deviation) between rows with and without gaps. Below 0.8, there is not
  enough data to call the gaps random.

- missing_patterns:

  Number of missing patterns

- alpha, verbose:

  The arguments used.

- left_out:

  Columns left out of the test because some of their gaps are questions
  not asked (see "Before testing" in
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md)). Empty
  for most data.

- assumptions:

  What missr assumed about the data, as lines of text, printed with the
  result. Empty for most data.

## Details

This function reproduces the d^2 statistic in equation (5) from \[1\].
Columns with only one recorded value are left out (with a warning): they
cannot show a difference in means and would make the covariance matrix
singular. If the statistic still cannot be computed, the p-value is
`NA`. This statistic is used to test for MCAR. Comments reference
variables from
[`vignette("background")`](https://noahhellen.github.io/missr/articles/background.md)
(in brackets) to improve readability and traceability.

## Note

Code is adapted from `mcar_test()` from the naniar package using base R
instead of the tidyverse.

## References

\[1\] Little RJA. A Test of Missing Completely at Random for
Multivariate Data with Missing Values. Journal of the American
Statistical Association. 1988;83(404):1198-202.
[doi:10.1080/01621459.1988.10478722](https://doi.org/10.1080/01621459.1988.10478722)

## Examples

``` r
mcar(pollutionlevels)
#> Not enough data to tell. Little's test found no difference between rows
#> with and without missing values, but with this few rows it would likely
#> miss one. More rows would help.
#> 
#> For the statistics behind this, use verbose = TRUE.
mcar(healthcheck, verbose = TRUE)
#> Not enough data to tell. Little's test found no difference between rows
#> with and without missing values, but with this few rows it would likely
#> miss one. More rows would help.
#> 
#> Little's MCAR test. Null hypothesis: the data are MCAR.
#>   statistic (d^2):    10.75
#>   degrees of freedom: 4
#>   p-value:            0.029 (alpha = 0.01)
#>   power:              5% (chance of finding a half-SD difference; needs 80%)
#>   missing patterns:   2
#> 
#> Assumptions:
#>   - The columns are roughly multivariate normal. The test compares the
#>     averages of recorded values across missing-data patterns, so it can
#>     miss departures from MCAR that do not shift those averages.
```
