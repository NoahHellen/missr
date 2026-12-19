# Changelog

## missr 2.4.0

missr now handles questionnaire-style data, where many columns could not
be tested before. Before testing, it looks for structure in the gaps
that would stop the tests running, accounts for it, and says what it
assumed under “What missr assumed about your data” in every print-out
(also returned as `assumptions`):

- **Questions not asked.** A column missing in every row where a fully
  recorded column has certain values (an “If yes: …” question) is read
  as a question not asked there, not as missing answers. It is tested
  only on the rows where it was asked. The rules found are returned as
  `skips` by
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md). A
  column whose every gap is a question not asked is reported as “Not
  asked” and doesn’t count towards the verdict.
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md)
  leaves such columns out of Little’s test (returned as `left_out`).
- **Ordered categories** with gaps (ordered factors, or factors whose
  levels are all numbers) are tested as numbers.
- **Other categories** with gaps (3 to 20 levels) are tested one
  category at a time as yes/no columns, instead of being “Not testable”.
- **Fewer columns compared.** When the fully recorded columns together
  separate a column’s missing and recorded rows (usually because it has
  too few gaps for that many columns), the score test uses only the
  columns most linked to its gaps that don’t separate them, one per 10
  gaps.

`missr(model = TRUE)` no longer runs its learned model on data far
beyond what it was trained on (more than 5,000 rows, 20 fully recorded
covariates or 6 columns with gaps). On made-up questionnaires of that
size it said MAR for every column, whether the gaps were MAR, MCAR or
MNAR. Instead, data that large with at least 2,000 rows are guessed
**from pieces**: for each column with gaps, 5 random pieces of about
2,000 rows, each with the 3 fully recorded columns most linked to its
gaps, 6 others at random and 2 other columns with gaps, go to a second
model trained on 7,711 such pieces of 800 made-up questionnaires, and
its answers are averaged. Averaging over random sets of columns follows
the PKLM test (Spohn et al. 2025); always keeping the columns most
linked to the gaps follows Collins, Schafer & Kam (2001), who show that
leaving out a cause of the gaps can make MAR look like MNAR. Tested
column by column on 200 other made-up questionnaires and a real
questionnaire (the open Big Five data, about 19,700 respondents) with
gaps added under known mechanisms (1,419 columns):

- A column is called MNAR only when its averaged probability is at least
  80%. Then 66 of 67 columns called MNAR were MNAR, but only about 1 in
  7 MNAR columns was found; the rest came out as MAR or MCAR. With a
  lower bar, questionnaires of 100 columns would usually have some
  column wrongly called MNAR. So from pieces, MAR or MCAR means “no
  column is clearly MNAR”: it is always worded “Leaning towards”, and
  says MNAR can’t be ruled out.
- Columns called MAR were MAR 63% of the time and columns called MCAR
  were MCAR 64% of the time; 82% of MAR columns and 99% of MCAR columns
  were named right.

Smaller data beyond the range (fewer than 2,000 rows) get no best guess,
as before, with the reason. Both are explained under “What missr assumed
about your data”. The scripts are in `data-raw/mechanism_model/`
(`questionnaires.R`, `build_large.R`, `evaluate_large.R`).

**A likely story.** Whenever
[`missr()`](https://noahhellen.github.io/missr/reference/missr.md) names
a mechanism, it now also tells a likely story behind the gaps in
everyday words, marked as a guess (returned as `story`). For MAR it says
which recorded column the gaps follow most and in which group they are
more common, with the share missing, and gives a plausible reason; for
example, on data where wages go missing more for people who work long
hours: “they are more common among people with higher hours worked per
week (about 5% missing, against 1%) … they may have less time, and rush
or stop part way through”. For MNAR it says whether high or low values
seem to go missing and why that might be, and, when the gaps also follow
a recorded column, gives the MAR story that would explain them instead.
Reasons are picked from common topics recognised in a column’s name or
label (age, sex, education, income, work, migration or language, health,
region). Labels come from the data (as haven reads them from SPSS or
Stata files) or the new `labels` argument. missr can’t know why values
went missing, so the story asks the user to check it against how the
data were collected. When the columns a story names have no labels, it
ends with a tip saying the story would be clearer with them, and shows
the call to make with those columns filled in, e.g.
`missr(data, model = TRUE, labels = c(q1 = "...", q7 = "..."))`, or
suggests reading SPSS or Stata files with haven to keep their labels.
This adds the story to print-outs that name a mechanism; no test result
or best guess changes.

Long print-outs are shorter: lists of more than 9 columns end with “and
12 more columns”, and per-column lines stop after 10 (everything is
still in the result). The learned model cross checks each column against
at most 10 other columns with gaps, which made `missr(model = TRUE)` on
a made-up 5,000-row questionnaire about 2.5 times faster (121 against
319 seconds).

Apart from the best guess for very large data, each step only changes
columns that missr 2.3.1 could not test, so every other result 2.3.1
gave stays the same. On the bundled and benchmark datasets, with and
without instruments (125 runs), all results are unchanged, and
print-outs only gain the likely story, except in one benchmark,
`mar_Boston_16`: 2.3.1 could not test its column `medv` (the fully
recorded columns separate its 95 gaps), and 2.4.0 tests it against the 9
columns most linked to its gaps (no evidence of MNAR; the verdict is
unchanged).

On a large made-up questionnaire with skip logic, Likert scales and
category questions (about 100 columns with gaps), 2.3.1 could test about
1 column in 10; 2.4.0 tests all but those with fewer than 5 gaps. Its
answer is “Not MCAR, but can’t tell whether it is MAR or MNAR”, with no
sign of MNAR, which is right for those data: without an instrument, the
data alone can’t settle MAR against MNAR. Testing all those columns
takes time:
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) took
about twice as long as 2.3.1 (7.5 against 4 minutes). With
`model = TRUE`, the best guess from pieces is “Leaning towards MAR”,
with no column called MNAR, which is right.

## missr 2.3.1

CRAN release: 2026-12-10

[`missr()`](https://noahhellen.github.io/missr/reference/missr.md) now
prints in plain words, for readers new to missing data. The print-out:

- explains what MCAR, MAR and MNAR mean;
- gives the answer;
- says what missr found in the data, each finding with the mechanism it
  points to and a possible cause in terms of the columns. For example:
  “`score` is missing only where `dis_severity` is”High” (6 of 20 rows)
  … It fits MAR: something about rows where `dis_severity` is “High” may
  stop `score` being recorded”, then “Rows where `dis_severity` is”High”
  also have the highest recorded `score` … So the missing values of
  `score` were probably high too. That fits MNAR as well”;
- says what the answer means for handling the gaps (whether dropping
  rows is safe, when to impute, when to run a sensitivity analysis).

The findings are also returned as `findings`. The tests and their
numbers moved to `verbose = TRUE`, which prints as before. The verdict,
mechanism and every test result are unchanged.

## missr 2.3.0

CRAN release: 2026-12-07

New, experimental: `missr(model = TRUE)` gives a best guess with an
estimated probability when the formal tests can’t settle the mechanism,
from a model learned on thousands of datasets with known mechanisms. The
default is unchanged: without `model = TRUE`, missr only names a
mechanism when it is confident.

| Without an instrument, 1,800 held-out datasets | MCAR (515) | MAR (583) | MNAR (702) | All |
|----|----|----|----|----|
| missr 2.1.0 | 453 (88%) | 375 (64%) | 268 (38%) | 1,096 (61%) |
| missr 2.2.0, and 2.3.0 by default (never guesses) | 0 | 0 | 0 | 0 |
| missr 2.3.0, `model = TRUE` | 423 (82%) | 434 (74%) | 492 (70%) | 1,349 (75%) |

The held-out datasets were made by removing values, under known rules,
from 16 real datasets the model never saw. Answers given at over 90%
probability were right 92% of the time. On the 60 shipped benchmarks
(`missr_benchmarks`) the best guess is right on 59 without an
instrument.

### New features

- `missr(model = TRUE)`. For each column with gaps, missr computes 18
  statistics and a multinomial logistic model turns them into
  probabilities of MCAR, MAR and MNAR. The result has the most likely
  mechanism in `mechanism`, its estimated probability in `probability`,
  and the per-column probabilities in `columns`; the printout adds a
  “Learned model, per column” line. Verdicts say how sure the guess is:
  “Most likely MNAR in `x` (estimated probability 87%)”, “Probably MAR
  (68%)”, or “Leaning towards MCAR (55%)” with the runner-up. Each also
  says why, in terms of the data: for MAR, the recorded column the gaps
  follow most closely (“`rbc` is missing more often where `age` is lower
  (`age` averages 16.5 where `rbc` is missing, against 49.7 where it was
  recorded)”); for MNAR, whether the missing values would be high or low
  going by the other columns. These are also in `columns$reason`. A best
  guess is never called confident: check `confident` before treating it
  as settled. Besides Little’s test (run per column), the link check and
  the score test, the statistics include three new ones from the
  literature:
  - index sufficiency: under self-masking, missingness depends on the
    recorded columns only through the column’s predicted value, as every
    recorded column is then a shadow variable (Miao & Tchetgen Tchetgen
    2016);
  - steepness: under self-masking, missingness can only change with the
    predicted value as fast as the noise around it allows, so a sharper
    step points to MAR;
  - the cross check: with two or more columns with gaps, MAR implies
    that whether one is missing is unrelated to the others’ values once
    the fully recorded columns are known (Mohan & Pearl 2014).

  The model was trained on 4,500 datasets made by removing values, under
  varied rules from the simulation literature, from 32 real datasets
  (mostly from OpenML), with mixed mechanisms across columns in some.
  Formal results override it for their column. The data frame gets the
  “worst” mechanism among its columns. The training and evaluation
  scripts are in `data-raw/mechanism_model/`. See
  [`?missr`](https://noahhellen.github.io/missr/reference/missr.md) for
  the limits.
- [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  returns three new elements: `probability`, `confident` and `columns`.
  With the default `model = FALSE`, `probability` is `NA` and `columns`
  is empty.
- When missr isn’t confident and `model = FALSE`, the printout points to
  `model = TRUE`.

### Bug fixes

- [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) (and
  so [`missr()`](https://noahhellen.github.io/missr/reference/missr.md))
  no longer crashes when a column is an exact combination of others,
  e.g. a total next to its parts. Such columns are left out of Little’s
  test with a warning. Found on the vertebral column data from OpenML,
  where one angle is the sum of two others. If the EM fit still fails,
  the p-value is `NA` instead of an error.

## missr 2.2.0

CRAN release: 2026-12-07

missr now only names a mechanism when it is confident. Otherwise it says
it can’t tell, and what would help. Testing on real datasets and 2,500
simulated ones showed that 2.1.0 often gave wrong answers with
confidence: on the simulated data it was wrong 1,394 times without an
instrument and 976 times with one. 2.2.0 was wrong 11 and 16 times.

### Breaking changes

- `missr()$mechanism` is now `NA` unless missr is confident. Without an
  instrument it is always `NA`, because telling MAR from MNAR, and
  confirming MCAR, needs one. The verdict says why it can’t tell.
- The default `alpha` is now 0.01 in
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md),
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md),
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) and
  [`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md). A
  confident answer is wrong about 1 time in 100 by chance, rather than 1
  in 20.
- A score-test rejection on its own is no longer reported as evidence of
  MNAR. On data from outside the package it was about as common under
  MAR as under MNAR. It is now “MNAR or MAR”
  (`overall$result == "mnar_or_mar"`) with a note, and an instrument is
  suggested to confirm it. Only an instrument test gives
  `"evidence_of_mnar"`.
- New verdict wording. Confident answers say “(confident)”: “MCAR
  (confident)”, “MAR (confident)”, “MNAR in `x` (confident)”. Otherwise:
  “Not MCAR, but can’t tell whether it is MAR or MNAR”, “The gaps look
  random (MCAR), but this isn’t certain”, or “Not enough data to tell”.
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) now
  says “Not MCAR” instead of “Evidence the data are not MCAR”.

### New features

- “What would help”: when missr can’t tell, it lists what would let it,
  per column: an instrument (with an explanation of what one is and a
  suggested candidate), more rows or a more closely linked instrument,
  or that the column can’t be tested and why.
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  returns these lines as `next_steps`.
- “Not enough data to tell”.
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) now
  reports `power`: the chance Little’s test had of finding a difference
  of half a standard deviation between rows with and without gaps. Below
  80%, finding nothing is not treated as an answer.
- MNAR can now be ruled out. An instrument test that finds nothing rules
  MNAR out when its power to find MNAR (odds of a value going missing
  doubling per standard deviation of the value) is at least 80%. New
  result `"mnar_ruled_out"`, and a `power` column in `mar()$tests`. This
  is what lets
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md) say
  “MCAR (confident)” or “MAR (confident)”.
- The instrument test now also catches values going missing at both
  extremes: the instrument enters as a straight line and a square.
- New check of whether the gaps follow any fully recorded column, in a
  straight line or a curve (`mar()$link`).
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
  uses it as well as Little’s test to decide whether data are MCAR, so
  gaps at both extremes of a recorded column, which Little’s test
  misses, are no longer called MCAR. Its result is shown in
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md)’s
  printout.
- When the score test finds MNAR but an instrument test with enough
  power rules it out, the result is “MNAR or MAR”: the tests disagree.
- New result `"MNAR or MAR"` when the score test rejects but missingness
  bends with the fully recorded columns, as in data missing by design
  below some age. The score test assumes a straight line on the logistic
  scale, so each score test is paired with a goodness-of-fit check.

### Bug fixes

- [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) (and
  so [`missr()`](https://noahhellen.github.io/missr/reference/missr.md))
  no longer crashes when a column has only one recorded value, e.g. a
  factor where only one level was ever recorded. Such columns are left
  out of Little’s test with a warning. A covariance matrix that still
  cannot be inverted now gives an `NA` p-value instead of an error.
- [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md) no
  longer crashes on rows where every column is missing. That pattern
  adds nothing to the statistic, as in Little (1988).
- When the fully recorded columns almost perfectly separate missing from
  recorded rows (e.g. a column is never missing in one year), the score
  test now says so, instead of “the model could not be fitted (singular
  matrix)”.
- Warnings from [`splines::ns()`](https://rdrr.io/r/splines/ns.html)
  about moving knots no longer reach the user.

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
