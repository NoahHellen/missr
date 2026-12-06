# Find how data went missing: MCAR, MAR or MNAR

**\[experimental\]**

`missr()` is the one-call entry point to the package. It runs
[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) on the
same data and combines them into a single verdict. It only names a
mechanism when it is confident; otherwise it says it can't tell, and
what would help:

- "MCAR (confident)", "MAR (confident)" or "MNAR in `x` (confident)".

- "Not MCAR, but can't tell whether it is MAR or MNAR": the gaps are not
  random, but nothing rules MNAR in or out. An instrument would help.

- "The gaps look random (MCAR), but this isn't certain": no test found a
  problem, but gaps that depend on the missing values themselves can
  look random. An instrument would help.

- "Not enough data to tell": too few rows for the tests to find a
  difference. More rows would help; an instrument would not.

- "Can't tell": a test could not be run, with the reason.

Without an instrument, missr never gives a confident MAR or MNAR,
because telling them apart needs one. Set `verbose = TRUE` to also see
the statistics, hypotheses and assumptions of both tests.

## Usage

``` r
missr(data, instrument = NULL, alpha = 0.01, verbose = FALSE)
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

An object of class `missr_result`, a list with:

- verdict:

  The verdict.

- mechanism:

  `"MCAR"`, `"MAR"` or `"MNAR"` when missr is confident, otherwise `NA`.

- next_steps:

  What would let missr give a confident answer, as lines of text (empty
  when nothing would help or it is already confident).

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

**When missr is confident.**

- **Not MCAR**: Little's test finds a difference between rows with and
  without missing values, or the gaps follow a fully recorded column
  (see `link` in
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md)).

- **MNAR**: an instrument test finds MNAR
  ([`mar()`](https://noahhellen.github.io/missr/reference/mar.md)).

- **MAR**: not MCAR, and instrument tests rule MNAR out for every column
  with gaps.

- **MCAR**: Little's test finds no difference and had at least 80% power
  to find a difference of half a standard deviation, the gaps follow no
  recorded column, and instrument tests rule MNAR out.

Each test runs at level `alpha`, default 0.01. On 2,500 simulated
datasets, missr gave a wrong confident answer on fewer than 1%; when it
said "MNAR (confident)" with an instrument, it was right about 96% of
the time.

See [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) for
what an instrument is and how the tests work, and
[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) for
Little's test.

## See also

[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) for the
individual tests.

## Examples

``` r
missr(pollutionlevels)
#> Not enough data to tell. Little's test found no difference between rows
#> with and without missing values, but with this few rows it would likely
#> miss one. More rows would help.
#> 
#>   MCAR (Little's test):          no difference found, too little data (p = 0.68, power 68%)
#>   Gaps follow a recorded column: none found (smallest adjusted p = 1)
#>   MNAR (score test):             no evidence of MNAR, not ruled out (smallest adjusted p = 0.59)
#> 
#> For the statistics behind this, use verbose = TRUE.

res <- missr(companydata, instrument = c(employees = "employees_last_year"))
res
#> MNAR in `employees` (confident): whether a value is missing depends on the
#> missing value itself.
#> 
#>   MCAR (Little's test):            not MCAR (p < 0.001)
#>   Gaps follow a recorded column:   yes (smallest adjusted p < 0.001)
#>   MNAR (score + instrument tests): evidence of MNAR (smallest adjusted p < 0.001)
#> 
#> For the statistics behind this, use verbose = TRUE.
res$mechanism
#> [1] "MNAR"
print(res, verbose = TRUE)
#> MNAR in `employees` (confident): whether a value is missing depends on the
#> missing value itself.
#> 
#>   MCAR (Little's test):            not MCAR (p < 0.001)
#>   Gaps follow a recorded column:   yes (smallest adjusted p < 0.001)
#>   MNAR (score + instrument tests): evidence of MNAR (smallest adjusted p < 0.001)
#> 
#> -- MCAR: Little's test ----------------------------------------------------
#> Little's MCAR test. Null hypothesis: the data are MCAR.
#>   statistic (d^2):    215.96
#>   degrees of freedom: 14
#>   p-value:            <0.001 (alpha = 0.01)
#>   power:              100% (chance of finding a half-SD difference; needs 80%)
#>   missing patterns:   4
#> 
#> Assumptions:
#>   - The columns are roughly multivariate normal. The test compares the
#>     averages of recorded values across missing-data patterns, so it can
#>     miss departures from MCAR that do not shift those averages.
#> 
#> -- MAR vs MNAR ------------------------------------------------------------
#> Null hypothesis: the data are MAR. One test per column with gaps (plus instrument tests if given).
#> P-values are Holm-adjusted across 3 tests; alpha = 0.01.
#> 
#>  variable       test                             statistic p_value p_adjusted
#>  product_rating score                            -0.81     0.42    0.42      
#>  employees      score (employees_last_year)      7.39      <0.001  <0.001    
#>  employees      instrument (employees_last_year) 56.63     <0.001  <0.001    
#>  power conclusion         
#>  -     No evidence of MNAR
#>  -     Evidence of MNAR   
#>  24%   Evidence of MNAR   
#> 
#> Do the gaps follow a recorded column? (Holm-adjusted p)
#>   product_rating: p = 1
#>   employees: p < 0.001
#> 
#> Power: the instrument test's chance of finding MNAR where the odds of
#> a value going missing double for each standard deviation of the value
#> (rising with the value or at both extremes). MNAR is ruled out only when
#> the test finds nothing and power is at least 80%.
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
