#' Test whether missing data are missing not at random (MNAR)
#'
#' @description
#' `r lifecycle::badge("stable")`
#'
#' `mnar()` runs exactly the same tests as [mar()] and returns the same
#' result. MAR and MNAR are two answers to one question, so one set of tests
#' covers both. See [mar()] for how the tests work and what they assume.
#'
#' In missr 1.x, `mnar()` labelled data MNAR "by elimination" when they
#' looked neither MCAR nor MAR. That reasoning is not valid and has been
#' removed.
#'
#' @inheritParams mar
#' @inherit mar return
#'
#' @export
#'
#' @examples
#' mnar(companydata, instrument = c(employees = "employees_last_year"))
mnar <- function(data, instrument = NULL, alpha = 0.01, verbose = FALSE) {
  check_verbose(verbose)
  res <- run_mar_tests(data, instrument = instrument, alpha = alpha)
  new_missr_mar(res, verbose)
}
