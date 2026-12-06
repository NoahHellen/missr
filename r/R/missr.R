#' Find how data went missing: MCAR, MAR or MNAR
#'
#' @description
#' `r lifecycle::badge("experimental")`
#'
#' `missr()` is the one-call entry point to the package. It runs [mcar()] and
#' [mar()] on the same data and combines them into a single
#' verdict:
#'
#' * "Consistent with MCAR": no evidence against MCAR and no evidence of MNAR.
#' * "Not MCAR, consistent with MAR": the data are not MCAR, but there is no
#'   evidence of MNAR.
#' * "Evidence of MNAR in `x`": whether a value of `x` is missing appears to
#'   depend on the missing value itself.
#' * "MNAR or MAR in `x`": the MNAR check found a pattern that could be
#'   either, because whether `x` is missing bends with the fully recorded
#'   columns (see [mar()]). `mechanism` is `NA`; an instrument can settle it.
#' * "Could not test": with the reason.
#'
#' None of these is proof. A test can only find evidence *against* a
#' mechanism, so "consistent with" means the tests found no problem, not that
#' the mechanism is confirmed.
#'
#' Set `verbose = TRUE` to also see the statistics, hypotheses and
#' assumptions of both tests.
#'
#' @details
#' The two results are combined as follows:
#'
#' | [mcar()] | [mar()] | `missr()` |
#' |---|---|---|
#' | no evidence against MCAR | no evidence of MNAR | MCAR |
#' | evidence the data are not MCAR | no evidence of MNAR | MAR |
#' | either | evidence of MNAR | MNAR |
#' | either | MNAR or MAR | `NA` |
#'
#' Evidence of MNAR always wins, because Little's test can miss departures
#' from MCAR that do not shift the averages of the recorded values.
#'
#' Each test is run at level `alpha`, as it would be on its own. When the data
#' are MCAR, either test can raise a false alarm, so the chance that
#' `missr()` reports something other than MCAR is somewhat above `alpha`
#' (up to about twice it).
#'
#' As with [mar()], naming an `instrument` makes the MNAR check much more
#' reliable. See [mar()] for what an instrument is and how the tests work,
#' and [mcar()] for Little's test.
#'
#' @inheritParams mar
#'
#' @return An object of class `missr_result`, a list with:
#' \item{verdict}{The verdict.}
#' \item{mechanism}{`"MCAR"`, `"MAR"` or `"MNAR"`: the mechanism the data
#'   are most consistent with. `NA` if the data could not be tested, or if
#'   it could be MAR or MNAR.}
#' \item{mcar}{The full [mcar()] result.}
#' \item{mar}{The full [mar()] result.}
#' \item{alpha, instrument, verbose}{The arguments used.}
#'
#' @seealso [mcar()] and [mar()] for the individual tests.
#'
#' @export
#'
#' @examples
#' missr(pollutionlevels)
#'
#' res <- missr(companydata, instrument = c(employees = "employees_last_year"))
#' res
#' res$mechanism
#' print(res, verbose = TRUE)
missr <- function(data, instrument = NULL, alpha = 0.05, verbose = FALSE) {
  check_input(data)
  check_alpha(alpha)
  check_verbose(verbose)

  mar_res <- mar(data, instrument = instrument, alpha = alpha)
  mcar_res <- mcar(data, alpha = alpha)

  combined <- combine_results(mcar_res, mar_res, alpha)

  structure(
    list(
      verdict = combined$verdict,
      mechanism = combined$mechanism,
      mcar = mcar_res,
      mar = mar_res,
      alpha = alpha,
      instrument = mar_res$instrument,
      verbose = verbose
    ),
    class = "missr_result"
  )
}

# Combine an mcar() and a mar() result into one mechanism and verdict.
combine_results <- function(mcar_res, mar_res, alpha) {
  mar_result <- mar_res$overall$result
  mcar_p <- mcar_res$p_value

  if (mar_result == "evidence_of_mnar") {
    return(list(mechanism = "MNAR", verdict = mar_res$verdict))
  }
  if (mar_result == "mnar_or_mar") {
    lead <- if (is.na(mcar_p)) {
      "Could not test for MCAR. "
    } else if (mcar_p < alpha) {
      "Not MCAR. "
    } else {
      "No evidence against MCAR from Little's test. "
    }
    return(list(mechanism = NA_character_, verdict = paste0(lead, mar_res$verdict)))
  }

  mar_note <- if (mar_result == "not_testable") {
    paste0(
      " Could not test MAR against MNAR: ",
      sub("^Could not test: ", "", mar_res$verdict)
    )
  } else {
    untested <- unique(
      mar_res$tests$variable[mar_res$tests$conclusion == "Not testable"]
    )
    if (length(untested)) {
      paste0(" Could not test ", backtick(untested), " for MNAR.")
    }
  }

  if (is.na(mcar_p)) {
    if (mar_result == "not_testable") {
      return(list(
        mechanism = NA_character_,
        verdict = paste0(
          "Could not test: Little's test statistic could not be computed.",
          mar_note
        )
      ))
    }
    return(list(
      mechanism = NA_character_,
      verdict = paste0(
        "Could not test for MCAR: Little's test statistic could not be ",
        "computed. No evidence of MNAR (this does not prove MAR).", mar_note
      )
    ))
  }

  if (mcar_p >= alpha) {
    return(list(
      mechanism = "MCAR",
      verdict = paste0(
        "Consistent with MCAR: no evidence against MCAR",
        if (mar_result == "no_evidence_of_mnar") " and no evidence of MNAR",
        " (this does not prove MCAR).", mar_note
      )
    ))
  }

  if (mar_result == "not_testable") {
    return(list(
      mechanism = NA_character_,
      verdict = paste0("Not MCAR.", mar_note)
    ))
  }

  list(
    mechanism = "MAR",
    verdict = paste0(
      "Not MCAR, consistent with MAR: the recorded values differ between ",
      "rows with and without missing values, but there is no evidence of ",
      "MNAR (this does not prove MAR).", mar_note
    )
  )
}

#' @rdname print.missr_mar
#' @export
print.missr_result <- function(x, verbose = x$verbose, ...) {
  wrap <- function(s) strwrap(s, width = 76)
  cat(wrap(x$verdict), sep = "\n")
  labels <- format(c(
    "MCAR (Little's test):",
    paste0("MNAR (", mnar_test_label(x$mar), "):")
  ))
  cat(
    "",
    paste0("  ", labels[1], " ", step_summary_mcar(x$mcar)),
    paste0("  ", labels[2], " ", step_summary_mar(x$mar)),
    sep = "\n"
  )
  advice <- instrument_advice(x$mar)
  if (length(advice)) {
    cat(sub("mar\\(data", "missr(data", advice), sep = "\n")
  }
  if (isTRUE(verbose)) {
    cat("\n-- MCAR: Little's test ", strrep("-", 52), "\n", sep = "")
    print_mcar_details(x$mcar)
    cat("\n-- MAR vs MNAR ", strrep("-", 60), "\n", sep = "")
    print_mar_details(x$mar)
  } else {
    cat("\nFor the statistics behind this, use verbose = TRUE.\n")
  }
  invisible(x)
}

mnar_test_label <- function(mar_res) {
  if (any(mar_res$tests$test == "instrument")) {
    "score + instrument tests"
  } else {
    "score test"
  }
}

step_summary_mcar <- function(mcar_res) {
  if (is.na(mcar_res$p_value)) {
    return("could not test")
  }
  paste0(
    if (mcar_res$p_value < mcar_res$alpha) "not MCAR" else "no evidence against",
    " (", fmt_p_eq(mcar_res$p_value), ")"
  )
}

step_summary_mar <- function(mar_res) {
  p <- suppressWarnings(min(mar_res$tests$p_adjusted, na.rm = TRUE))
  switch(mar_res$overall$result,
    evidence_of_mnar = paste0(
      "evidence of MNAR (smallest adjusted ", fmt_p_eq(p), ")"
    ),
    no_evidence_of_mnar = paste0(
      "no evidence of MNAR (smallest adjusted ", fmt_p_eq(p), ")"
    ),
    mnar_or_mar = paste0(
      "MNAR or MAR, unclear (smallest adjusted ", fmt_p_eq(p), ")"
    ),
    not_testable = "could not test"
  )
}

# "p = 0.03" or "p < 0.001".
fmt_p_eq <- function(p) {
  f <- fmt_p(p)
  if (startsWith(f, "<")) paste("p <", sub("^< *", "", f)) else paste("p =", f)
}
