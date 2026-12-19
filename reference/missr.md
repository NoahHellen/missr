# Find how data went missing: MCAR, MAR or MNAR

**\[experimental\]**

`missr()` is the one-call entry point to the package. It runs
[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) on the
same data and gives one verdict. It names a mechanism only when formal
tests back it: "MCAR (confident)", "MAR (confident)" or "MNAR in `x`
(confident)". MAR and MNAR need an instrument for this. Otherwise it
says what is unclear and what would help.

With `model = TRUE`, missr also runs a model learned from thousands of
datasets with known mechanisms. When the formal tests can't settle it,
it then gives the most likely mechanism with its estimated probability,
e.g. "Most likely MNAR in `x` (estimated probability 87%)", "Probably
MAR (68%)" or "Leaning towards MCAR (55%), but MNAR is also possible
(40%)". The data alone can't prove MAR or MNAR, so this best guess is
never called confident. `model = TRUE` is experimental: the model was
checked on simulated gaps in real data, not yet on real gaps.

By default the result prints in plain words for readers new to missing
data: what MCAR, MAR and MNAR mean, the answer, what missr found and
what it means for handling the gaps. Set `verbose = TRUE` to see the
tests instead, with their statistics, hypotheses and assumptions.

## Usage

``` r
missr(
  data,
  instrument = NULL,
  alpha = 0.01,
  model = FALSE,
  verbose = FALSE,
  labels = NULL
)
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

- model:

  If `TRUE`, also run the learned model and give its best guess when the
  formal tests can't settle the mechanism. Experimental. Default
  `FALSE`.

- verbose:

  If `TRUE`, print the statistics, hypotheses and assumptions as well as
  the verdict. Only affects printing: the returned object always holds
  every number.

- labels:

  Optional: what columns mean, as a named character vector, e.g.
  `c(wage = "Monthly wage", hours = "Hours worked per week")`. Used only
  for the likely story. Labels stored in the data (attribute `"label"`)
  are used when this is not given.

## Value

An object of class `missr_result`, a list with:

- verdict:

  The verdict.

- mechanism:

  `"MCAR"`, `"MAR"` or `"MNAR"`: the confident answer if there is one,
  otherwise the model's best guess with `model = TRUE`. `NA` if neither
  gives an answer.

- probability:

  The estimated probability of `mechanism` for a best guess; `NA` when
  missr is confident or `model = FALSE`.

- confident:

  `TRUE` when formal tests back `mechanism`.

- columns:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per classified column with gaps: `variable`, `likely`
  (its most likely mechanism) and the probabilities `MCAR`, `MAR` and
  `MNAR`, and `reason`: why, in terms of the data. Empty when
  `model = FALSE`.

- next_steps:

  What would let missr give a confident answer, as lines of text (empty
  when nothing would help or it is already confident).

- findings:

  What missr found in the gaps, in plain words, as the lines printed
  under "What missr found": which column each column's gaps follow,
  whether the missing values were probably high or low, which columns go
  missing together, and what each pattern means for MCAR, MAR and MNAR.

- mcar:

  The full
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md)
  result.

- mar:

  The full
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) result.

- alpha, instrument, model, verbose:

  The arguments used.

- assumptions:

  What missr assumed about the data before testing (see "Before testing"
  in [`mar()`](https://noahhellen.github.io/missr/reference/mar.md)), as
  lines of text, printed with the result. Empty for most data.

- story:

  A likely story behind the gaps, as lines of text, printed with the
  result (see "A likely story"). Empty when missr names no mechanism.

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

Each test runs at level `alpha`, default 0.01.

**The model (`model = TRUE`).** For each column with gaps, missr
computes 18 statistics that carry information about how its values went
missing, and a multinomial logistic model turns them into probabilities
of MCAR, MAR and MNAR (`columns` in the result). Besides Little's test,
the link check and the score test, the statistics include:

- *Index sufficiency.* If values go missing because of their own size
  (self-masking), whether a value is missing depends on the recorded
  columns only through the column's predicted value (every recorded
  column acts as a shadow variable; Miao & Tchetgen Tchetgen 2016).
  Under MAR it depends on whichever columns drive it.

- *Steepness.* Under self-masking, missingness can only change with the
  predicted value as fast as the noise around that prediction allows. A
  sharper step points to MAR.

- *The cross check.* With two or more columns with gaps, MAR implies
  that whether one column is missing is unrelated to the other columns'
  values once the fully recorded columns are known (Mohan & Pearl 2014).

The model was trained on 4,500 datasets made by removing values, under
known and varied rules, from 32 real datasets (mostly from OpenML). On
1,800 test datasets from 16 other real datasets, its best guess was
right 75% of the time (MCAR 82%, MAR 74%, MNAR 70%), against 61% for
missr 2.1.0. The probabilities are calibrated: answers given at over 90%
were right 92% of the time. Formal results override the model for their
column: an instrument test that finds MNAR makes the column MNAR, one
that rules MNAR out sets its MNAR probability to zero, and gaps that
follow a recorded column can't be MCAR.

Each column also gets a reason in plain words, from the data: for MAR,
the recorded column its gaps follow most closely and how (e.g. "`income`
is missing more often where `age` is higher"); for MNAR, whether the
missing values would be high or low going by the other columns. The
verdict includes the reasons for the columns that decide it. missr only
sees column names and numbers; what the pattern means (older people
skipping questions about money, say) is for you to judge.

The data frame gets the "worst" mechanism among its columns: MNAR if any
column is most likely MNAR, otherwise MAR if any is, otherwise MCAR. Its
probability is that of the column deciding it.

**Limits.** The best guess learns which patterns usually go with which
mechanism; it can't see the missing values. It is weakest when a column
can't be predicted from the others (then self-masking leaves no trace;
Berrett & Samworth 2023), when values go missing at both extremes or in
the middle, and when data are missing by design along the column's best
predictor (e.g. everyone under some age), which looks like MNAR. Columns
with gaps that are unordered factors with more than two levels are not
classified. Questions not asked (see "Before testing" in
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md)) are
classified on the rows where they were asked.

The model was trained on data with 150 to 2,000 rows, up to about 10
fully recorded covariates and 1 to 3 columns with gaps. Far beyond that
(more than 5,000 rows, 20 fully recorded covariates or 6 columns with
gaps) its guesses can't be trusted. Such data, if they have at least
2,000 rows, are guessed from pieces instead: for each column with gaps,
5 random pieces of about 2,000 rows, each with the 3 fully recorded
columns most linked to its gaps, 6 others at random and 2 other columns
with gaps, go to a second model trained on such pieces of made-up
questionnaires, and its answers are averaged (averaging over random sets
of columns, as the PKLM test of Spohn et al. 2025 does). A column is
called MNAR only when its averaged probability is at least 80%: on test
questionnaires, 98% of columns called MNAR this way were MNAR, but only
about 1 in 7 MNAR columns was found. So from pieces, MAR or MCAR means
"no column is clearly MNAR", and is always worded "leaning towards".
Smaller data beyond the range get no best guess. Either way missr says
what it did under "What missr assumed about your data".

**A likely story.** Whenever missr names a mechanism, it also tells a
likely story behind the gaps in everyday words, clearly marked as a
guess. For MAR: which recorded column the gaps follow most, in which
group they are more common (e.g. "people with higher hours worked", with
the share missing in and outside it), other columns the gaps follow, and
a plausible reason. For MNAR: whether high or low values seem to be
going missing and why that might be, and, if the gaps also follow a
recorded column, the MAR story that would explain them instead. For
MCAR: the kinds of chance events that look like it. Reasons are picked
from common topics recognised in a column's name or label (age, sex,
education, income, work, migration or language, health, region),
otherwise a general one. missr can't know why values went missing: check
whether the story fits how the data were collected. Labels are read from
the data (attribute `"label"`, and value labels in `"labels"`, as set
when haven reads SPSS or Stata files) or given in `labels`. When the
columns a story names have no labels, it ends with a tip showing how to
add them, with those columns filled in.

See [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) for
what an instrument is and how the tests work, and
[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) for
Little's test.

## References

Miao W, Tchetgen Tchetgen EJ. On varieties of doubly robust estimators
under missingness not at random with a shadow variable. Biometrika.
2016;103(2):475-82.
[doi:10.1093/biomet/asw016](https://doi.org/10.1093/biomet/asw016)

Mohan K, Pearl J. On the testability of models with missing data.
Proceedings of AISTATS. 2014;33:643-50.

Berrett TB, Samworth RJ. Optimal nonparametric testing of Missing
Completely At Random and its connections to compatibility. Annals of
Statistics. 2023;51(5):2170-93.
[doi:10.1214/23-AOS2326](https://doi.org/10.1214/23-AOS2326)

Spohn M-L, Naef J, Michel L, Meinshausen N. PKLM: A flexible MCAR test
using classification. Psychometrika. 2025;90:280-303. arXiv:2109.10150.

Collins LM, Schafer JL, Kam C-M. A comparison of inclusive and
restrictive strategies in modern missing data procedures. Psychological
Methods. 2001;6:330-51.

## See also

[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) and
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) for the
individual tests.

## Examples

``` r
missr(pollutionlevels)
#> Values can go missing in three ways:
#>   MCAR  Missing completely at random: pure chance decides which values
#>         are lost, like a coin toss.
#>   MAR   Missing at random (despite the name, not pure chance): the gaps
#>         depend on other columns you recorded. For example, older people
#>         skip a question more often.
#>   MNAR  Missing not at random: the gaps depend on the missing values
#>         themselves. For example, people with high incomes don't report
#>         their income.
#> 
#> Answer: can't tell yet. With this few rows, missr can't tell pure chance
#> from a pattern.
#> 
#> What missr found:
#> 
#> 1. The gaps in `noise` are spread evenly. About 50% of its values are
#>    missing, and rows with a gap look like complete rows, with similar
#>    values in the other columns.
#>    - That fits MCAR. It's what pure chance looks like: for example, a
#>      recording failing now and then for reasons unrelated to the values.
#>      But with this few rows, a pattern could be missed.
#>    - No sign of MAR: the gaps don't follow `light`, `visual` or `air`. If
#>      gaps were more common for some values of another column, that would
#>      point to MAR.
#> 
#> 2. missr can't rule out MNAR. If values went missing because they were
#>    extreme (say, too high to measure), the gaps could still look evenly
#>    spread.
#>    - missr's check found no sign of MNAR, but isn't strong enough here to
#>      rule it out.
#> 
#> What this means for you:
#>   Think about why values could be missing in your study: knowing how the
#>   data were collected often settles it.
#> 
#> For missr's best guess, use model = TRUE.
#> For the tests and numbers behind this, use verbose = TRUE.

missr(companydata)
#> Values can go missing in three ways:
#>   MCAR  Missing completely at random: pure chance decides which values
#>         are lost, like a coin toss.
#>   MAR   Missing at random (despite the name, not pure chance): the gaps
#>         depend on other columns you recorded. For example, older people
#>         skip a question more often.
#>   MNAR  Missing not at random: the gaps depend on the missing values
#>         themselves. For example, people with high incomes don't report
#>         their income.
#> 
#> Answer: not pure chance, so not MCAR. Something decides which values go
#> missing, but missr can't tell whether it is other columns you recorded
#> (MAR) or the missing values themselves (MNAR).
#> 
#> What missr found:
#> 
#> 1. `employees` is missing more often where `employees_last_year` is lower
#>    (`employees_last_year` averages 189.9 where `employees` is missing,
#>    against 276.9 where it was recorded).
#>    - So it isn't MCAR: pure chance wouldn't make the gaps follow
#>      `employees_last_year`.
#>    - It fits MAR: something linked to lower `employees_last_year` may stop
#>      `employees` being recorded, whatever its value.
#> 
#> 2. `employees_last_year` also predicts `employees`: where
#>    `employees_last_year` is higher, `employees` tends to be higher. So the
#>    missing values of `employees` were probably low (about 194.7 on average,
#>    going by `employees_last_year`, against 274.1 for the recorded ones).
#>    - That fits MNAR as well: low values of `employees` themselves may be
#>      what goes unrecorded.
#>    - missr's check found no sign of this, but isn't strong enough here to
#>      rule it out.
#> 
#> Which is right depends on why `employees` is missing: because of lower
#> `employees_last_year` (MAR), or because the values were low (MNAR). How the
#> data were collected usually settles this.
#> 
#> 3. The gaps in `product_rating` are spread evenly. About 10% of its values
#>    are missing, and rows with a gap look like complete rows, with similar
#>    values in the other columns.
#>    - That fits MCAR. It's what pure chance looks like: for example, a
#>      recording failing now and then for reasons unrelated to the values.
#>    - No sign of MAR: the gaps don't follow any of the other columns. If
#>      gaps were more common for some values of another column, that would
#>      point to MAR.
#> 
#> 4. missr can't rule out MNAR for `product_rating`. If values went missing
#>    because they were extreme (say, too high to measure), the gaps could
#>    still look evenly spread.
#>    - missr's check found no sign of MNAR, but isn't strong enough here to
#>      rule it out.
#> 
#> What this means for you:
#>   Don't just drop the rows with gaps: the rows left may not represent the
#>   whole data. Filling the gaps in using the other columns (multiple
#>   imputation, e.g. the mice package) handles MAR. In case it is MNAR, also
#>   check how much your results change if the missing values were higher or
#>   lower than the filled-in ones (a sensitivity analysis).
#> 
#> What would help:
#> - An instrument for `product_rating` and `employees`. An instrument is a
#>   fully recorded column that is linked to the column with gaps but doesn't
#>   itself affect whether values go missing. For example, last year's staff
#>   count is an instrument for this year's.
#>   Try: missr(data, instrument = c(employees = "employees_last_year"))
#>   Only if `employees_last_year` doesn't itself affect whether `employees`
#>   is missing.
#>   No candidate in your data for `product_rating`: consider adding one.
#> 
#> For missr's best guess, use model = TRUE.
#> For the tests and numbers behind this, use verbose = TRUE.

# The learned model's best guess (experimental)
res <- missr(companydata, model = TRUE)
res$mechanism
#> [1] "MNAR"
res$probability
#> [1] 0.6610467
res$columns
#> # A tibble: 2 × 6
#>   variable       likely  MCAR    MAR  MNAR reason                               
#>   <chr>          <chr>  <dbl>  <dbl> <dbl> <chr>                                
#> 1 product_rating MCAR   0.719 0.0110 0.270 Rows where `product_rating` is missi…
#> 2 employees      MNAR   0     0.339  0.661 Going by the other columns, the miss…

res <- missr(companydata, instrument = c(employees = "employees_last_year"))
res
#> Values can go missing in three ways:
#>   MCAR  Missing completely at random: pure chance decides which values
#>         are lost, like a coin toss.
#>   MAR   Missing at random (despite the name, not pure chance): the gaps
#>         depend on other columns you recorded. For example, older people
#>         skip a question more often.
#>   MNAR  Missing not at random: the gaps depend on the missing values
#>         themselves. For example, people with high incomes don't report
#>         their income.
#> 
#> Answer: MNAR in `employees`. Whether a value is missing depends on the
#> value itself.
#> 
#> A likely story (a guess from the patterns, not a finding):
#> For example, where `employees` would be low, it may not have been given (it
#> can feel like an admission), or the measurement may not detect values that
#> low. That would be MNAR: the gaps depend on the missing values themselves.
#> A column you didn't record that drives the gaps would look the same. Check
#> whether this fits how your data were collected.
#> 
#> Tip: this story would be clearer if missr knew what your columns mean. Tell
#> it what each one records, for example:
#>   missr(data, model = TRUE, labels = c(employees = "..."))
#> with the question or measurement in place of each "..." (e.g. "Works full
#> time"). If your data come from SPSS or Stata, read them with
#> haven::read_sav() or haven::read_dta() instead: their labels come along and
#> missr uses them.
#> 
#> What missr found:
#> 
#> 1. `employees` is missing more often where `employees_last_year` is lower
#>    (`employees_last_year` averages 189.9 where `employees` is missing,
#>    against 276.9 where it was recorded).
#>    - So it isn't MCAR: pure chance wouldn't make the gaps follow
#>      `employees_last_year`.
#>    - On its own, this would fit MAR: something linked to lower
#>      `employees_last_year` may stop `employees` being recorded, whatever
#>      its value.
#> 
#> 2. `employees_last_year` also predicts `employees`: where
#>    `employees_last_year` is higher, `employees` tends to be higher. So the
#>    missing values of `employees` were probably low (about 194.7 on average,
#>    going by `employees_last_year`, against 274.1 for the recorded ones).
#>    - That fits MNAR as well: low values of `employees` themselves may be
#>      what goes unrecorded.
#>    - missr's instrument check confirms MNAR.
#> 
#> 3. The gaps in `product_rating` are spread evenly. About 10% of its values
#>    are missing, and rows with a gap look like complete rows, with similar
#>    values in the other columns.
#>    - That fits MCAR. It's what pure chance looks like: for example, a
#>      recording failing now and then for reasons unrelated to the values.
#>    - No sign of MAR: the gaps don't follow any of the other columns. If
#>      gaps were more common for some values of another column, that would
#>      point to MAR.
#> 
#> 4. missr can't rule out MNAR for `product_rating`. If values went missing
#>    because they were extreme (say, too high to measure), the gaps could
#>    still look evenly spread.
#>    - missr's check found no sign of MNAR, but isn't strong enough here to
#>      rule it out.
#> 
#> What this means for you:
#>   Neither dropping rows nor filling gaps in from the other columns fully
#>   fixes this, because the missing values differ in a way the data can't
#>   show. Check how much your results change under different guesses about
#>   the missing values (a sensitivity analysis).
#> 
#> For the tests and numbers behind this, use verbose = TRUE.
res$mechanism
#> [1] "MNAR"
print(res, verbose = TRUE)
#> MNAR in `employees` (confident): whether a value is missing depends on the
#> missing value itself.
#> 
#> A likely story (a guess from the patterns, not a finding):
#> For example, where `employees` would be low, it may not have been given (it
#> can feel like an admission), or the measurement may not detect values that
#> low. That would be MNAR: the gaps depend on the missing values themselves.
#> A column you didn't record that drives the gaps would look the same. Check
#> whether this fits how your data were collected.
#> 
#> Tip: this story would be clearer if missr knew what your columns mean. Tell
#> it what each one records, for example:
#>   missr(data, model = TRUE, labels = c(employees = "..."))
#> with the question or measurement in place of each "..." (e.g. "Works full
#> time"). If your data come from SPSS or Stata, read them with
#> haven::read_sav() or haven::read_dta() instead: their labels come along and
#> missr uses them.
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
