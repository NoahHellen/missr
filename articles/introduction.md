# Introduction to missr

## What is missing data?

Missing data is defined as “data that we intended to collect, but for
one reason or another were unable to” \[1\].

## The problem of missing data

Missing data represents a loss of information, and so reduces the
statistical power of a study \[2\].

## Why can I not just impute the missing data?

Different methods for handling missing data (e.g. mean imputation) can
introduce bias when estimating statistics \[3\]. Therefore, to produce
unbiased estimates, one must choose the correct method. In order to do
this, one must understand and categorise the pattern of missingness in
the dataset. Having categorised the missingness as MCAR, MAR, or MNAR
(see
[`vignette("background")`](https://noahhellen.github.io/missr/articles/background.md))
one can then choose the correct method for handling the missing data
without introducing bias.

## How does missr work?

This package provides four functions to help you categorise the
missingness in a dataset:

- [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  runs the tests below in one call and reports whether the data are
  MCAR, MAR or MNAR when it is confident, or what would let it tell.
- [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) tests
  whether the data are MCAR (Little’s test).
- [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) and
  [`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md) run
  the same tests of MAR against MNAR and give the same answer.

Each prints a short verdict, such as “MNAR in `employees` (confident)”
or “Not MCAR, but can’t tell whether it is MAR or MNAR”. When missr
can’t tell, it says what would help. Add `verbose = TRUE` to see the
statistics behind it.

``` r

library(missr)
missr(healthcheck)
```

    ## Not MCAR, but can't tell whether it is MAR or MNAR. The MNAR check found
    ## nothing, but it isn't strong enough here to rule MNAR out.
    ## 
    ##   MCAR (Little's test):          no difference found, too little data (p = 0.029, power 5%)
    ##   Gaps follow a recorded column: yes (smallest adjusted p = 0.0066)
    ##   MNAR (score test):             no evidence of MNAR, not ruled out (smallest adjusted p = 0.31)
    ## 
    ## What would help:
    ## - An instrument for `rbc`. An instrument is a fully recorded column that is
    ##   linked to the column with gaps but doesn't itself affect whether values
    ##   go missing. For example, last year's staff count is an instrument for
    ##   this year's.
    ##   No candidate in your data for `rbc`: consider adding one.
    ## 
    ## For a best guess from a learned model, use model = TRUE.
    ## For the statistics behind this, use verbose = TRUE.

``` r

missr(companydata, instrument = c(employees = "employees_last_year"))
```

    ## MNAR in `employees` (confident): whether a value is missing depends on the
    ## missing value itself.
    ## 
    ##   MCAR (Little's test):            not MCAR (p < 0.001)
    ##   Gaps follow a recorded column:   yes (smallest adjusted p < 0.001)
    ##   MNAR (score + instrument tests): evidence of MNAR (smallest adjusted p < 0.001)
    ## 
    ## For the statistics behind this, use verbose = TRUE.

Or run the tests one at a time:

``` r

mcar(healthcheck)
```

    ## Not enough data to tell. Little's test found no difference between rows
    ## with and without missing values, but with this few rows it would likely
    ## miss one. More rows would help.
    ## 
    ## For the statistics behind this, use verbose = TRUE.

``` r

mar(healthcheck)
```

    ## Can't tell whether the data are MAR or MNAR. The MNAR check found nothing,
    ## but it isn't strong enough here to rule MNAR out.
    ## 
    ## What would help:
    ## - An instrument for `rbc`. An instrument is a fully recorded column that is
    ##   linked to the column with gaps but doesn't itself affect whether values
    ##   go missing. For example, last year's staff count is an instrument for
    ##   this year's.
    ##   No candidate in your data for `rbc`: consider adding one.
    ## 
    ## For the statistics behind this, use verbose = TRUE.

``` r

mar(companydata)
```

    ## Can't tell whether the data are MAR or MNAR. The MNAR check found nothing,
    ## but it isn't strong enough here to rule MNAR out.
    ## 
    ## What would help:
    ## - An instrument for `product_rating` and `employees`. An instrument is a
    ##   fully recorded column that is linked to the column with gaps but doesn't
    ##   itself affect whether values go missing. For example, last year's staff
    ##   count is an instrument for this year's.
    ##   Try: mar(data, instrument = c(employees = "employees_last_year"))
    ##   Only if `employees_last_year` doesn't itself affect whether `employees`
    ##   is missing.
    ##   No candidate in your data for `product_rating`: consider adding one.
    ## 
    ## For the statistics behind this, use verbose = TRUE.

``` r

mar(companydata, instrument = c(employees = "employees_last_year"))
```

    ## MNAR in `employees` (confident): whether a value is missing depends on the
    ## missing value itself.
    ## 
    ## For the statistics behind this, use verbose = TRUE.

[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) needs an
*instrument* to give a confident answer: a fully recorded column linked
to the column with gaps that doesn’t affect whether values go missing.
Without one it can’t tell MAR from MNAR, as above. See
[`vignette("background")`](https://noahhellen.github.io/missr/articles/background.md)
for why, and for what each test assumes.

With `model = TRUE`,
[`missr()`](https://noahhellen.github.io/missr/reference/missr.md) also
gives a best guess when it can’t tell, from a model learned on thousands
of datasets with known mechanisms (experimental):

``` r

missr(companydata, model = TRUE)
```

    ## Probably MNAR in `employees` (estimated probability 66%): whether a value
    ## is missing seems to depend on the missing value itself. Going by the other
    ## columns, the missing values of `employees` would be lower than the recorded
    ## ones (about 194 on average, against 274), so low values seem to be the ones
    ## going missing. This is a best guess learned from thousands of datasets with
    ## known mechanisms, not a proof: the data alone can't settle it.
    ## 
    ##   MCAR (Little's test):          not MCAR (p < 0.001)
    ##   Gaps follow a recorded column: yes (smallest adjusted p < 0.001)
    ##   MNAR (score test):             no evidence of MNAR, not ruled out (smallest adjusted p = 0.84)
    ##   Learned model, per column:     `product_rating`: MCAR 72% (MNAR 27%, MAR 1%)
    ##                                  `employees`: MNAR 66% (MAR 34%, MCAR 0%)
    ## 
    ## What would help:
    ## - An instrument for `product_rating` and `employees`. An instrument is a
    ##   fully recorded column that is linked to the column with gaps but doesn't
    ##   itself affect whether values go missing. For example, last year's staff
    ##   count is an instrument for this year's.
    ##   Try: missr(data, instrument = c(employees = "employees_last_year"))
    ##   Only if `employees_last_year` doesn't itself affect whether `employees`
    ##   is missing.
    ##   No candidate in your data for `product_rating`: consider adding one.
    ## 
    ## For the statistics behind this, use verbose = TRUE.

This package also provides several toy datasets:

- MCAR
  - `animalhealth`
  - `pollutionlevels`
- MAR
  - `healthcheck`
- MNAR
  - `companydata`
- No missing data
  - `testscores`

It also provides `missr_benchmarks`: 60 datasets built from real data
that ships with R, with values removed by known rules (20 MCAR, 20 MAR
and 20 MNAR), each with a valid instrument. missr’s own tests require it
to give at most one wrong confident answer on them, and with instruments
a confident, correct answer on most of them.

## Why was missr created?

There is a lack of information and software on practically categorising
missing data.

## References

\[1\] Carpenter JR, Kenward MG. Missing Data in Randomised Controlled
Trials: A Practical Guide. Health Technology Assessment Methodology
Programme; 2007.

\[2\] Pham TM, Pandis N, White IR. Missing data: Issues, concepts,
methods. Seminars in Orthodontics. 2024;30(1):37-44. Statis- tics every
orthodontist should know.

\[3\] van Buuren S. Flexible Imputation of Missing Data, Second Edition.
Chapman and Hall/CRC; 2018.
