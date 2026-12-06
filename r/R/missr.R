#' Find how data went missing: MCAR, MAR or MNAR
#'
#' @description
#' `r lifecycle::badge("experimental")`
#'
#' `missr()` is the one-call entry point to the package. It runs [mcar()] and
#' [mar()] on the same data and combines them into a single verdict. It only
#' names a mechanism when it is confident; otherwise it says it can't tell,
#' and what would help:
#'
#' * "MCAR (confident)", "MAR (confident)" or "MNAR in `x` (confident)".
#' * "Not MCAR, but can't tell whether it is MAR or MNAR": the gaps are not
#'   random, but nothing rules MNAR in or out. An instrument would help.
#' * "The gaps look random (MCAR), but this isn't certain": no test found a
#'   problem, but gaps that depend on the missing values themselves can look
#'   random. An instrument would help.
#' * "Not enough data to tell": too few rows for the tests to find a
#'   difference. More rows would help; an instrument would not.
#' * "Can't tell": a test could not be run, with the reason.
#'
#' Without an instrument, missr never gives a confident MAR or MNAR, because
#' telling them apart needs one. Set `verbose = TRUE` to also see the
#' statistics, hypotheses and assumptions of both tests.
#'
#' @details
#' **When missr is confident.**
#'
#' * **Not MCAR**: Little's test finds a difference between rows with and
#'   without missing values, or the gaps follow a fully recorded column (see
#'   `link` in [mar()]).
#' * **MNAR**: an instrument test finds MNAR ([mar()]).
#' * **MAR**: not MCAR, and instrument tests rule MNAR out for every column
#'   with gaps.
#' * **MCAR**: Little's test finds no difference and had at least 80% power
#'   to find a difference of half a standard deviation, the gaps follow no
#'   recorded column, and instrument tests rule MNAR out.
#'
#' Each test runs at level `alpha`, default 0.01. On 2,500 simulated
#' datasets, missr gave a wrong confident answer on fewer than 1%; when it
#' said "MNAR (confident)" with an instrument, it was right about 96% of the
#' time.
#'
#' See [mar()] for what an instrument is and how the tests work, and
#' [mcar()] for Little's test.
#'
#' @inheritParams mar
#'
#' @return An object of class `missr_result`, a list with:
#' \item{verdict}{The verdict.}
#' \item{mechanism}{`"MCAR"`, `"MAR"` or `"MNAR"` when missr is confident,
#'   otherwise `NA`.}
#' \item{next_steps}{What would let missr give a confident answer, as lines
#'   of text (empty when nothing would help or it is already confident).}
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
missr <- function(data, instrument = NULL, alpha = 0.01, verbose = FALSE) {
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
      next_steps = if (combined$help) {
        next_steps(mar_res, fn = "missr")
      } else {
        character(0)
      },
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
# `mechanism` is set only when missr is confident; otherwise it is NA and the
# verdict says what is unclear. `help` says whether "What would help" lines
# from next_steps() apply (they don't when the only fix is more rows).
combine_results <- function(mcar_res, mar_res, alpha) {
  mar_result <- mar_res$overall$result
  mcar_p <- mcar_res$p_value
  mcar_power <- mcar_res$power
  # Not MCAR if Little's test finds a difference in averages, or if whether
  # a value is missing follows a recorded column (link check, which also
  # catches gaps at both extremes of a recorded column).
  link_found <- any(mar_res$link$p_adjusted < alpha, na.rm = TRUE)
  not_mcar <- (!is.na(mcar_p) && mcar_p < alpha) || link_found
  little_ok <- !not_mcar && !is.na(mcar_p) &&
    !is.na(mcar_power) && mcar_power >= enough_power
  out <- function(mechanism, verdict, help = is.na(mechanism)) {
    list(mechanism = mechanism, verdict = verdict, help = help)
  }

  if (mar_result == "evidence_of_mnar") {
    return(out("MNAR", mar_res$verdict))
  }
  if (mar_result == "mnar_ruled_out" && not_mcar) {
    return(out("MAR", paste(
      "MAR (confident): whether a value is missing depends on values that",
      "were recorded, not on the missing values. The gaps follow recorded",
      "columns, and the instrument test ruled out MNAR."
    )))
  }
  if (mar_result == "mnar_ruled_out" && little_ok) {
    return(out("MCAR", paste(
      "MCAR (confident): the gaps are random. They don't follow any",
      "recorded column, Little's test found no difference between rows with",
      "and without missing values, and the instrument test ruled out MNAR."
    )))
  }

  # Not confident from here on.
  mnar_part <- switch(mar_result,
    mnar_or_mar = mnar_or_mar_reasons(mar_res),
    no_evidence_of_mnar = paste(
      "The MNAR check found nothing, but it isn't strong enough here to",
      "rule MNAR out."
    ),
    mnar_ruled_out = "The instrument test ruled out MNAR.",
    not_testable = "No column could be tested for MNAR."
  )

  if (not_mcar || mar_result == "mnar_or_mar") {
    return(out(NA_character_, paste(
      "Not MCAR, but can't tell whether it is MAR or MNAR.", mnar_part
    )))
  }
  if (is.na(mcar_p)) {
    return(out(NA_character_, paste(
      "Can't tell. Little's test statistic could not be computed.", mnar_part
    )))
  }
  if (!little_ok) {
    return(out(NA_character_, paste(
      "Not enough data to tell. Little's test found no difference between",
      "rows with and without missing values, but with this few rows it",
      "would likely miss one. More rows would help."
    ), help = FALSE))
  }
  out(NA_character_, paste(c(
    "The gaps look random (MCAR), but this isn't certain. They don't follow",
    "any recorded column, and Little's test found no difference between",
    "rows with and without missing values. But gaps that depend on the",
    "missing values themselves, such as the highest and lowest values going",
    "missing, can still look random.",
    if (mar_result == "not_testable") mnar_part
  ), collapse = " "))
}

#' @rdname print.missr_mar
#' @export
print.missr_result <- function(x, verbose = x$verbose, ...) {
  wrap <- function(s) strwrap(s, width = 76)
  cat(wrap(x$verdict), sep = "\n")
  labels <- format(c(
    "MCAR (Little's test):",
    "Gaps follow a recorded column:",
    paste0("MNAR (", mnar_test_label(x$mar), "):")
  ))
  cat(
    "",
    paste0("  ", labels[1], " ", step_summary_mcar(x$mcar)),
    paste0("  ", labels[2], " ", step_summary_link(x$mar)),
    paste0("  ", labels[3], " ", step_summary_mar(x$mar)),
    sep = "\n"
  )
  if (length(x$next_steps)) {
    cat(x$next_steps, sep = "\n")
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
  p <- fmt_p_eq(mcar_res$p_value)
  if (mcar_res$p_value < mcar_res$alpha) {
    return(paste0("not MCAR (", p, ")"))
  }
  power <- paste0(round(100 * mcar_res$power), "%")
  if (is.na(mcar_res$power) || mcar_res$power < enough_power) {
    return(paste0(
      "no difference found, too little data (", p,
      ", power ", power, ")"
    ))
  }
  paste0("no difference found (", p, ", power ", power, ")")
}

step_summary_link <- function(mar_res) {
  p <- suppressWarnings(min(mar_res$link$p_adjusted, na.rm = TRUE))
  if (!is.finite(p)) {
    return("could not test")
  }
  paste0(
    if (p < mar_res$alpha) "yes" else "none found",
    " (smallest adjusted ", fmt_p_eq(p), ")"
  )
}

step_summary_mar <- function(mar_res) {
  p <- suppressWarnings(min(mar_res$tests$p_adjusted, na.rm = TRUE))
  switch(mar_res$overall$result,
    evidence_of_mnar = paste0(
      "evidence of MNAR (smallest adjusted ", fmt_p_eq(p), ")"
    ),
    no_evidence_of_mnar = paste0(
      "no evidence of MNAR, not ruled out (smallest adjusted ",
      fmt_p_eq(p), ")"
    ),
    mnar_ruled_out = paste0(
      "MNAR ruled out (smallest adjusted ", fmt_p_eq(p), ")"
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
