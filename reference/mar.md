# Test whether missing data are missing at random (MAR)

**\[stable\]**

`mar()` and
[`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md) run the
same tests and give the same answer. Use whichever name matches the
question you are asking. The result is one verdict for the whole data
frame. missr only states an answer when it is confident; otherwise it
says it can't tell and what would help:

- "MNAR in `x` (confident)": an instrument test found that whether a
  value of `x` is missing depends on the missing value itself.

- "Not MNAR (confident)": every column with gaps had an instrument test
  with enough data to find MNAR, and none did.

- "Can't tell whether the data are MAR or MNAR": with the reason, and
  what would help (usually an instrument, sometimes more rows).

Set `verbose = TRUE` to also see the statistics, hypotheses and
assumptions.

**Without an instrument, `mar()` can't give a confident answer.** On
data from outside the package, the score test alone said MNAR about as
often on MAR data as on MNAR data, so its findings are reported as signs
to follow up, never as an answer. An instrument is a fully recorded
column that is linked to the column with gaps but doesn't itself affect
whether values go missing, such as the same measurement taken earlier or
from another source. If your data has none, consider adding one.

## Usage

``` r
mar(data, instrument = NULL, alpha = 0.01, verbose = FALSE)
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

An object of class `missr_mar`, a list with:

- verdict:

  The verdict.

- overall:

  A one-row
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with `result` and `driven_by`. `result` is `"evidence_of_mnar"` (an
  instrument test found MNAR), `"mnar_ruled_out"` (instrument tests
  ruled MNAR out for every column with gaps), `"mnar_or_mar"` (a score
  test found signs of MNAR that are not confirmed),
  `"no_evidence_of_mnar"` (nothing found, but MNAR not ruled out) or
  `"not_testable"`. `driven_by` lists the columns with evidence of MNAR,
  or for `"mnar_or_mar"` the columns where it is unclear.

- tests:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per test: `variable`, `test` (`"score"` or
  `"instrument"`), `instrument`, `statistic` (z for the score test,
  likelihood ratio for the instrument test), `p_value`, `p_adjusted`
  (Holm), `power` (instrument test only), `conclusion` and `note`.
  `conclusion` is "Not asked" for a column whose every gap is a question
  not asked.

- link:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per column with gaps: `variable`, `p_value` and
  `p_adjusted` (Holm) of a check of whether its gaps follow any fully
  recorded column, in a straight line or a curve.
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  uses it to tell MCAR from MAR.

- candidates:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  of suggested instruments that were not used.

- skips:

  A
  [`tibble::tibble()`](https://tibble.tidyverse.org/reference/tibble.html)
  with one row per column with questions not asked (see "Before
  testing"): `variable`, `asked_when` (the rule), `not_asked` (rows
  where it was not asked) and `missing_answers` (gaps where it was
  asked). Empty for most data.

- assumptions:

  What missr assumed about the data before testing, as lines of text,
  printed with the result. Empty for most data.

- alpha, instrument, verbose:

  The arguments used.

## Details

**Why MAR needs an assumption to test.** Data are MAR when whether a
value is missing depends only on values that were recorded. Data are
MNAR when it also depends on the missing values themselves. Because
those values are missing, the data alone can never tell MAR and MNAR
apart (Molenberghs et al. 2008). Every test of MAR therefore adds an
assumption. `mar()` offers two:

- **Score test** (always run). Wang, Lu & Liu (2023) assume that the
  chance a value is missing follows a logistic model that is linear in
  the fully recorded columns and the value itself, and they test whether
  the value's coefficient is zero. The column's average is modelled as a
  smooth function of the fully recorded columns (natural cubic splines
  for numeric columns, dummy variables for factors). The test draws its
  information from recorded information that predicts the value but is
  assumed not to drive missingness. An instrument is left out of the
  missingness model, which is what gives the test most of its power.
  Without one, only the straight-line shape of the missingness model
  separates the two, so power is limited. A rejection can also mean the
  working models are wrong rather than that the data are MNAR.

- **Instrument test** (run when you name an instrument). An instrument
  is a fully recorded column that is linked to the column with gaps but
  does not itself affect whether values go missing. For example, last
  year's employee count predicts this year's, but does not make a firm
  skip the question. Under MAR the instrument should not predict
  missingness once the other columns are accounted for. Under MNAR it
  does, because it carries information about the missing values. The two
  logistic models are compared with a likelihood ratio test (after
  Breunig 2019).

**Why `mar()` never picks an instrument.** Whether a column is a valid
instrument cannot be checked from the data. The column most linked to
the column with gaps is often the one that drives its missingness, and
using it would produce false alarms (in missr's benchmarks, picking the
most correlated column wrongly reported MNAR on 5 of 8 MAR datasets).
`mar()` lists fully recorded numeric columns correlated with the column
with gaps (\|r\| \>= 0.3) as candidates for you to judge.

**One verdict for the data frame.** The tests run once per column with
gaps, using only fully recorded columns as covariates. This is slightly
stricter than Rubin's definition of MAR. All p-values are Holm-adjusted
together.

**When missingness bends.** The score test assumes that the chance a
value is missing follows a straight line (on the logistic scale) in the
fully recorded columns. If it bends instead, e.g. values are missing
only below some age, the score test can mistake the bend for MNAR. So
each score test is paired with a check that compares the straight-line
model with a spline model (likelihood ratio test at level `alpha`), and
the note says when that is why the result is unclear.

**When MNAR is ruled out.** An instrument test that finds nothing rules
MNAR out only if it had enough data to find it: a power of at least 80%
to detect MNAR where the odds of a value going missing double for each
standard deviation of the value, whether missingness rises with the
value or at both extremes. The instrument enters the test as a straight
line and a square, so it can catch both. Power depends on the number of
rows, the share missing, and how much the instrument explains about the
column beyond the other columns.

**Before testing.** Some data have structure in their gaps that would
stop the tests running. missr accounts for it and lists what it assumed
under "What missr assumed about your data" in the print-out (and in
`assumptions`). Each step only changes columns that could not be tested
otherwise, so data without such structure give the same results as missr
2.3.1.

- *Questions not asked.* When a column with gaps is missing in every row
  where a fully recorded column has certain values (at least 20 rows),
  and the fully recorded columns separate its missing and recorded rows,
  missr reads those gaps as questions not asked, as when a questionnaire
  skips questions that don't apply ("If yes: ..."). They are not missing
  answers, so the column is tested only on the rows where it was asked
  (up to three such rules per column, see `skips`). A column whose every
  gap is a question not asked is reported as "Not asked" and doesn't
  count towards the verdict.

- *Ordered categories.* A column with gaps that is an ordered factor, or
  a factor whose 3 or more levels are all numbers, is tested as numbers:
  1, 2, 3, ... in the order of its levels, or the numbers themselves.

- *Other categories.* A column with gaps with 3 to 20 unordered
  categories is tested one category at a time as a yes/no column. Its
  p-value is the smallest one times the number of categories
  (Bonferroni).

- *Fewer columns compared.* When the fully recorded columns together
  separate a column's missing and recorded rows, usually because it has
  too few gaps for that many columns, the score test uses only the
  columns most linked to its gaps that don't separate them: one per 10
  gaps, at least one. If a column left out drives the gaps, the score
  test can mistake that for MNAR.

## References

Wang H, Lu Z, Liu Y. Score test for missing at random or not under
logistic missingness models. Biometrics. 2023.
[doi:10.1111/biom.13666](https://doi.org/10.1111/biom.13666)

Breunig C. Testing missing at random using instrumental variables.
Journal of Business & Economic Statistics. 2019.
[doi:10.1080/07350015.2017.1302879](https://doi.org/10.1080/07350015.2017.1302879)

Molenberghs G, Beunckens C, Sotto C, Kenward MG. Every missingness not
at random model has a missingness at random counterpart with equal fit.
Journal of the Royal Statistical Society: Series B. 2008;70(2):371-88.
[doi:10.1111/j.1467-9868.2007.00640.x](https://doi.org/10.1111/j.1467-9868.2007.00640.x)

## See also

[`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md) for the
same tests under another name,
[`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) to test
for MCAR.

## Examples

``` r
mar(healthcheck)
#> Can't tell whether the data are MAR or MNAR. The MNAR check found nothing,
#> but it isn't strong enough here to rule MNAR out.
#> 
#> What would help:
#> - An instrument for `rbc`. An instrument is a fully recorded column that is
#>   linked to the column with gaps but doesn't itself affect whether values
#>   go missing. For example, last year's staff count is an instrument for
#>   this year's.
#>   No candidate in your data for `rbc`: consider adding one.
#> 
#> For the statistics behind this, use verbose = TRUE.

res <- mar(companydata, instrument = c(employees = "employees_last_year"))
res
#> MNAR in `employees` (confident): whether a value is missing depends on the
#> missing value itself.
#> 
#> For the statistics behind this, use verbose = TRUE.
print(res, verbose = TRUE)
#> MNAR in `employees` (confident): whether a value is missing depends on the
#> missing value itself.
#> 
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
res$tests
#> # A tibble: 3 × 9
#>   variable      test  instrument statistic  p_value p_adjusted  power conclusion
#>   <chr>         <chr> <chr>          <dbl>    <dbl>      <dbl>  <dbl> <chr>     
#> 1 product_rati… score NA            -0.808 4.19e- 1   4.19e- 1 NA     No eviden…
#> 2 employees     score employees…     7.39  1.44e-13   4.33e-13 NA     Evidence …
#> 3 employees     inst… employees…    56.6   5.06e-13   1.01e-12  0.237 Evidence …
#> # ℹ 1 more variable: note <chr>
```
