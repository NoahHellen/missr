#' Test whether missing data are missing at random (MAR)
#'
#' @description
#' `r lifecycle::badge("stable")`
#'
#' `mar()` and [mnar()] run the same tests and give the same answer. Use
#' whichever name matches the question you are asking. The result is one
#' verdict for the whole data frame:
#'
#' * "Evidence of MNAR in `x`": whether a value of `x` is missing appears
#'   to depend on the missing value itself.
#' * "MNAR or MAR in `x`": the score test found a pattern, but whether `x`
#'   is missing also bends with the fully recorded columns (for example,
#'   values missing only at young ages), so the pattern may just as well be
#'   MAR. An instrument can tell them apart.
#' * "No evidence of MNAR: the data are consistent with MAR". This does
#'   not prove MAR; it means the tests found no problem.
#' * "Could not test": with the reason.
#'
#' Set `verbose = TRUE` to also see the statistics, hypotheses and
#' assumptions.
#'
#' **Name an instrument if you can.** Without one, `mar()` often misses MNAR:
#' in missr's own benchmarks ([missr_benchmarks]) it raised MNAR (clearly or
#' as "MNAR or MAR") on about half of the clearly MNAR datasets on its own,
#' and on data from outside the package it caught far fewer. With an
#' instrument it flagged 18 of the 20 MNAR benchmarks and called the other 2
#' "MNAR or MAR". An
#' instrument is a fully recorded column that is linked to the column with
#' gaps but does not itself affect whether values go missing, such as the
#' same measurement taken earlier or from another source. If your data has
#' none, consider adding one. False alarms stay rare either way.
#'
#' **Small datasets.** The tests rely on large-sample approximations. In
#' missr's release checks with around 500 rows and many columns, the
#' false-alarm rate came out slightly above `alpha` (up to about 7.8% at
#' `alpha = 0.05`), and the catch rate for clear MNAR with an instrument
#' slightly below 95%. With fewer rows, treat borderline p-values with care.
#'
#' @details
#' **Why MAR needs an assumption to test.** Data are MAR when whether a value
#' is missing depends only on values that were recorded. Data are MNAR when
#' it also depends on the missing values themselves. Because those values are
#' missing, the data alone can never tell MAR and MNAR apart (Molenberghs et
#' al. 2008). Every test of MAR therefore adds an assumption. `mar()` offers
#' two:
#'
#' * **Score test** (always run). Wang, Lu & Liu (2023) assume that the
#'   chance a value is missing follows a logistic model that is linear in the
#'   fully recorded columns and the value itself, and they test whether the
#'   value's coefficient is zero. The column's average is modelled as a smooth
#'   function of the fully recorded columns (natural cubic splines for numeric
#'   columns, dummy variables for factors). The test draws its information from
#'   recorded information that predicts the value but is assumed not to drive
#'   missingness. An instrument is left out of the missingness model, which is
#'   what gives the test most of its power. Without one, only the straight-line
#'   shape of the missingness model separates the two, so power is limited. A
#'   rejection can also mean the working models are wrong rather than that
#'   the data are MNAR.
#' * **Instrument test** (run when you name an instrument). An instrument is
#'   a fully recorded column that is linked to the column with gaps but does
#'   not itself affect whether values go missing. For example, last year's
#'   employee count predicts this year's, but does not make a firm skip the
#'   question. Under MAR the instrument should not predict missingness once
#'   the other columns are accounted for. Under MNAR it does, because it
#'   carries information about the missing values. The two logistic models
#'   are compared with a likelihood ratio test (after Breunig 2019).
#'
#' **Why `mar()` never picks an instrument.** Whether a column is a valid
#' instrument cannot be checked from the data. The column most linked to
#' the column with gaps is often the one that drives its missingness, and
#' using it would produce false alarms (in missr's benchmarks, picking the
#' most correlated column wrongly reported MNAR on 5 of 8 MAR datasets).
#' `mar()` lists fully recorded numeric columns correlated with the column
#' with gaps (|r| >= 0.3) as candidates for you to judge.
#'
#' **One verdict for the data frame.** The tests run once per column with
#' gaps, using only fully recorded columns as covariates. This is slightly
#' stricter than Rubin's definition of MAR. All p-values are Holm-adjusted
#' together, and if any adjusted p-value is below `alpha` the verdict is
#' "Evidence of MNAR".
#'
#' **When missingness bends.** The score test assumes that the chance a value
#' is missing follows a straight line (on the logistic scale) in the fully
#' recorded columns. If it bends instead, e.g. values are missing only below
#' some age or at both extremes, the score test can mistake the bend for MNAR.
#' So each score test is paired with a check that compares the straight-line
#' model with a spline model (likelihood ratio test at level `alpha`). When
#' both reject, the conclusion is "MNAR or MAR" rather than "Evidence of
#' MNAR", because without an instrument the data cannot tell the two apart.
#' An instrument test that rejects still counts as evidence of MNAR.
#'
#' Columns with gaps that are factors with more than two levels cannot be
#' score-tested and are reported as "Not testable".
#'
#' @param data A data frame.
#' @param instrument Optional. A named character vector pairing a column with
#'   gaps with a fully recorded numeric column to use as its instrument, e.g.
#'   `c(employees = "employees_last_year")`. If `NULL` (the default) only the
#'   score test runs, and possible instruments are suggested.
#' @param alpha Significance level, default `0.05`.
#' @param verbose If `TRUE`, print the statistics, hypotheses and assumptions
#'   as well as the verdict. Only affects printing: the returned object always
#'   holds every number.
#'
#' @return An object of class `missr_mar`, a list with:
#' \item{verdict}{The verdict.}
#' \item{overall}{A one-row [tibble::tibble()] with `result`
#'   (`"evidence_of_mnar"`, `"mnar_or_mar"`, `"no_evidence_of_mnar"` or
#'   `"not_testable"`) and `driven_by` (the columns with evidence of MNAR, or
#'   for `"mnar_or_mar"` the columns where it is unclear).}
#' \item{tests}{A [tibble::tibble()] with one row per test: `variable`,
#'   `test` (`"score"` or `"instrument"`), `instrument`, `statistic` (z for
#'   the score test, likelihood ratio for the instrument test), `p_value`,
#'   `p_adjusted` (Holm), `conclusion` and `note`.}
#' \item{candidates}{A [tibble::tibble()] of suggested instruments that were
#'   not used.}
#' \item{alpha, instrument, verbose}{The arguments used.}
#'
#' @references
#' Wang H, Lu Z, Liu Y. Score test for missing at random or not under
#' logistic missingness models. Biometrics. 2023.
#' \doi{10.1111/biom.13666}
#'
#' Breunig C. Testing missing at random using instrumental variables. Journal
#' of Business & Economic Statistics. 2019.
#' \doi{10.1080/07350015.2017.1302879}
#'
#' Molenberghs G, Beunckens C, Sotto C, Kenward MG. Every missingness not at
#' random model has a missingness at random counterpart with equal fit.
#' Journal of the Royal Statistical Society: Series B. 2008;70(2):371-88.
#' \doi{10.1111/j.1467-9868.2007.00640.x}
#'
#' @seealso [mnar()] for the same tests under another name, [mcar()] to test
#'   for MCAR.
#'
#' @export
#'
#' @examples
#' mar(healthcheck)
#'
#' res <- mar(companydata, instrument = c(employees = "employees_last_year"))
#' res
#' print(res, verbose = TRUE)
#' res$tests
mar <- function(data, instrument = NULL, alpha = 0.05, verbose = FALSE) {
  check_verbose(verbose)
  res <- run_mar_tests(data, instrument = instrument, alpha = alpha)
  new_missr_mar(res, verbose)
}

new_missr_mar <- function(res, verbose) {
  structure(
    c(list(verdict = mar_verdict(res)), res, list(verbose = verbose)),
    class = "missr_mar"
  )
}
