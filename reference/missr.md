# Find how data went missing: MCAR, MAR or MNAR

**\[experimental\]**

`missr()` is the one-call entry point to the package. It runs
[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) on the
same data and combines them into a single plain-English verdict:

- "Consistent with MCAR": no evidence against MCAR and no evidence of
  MNAR.

- "Not MCAR, consistent with MAR": the data are not MCAR, but there is
  no evidence of MNAR.

- "Evidence of MNAR in `x`": whether a value of `x` is missing appears
  to depend on the missing value itself.

- "Could not test": with the reason.

None of these is proof. A test can only find evidence *against* a
mechanism, so "consistent with" means the tests found no problem, not
that the mechanism is confirmed.

Set `verbose = TRUE` to also see the statistics, hypotheses and
assumptions of both tests.

## Usage

``` r
missr(data, instrument = NULL, alpha = 0.05, verbose = FALSE)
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

An object of class `missr_result`, a list with:

- verdict:

  The plain-English verdict.

- mechanism:

  `"MCAR"`, `"MAR"` or `"MNAR"`: the mechanism the data are most
  consistent with. `NA` if the data could not be tested.

- mcar:

  The full
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md)
  result.

- mar:

  The full
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) result.

- alpha, instrument, verbose:

  The arguments used.

## Details

The two results are combined as follows:

|  |  |  |
|----|----|----|
| [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) | [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) | `missr()` |
| no evidence against MCAR | no evidence of MNAR | MCAR |
| evidence the data are not MCAR | no evidence of MNAR | MAR |
| either | evidence of MNAR | MNAR |

Evidence of MNAR always wins, because Little's test can miss departures
from MCAR that do not shift the averages of the recorded values.

Each test is run at level `alpha`, as it would be on its own. When the
data are MCAR, either test can raise a false alarm, so the chance that
`missr()` reports something other than MCAR is somewhat above `alpha`
(up to about twice it).

As with [`mar()`](https://noahhellen.github.io/missr/reference/mar.md),
naming an `instrument` makes the MNAR check much more reliable. See
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) for what
an instrument is and how the tests work, and
[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) for
Little's test.

## See also

[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) for the
individual tests.

## Examples

``` r
missr(pollutionlevels)
#> Consistent with MCAR: no evidence against MCAR and no evidence of MNAR
#> (this does not prove MCAR).
#> 
#>   MCAR (Little's test): no evidence against (p = 0.68)
#>   MNAR (score test):    no evidence of MNAR (smallest adjusted p = 0.59)
#> 
#> Tip: this check is much more reliable with an instrument: a fully recorded
#>   column linked to the column with gaps that doesn't affect whether it is
#>   missing (e.g. the same measurement from last year).
#>   No candidate for `noise`: consider adding one to your data.
#> 
#> For the statistics behind this, use verbose = TRUE.

res <- missr(companydata, instrument = c(employees = "employees_last_year"))
res
#> Evidence of MNAR in `employees`: whether a value is missing appears to
#> depend on the missing value itself.
#> 
#>   MCAR (Little's test):            not MCAR (p < 0.001)
#>   MNAR (score + instrument tests): evidence of MNAR (smallest adjusted p < 0.001)
#> 
#> For the statistics behind this, use verbose = TRUE.
res$mechanism
#> [1] "MNAR"
print(res, verbose = TRUE)
#> Evidence of MNAR in `employees`: whether a value is missing appears to
#> depend on the missing value itself.
#> 
#>   MCAR (Little's test):            not MCAR (p < 0.001)
#>   MNAR (score + instrument tests): evidence of MNAR (smallest adjusted p < 0.001)
#> 
#> -- MCAR: Little's test ----------------------------------------------------
#> Little's MCAR test. Null hypothesis: the data are MCAR.
#>   statistic (d^2):    215.96
#>   degrees of freedom: 14
#>   p-value:            <0.001 (alpha = 0.05)
#>   missing patterns:   4
#> 
#> Assumptions:
#>   - The columns are roughly multivariate normal. The test compares the
#>     averages of recorded values across missing-data patterns, so it can
#>     miss departures from MCAR that do not shift those averages.
#> 
#> -- MAR vs MNAR ------------------------------------------------------------
#> Null hypothesis: the data are MAR. One test per column with gaps (plus instrument tests if given).
#> P-values are Holm-adjusted across 3 tests; alpha = 0.05.
#> 
#>  variable       test                             statistic p_value p_adjusted
#>  product_rating score                            -0.81     0.42    0.42      
#>  employees      score (employees_last_year)      7.39      <0.001  <0.001    
#>  employees      instrument (employees_last_year) 56.32     <0.001  <0.001    
#>  conclusion         
#>  No evidence of MNAR
#>  Evidence of MNAR   
#>  Evidence of MNAR   
#> 
#> Assumptions:
#>   - Score test: the chance a value is missing follows a logistic model
#>     in the fully recorded columns and the value itself, and the
#>     column's average is a smooth function of the fully recorded
#>     columns. It has little power if those columns do not predict the
#>     column. A rejection can also mean these working models are wrong.
#>   - Instrument test: the instrument affects missingness only through
#>     the column with gaps.
```
