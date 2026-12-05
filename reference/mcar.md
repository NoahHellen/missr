# Little's missing completely at random (MCAR) test

**\[stable\]** `mcar()` performs Little's test of whether missing data
are missing completely at random (MCAR). It prints one plain-English
verdict:

- "Evidence the data are not MCAR": the recorded values differ between
  rows with and without missing values.

- "No evidence against MCAR". This does not prove MCAR.

Set `verbose = TRUE` to also see the statistics. The null hypothesis is
that the data are MCAR.

## Usage

``` r
mcar(data, alpha = 0.05, verbose = FALSE, debug = FALSE)
```

## Arguments

- data:

  A data frame.

- alpha:

  Significance level, default `0.05`.

- verbose:

  If `TRUE`, print the statistics as well as the verdict. Only affects
  printing: the returned object always holds every number.

- debug:

  A logical value used only for unit testing.

## Value

An object of class `missr_mcar`, a list with:

- verdict:

  The plain-English verdict.

- statistic:

  The d^2 statistic

- degrees_freedom:

  Degrees of freedom of chi-squared distribution

- p_value:

  P-value of the test

- missing_patterns:

  Number of missing patterns

- alpha, verbose:

  The arguments used.

## Details

This function reproduces the d^2 statistic in equation (5) from \[1\].
This statistic is used to test for MCAR. Comments reference variables
from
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
#> No evidence against MCAR (this does not prove MCAR).
#> 
#> For the statistics behind this, use verbose = TRUE.
mcar(healthcheck, verbose = TRUE)
#> Evidence the data are not MCAR: the recorded values differ between rows with and without missing values.
#> 
#> Little's MCAR test. Null hypothesis: the data are MCAR.
#>   statistic (d^2):    10.75
#>   degrees of freedom: 4
#>   p-value:            0.029 (alpha = 0.05)
#>   missing patterns:   2
#> 
#> Assumptions:
#>   - The columns are roughly multivariate normal. The test compares the
#>     averages of recorded values across missing-data patterns, so it can
#>     miss departures from MCAR that do not shift those averages.
```
