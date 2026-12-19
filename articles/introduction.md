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

[`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
prints in plain words: what MCAR, MAR and MNAR mean, its answer, what it
found in your data and what that means for how you handle the gaps. Each
finding says which mechanism the pattern points to and a possible cause,
in terms of your columns. When missr can’t tell, it says what would
help. [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md)
and [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) print
a short verdict, such as “MNAR in `employees` (confident)”. Add
`verbose = TRUE` to see the tests and their numbers.

``` r

library(missr)
missr(healthcheck)
```

    ## Values can go missing in three ways:
    ##   MCAR  Missing completely at random: pure chance decides which values
    ##         are lost, like a coin toss.
    ##   MAR   Missing at random (despite the name, not pure chance): the gaps
    ##         depend on other columns you recorded. For example, older people
    ##         skip a question more often.
    ##   MNAR  Missing not at random: the gaps depend on the missing values
    ##         themselves. For example, people with high incomes don't report
    ##         their income.
    ## 
    ## Answer: not pure chance, so not MCAR. Something decides which values go
    ## missing, but missr can't tell whether it is other columns you recorded
    ## (MAR) or the missing values themselves (MNAR).
    ## 
    ## What missr found:
    ## 
    ## 1. `rbc` is missing more often where `age` is lower (`age` averages 16.5
    ##    where `rbc` is missing, against 49.7 where it was recorded).
    ##    - So it isn't MCAR: pure chance wouldn't make the gaps follow `age`.
    ##    - It fits MAR: something linked to lower `age` may stop `rbc` being
    ##      recorded, whatever its value.
    ##    - It could still be MNAR, if the values of `rbc` themselves decide what
    ##      goes missing. missr's check found no sign of this, but isn't strong
    ##      enough here to rule it out.
    ## 
    ## What this means for you:
    ##   Don't just drop the rows with gaps: the rows left may not represent the
    ##   whole data. Filling the gaps in using the other columns (multiple
    ##   imputation, e.g. the mice package) handles MAR. In case it is MNAR, also
    ##   check how much your results change if the missing values were higher or
    ##   lower than the filled-in ones (a sensitivity analysis).
    ## 
    ## What would help:
    ## - An instrument for `rbc`. An instrument is a fully recorded column that is
    ##   linked to the column with gaps but doesn't itself affect whether values
    ##   go missing. For example, last year's staff count is an instrument for
    ##   this year's.
    ##   No candidate in your data for `rbc`: consider adding one.
    ## 
    ## For missr's best guess, use model = TRUE.
    ## For the tests and numbers behind this, use verbose = TRUE.

``` r

missr(companydata, instrument = c(employees = "employees_last_year"))
```

    ## Values can go missing in three ways:
    ##   MCAR  Missing completely at random: pure chance decides which values
    ##         are lost, like a coin toss.
    ##   MAR   Missing at random (despite the name, not pure chance): the gaps
    ##         depend on other columns you recorded. For example, older people
    ##         skip a question more often.
    ##   MNAR  Missing not at random: the gaps depend on the missing values
    ##         themselves. For example, people with high incomes don't report
    ##         their income.
    ## 
    ## Answer: MNAR in `employees`. Whether a value is missing depends on the
    ## value itself.
    ## 
    ## A likely story (a guess from the patterns, not a finding):
    ## For example, where `employees` would be low, it may not have been given (it
    ## can feel like an admission), or the measurement may not detect values that
    ## low. That would be MNAR: the gaps depend on the missing values themselves.
    ## A column you didn't record that drives the gaps would look the same. Check
    ## whether this fits how your data were collected.
    ## 
    ## Tip: this story would be clearer if missr knew what your columns mean. Tell
    ## it what each one records, for example:
    ##   missr(data, model = TRUE, labels = c(employees = "..."))
    ## with the question or measurement in place of each "..." (e.g. "Works full
    ## time"). If your data come from SPSS or Stata, read them with
    ## haven::read_sav() or haven::read_dta() instead: their labels come along and
    ## missr uses them.
    ## 
    ## What missr found:
    ## 
    ## 1. `employees` is missing more often where `employees_last_year` is lower
    ##    (`employees_last_year` averages 189.9 where `employees` is missing,
    ##    against 276.9 where it was recorded).
    ##    - So it isn't MCAR: pure chance wouldn't make the gaps follow
    ##      `employees_last_year`.
    ##    - On its own, this would fit MAR: something linked to lower
    ##      `employees_last_year` may stop `employees` being recorded, whatever
    ##      its value.
    ## 
    ## 2. `employees_last_year` also predicts `employees`: where
    ##    `employees_last_year` is higher, `employees` tends to be higher. So the
    ##    missing values of `employees` were probably low (about 194.7 on average,
    ##    going by `employees_last_year`, against 274.1 for the recorded ones).
    ##    - That fits MNAR as well: low values of `employees` themselves may be
    ##      what goes unrecorded.
    ##    - missr's instrument check confirms MNAR.
    ## 
    ## 3. The gaps in `product_rating` are spread evenly. About 10% of its values
    ##    are missing, and rows with a gap look like complete rows, with similar
    ##    values in the other columns.
    ##    - That fits MCAR. It's what pure chance looks like: for example, a
    ##      recording failing now and then for reasons unrelated to the values.
    ##    - No sign of MAR: the gaps don't follow any of the other columns. If
    ##      gaps were more common for some values of another column, that would
    ##      point to MAR.
    ## 
    ## 4. missr can't rule out MNAR for `product_rating`. If values went missing
    ##    because they were extreme (say, too high to measure), the gaps could
    ##    still look evenly spread.
    ##    - missr's check found no sign of MNAR, but isn't strong enough here to
    ##      rule it out.
    ## 
    ## What this means for you:
    ##   Neither dropping rows nor filling gaps in from the other columns fully
    ##   fixes this, because the missing values differ in a way the data can't
    ##   show. Check how much your results change under different guesses about
    ##   the missing values (a sensitivity analysis).
    ## 
    ## For the tests and numbers behind this, use verbose = TRUE.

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

    ## Values can go missing in three ways:
    ##   MCAR  Missing completely at random: pure chance decides which values
    ##         are lost, like a coin toss.
    ##   MAR   Missing at random (despite the name, not pure chance): the gaps
    ##         depend on other columns you recorded. For example, older people
    ##         skip a question more often.
    ##   MNAR  Missing not at random: the gaps depend on the missing values
    ##         themselves. For example, people with high incomes don't report
    ##         their income.
    ## 
    ## Answer: not pure chance, so not MCAR. Something decides which values go
    ## missing, but missr can't tell whether it is other columns you recorded
    ## (MAR) or the missing values themselves (MNAR).
    ## 
    ## Best guess: probably MNAR (66% likely): whether a value of `employees` is
    ## missing seems to depend on the value itself. This guess comes from a model
    ## trained on thousands of datasets where the cause was known. It is not
    ## proof.
    ## 
    ## Per column:
    ##   `product_rating`: MCAR 72%, MNAR 27%, MAR 1%
    ##   `employees`: MNAR 66%, MAR 34%, MCAR 0%
    ## 
    ## A likely story (a guess from the patterns, not a finding):
    ## For example, where `employees` would be low, it may not have been given (it
    ## can feel like an admission), or the measurement may not detect values that
    ## low. That would be MNAR: the gaps depend on the missing values themselves.
    ## A column you didn't record that drives the gaps would look the same. But
    ## the gaps also follow `employees_last_year`: they are more common among rows
    ## with lower `employees_last_year` (about 48% missing, against 15%). If that
    ## is what decides, not the values themselves, it is MAR instead: for example,
    ## for them the value may have been harder or less important to record, or may
    ## not have applied. Check whether this fits how your data were collected.
    ## 
    ## Tip: this story would be clearer if missr knew what your columns mean. Tell
    ## it what each one records, for example:
    ##   missr(data, model = TRUE, labels = c(employees = "...", employees_last_year = "..."))
    ## with the question or measurement in place of each "..." (e.g. "Works full
    ## time"). If your data come from SPSS or Stata, read them with
    ## haven::read_sav() or haven::read_dta() instead: their labels come along and
    ## missr uses them.
    ## 
    ## What missr found:
    ## 
    ## 1. `employees` is missing more often where `employees_last_year` is lower
    ##    (`employees_last_year` averages 189.9 where `employees` is missing,
    ##    against 276.9 where it was recorded).
    ##    - So it isn't MCAR: pure chance wouldn't make the gaps follow
    ##      `employees_last_year`.
    ##    - It fits MAR: something linked to lower `employees_last_year` may stop
    ##      `employees` being recorded, whatever its value.
    ## 
    ## 2. `employees_last_year` also predicts `employees`: where
    ##    `employees_last_year` is higher, `employees` tends to be higher. So the
    ##    missing values of `employees` were probably low (about 194.7 on average,
    ##    going by `employees_last_year`, against 274.1 for the recorded ones).
    ##    - That fits MNAR as well: low values of `employees` themselves may be
    ##      what goes unrecorded.
    ##    - missr's check found no sign of this, but isn't strong enough here to
    ##      rule it out.
    ## 
    ## Which is right depends on why `employees` is missing: because of lower
    ## `employees_last_year` (MAR), or because the values were low (MNAR). How the
    ## data were collected usually settles this.
    ## 
    ## 3. The gaps in `product_rating` are spread evenly. About 10% of its values
    ##    are missing, and rows with a gap look like complete rows, with similar
    ##    values in the other columns.
    ##    - That fits MCAR. It's what pure chance looks like: for example, a
    ##      recording failing now and then for reasons unrelated to the values.
    ##    - No sign of MAR: the gaps don't follow any of the other columns. If
    ##      gaps were more common for some values of another column, that would
    ##      point to MAR.
    ## 
    ## 4. missr can't rule out MNAR for `product_rating`. If values went missing
    ##    because they were extreme (say, too high to measure), the gaps could
    ##    still look evenly spread.
    ##    - missr's check found no sign of MNAR, but isn't strong enough here to
    ##      rule it out.
    ## 
    ## What this means for you:
    ##   Don't just drop the rows with gaps: the rows left may not represent the
    ##   whole data. Filling the gaps in using the other columns (multiple
    ##   imputation, e.g. the mice package) handles MAR. In case it is MNAR, also
    ##   check how much your results change if the missing values were higher or
    ##   lower than the filled-in ones (a sensitivity analysis).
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
    ## For the tests and numbers behind this, use verbose = TRUE.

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
