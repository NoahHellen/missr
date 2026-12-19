#' Find how data went missing: MCAR, MAR or MNAR
#'
#' @description
#' `r lifecycle::badge("experimental")`
#'
#' `missr()` is the one-call entry point to the package. It runs [mcar()] and
#' [mar()] on the same data and gives one verdict. It names a mechanism only
#' when formal tests back it: "MCAR (confident)", "MAR (confident)" or "MNAR
#' in `x` (confident)". MAR and MNAR need an instrument for this. Otherwise
#' it says what is unclear and what would help.
#'
#' With `model = TRUE`, missr also runs a model learned from thousands of
#' datasets with known mechanisms. When the formal tests can't settle it, it
#' then gives the most likely mechanism with its estimated probability, e.g.
#' "Most likely MNAR in `x` (estimated probability 87%)", "Probably MAR
#' (68%)" or "Leaning towards MCAR (55%), but MNAR is also possible (40%)".
#' The data alone can't prove MAR or MNAR, so this best guess is never called
#' confident. `model = TRUE` is experimental: the model was checked on
#' simulated gaps in real data, not yet on real gaps.
#'
#' By default the result prints in plain words for readers new to missing
#' data: what MCAR, MAR and MNAR mean, the answer, what missr found and what
#' it means for handling the gaps. Set `verbose = TRUE` to see the tests
#' instead, with their statistics, hypotheses and assumptions.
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
#' Each test runs at level `alpha`, default 0.01.
#'
#' **The model (`model = TRUE`).** For each column with gaps, missr computes 18
#' statistics that carry information about how its values went missing, and
#' a multinomial logistic model turns them into probabilities of MCAR, MAR
#' and MNAR (`columns` in the result). Besides Little's test, the link check
#' and the score test, the statistics include:
#'
#' * *Index sufficiency.* If values go missing because of their own size
#'   (self-masking), whether a value is missing depends on the recorded
#'   columns only through the column's predicted value (every recorded column
#'   acts as a shadow variable; Miao & Tchetgen Tchetgen 2016). Under MAR it
#'   depends on whichever columns drive it.
#' * *Steepness.* Under self-masking, missingness can only change with the
#'   predicted value as fast as the noise around that prediction allows. A
#'   sharper step points to MAR.
#' * *The cross check.* With two or more columns with gaps, MAR implies that
#'   whether one column is missing is unrelated to the other columns' values
#'   once the fully recorded columns are known (Mohan & Pearl 2014).
#'
#' The model was trained on 4,500 datasets made by removing values, under
#' known and varied rules, from 32 real datasets (mostly from OpenML). On
#' 1,800 test datasets from 16 other real datasets, its best guess was right
#' 75% of the time (MCAR 82%, MAR 74%, MNAR 70%), against 61% for missr
#' 2.1.0. The probabilities are calibrated: answers given at over 90% were
#' right 92% of the time. Formal results override the model for their
#' column: an instrument test that finds MNAR makes the column MNAR, one
#' that rules MNAR out sets its MNAR probability to zero, and gaps that
#' follow a recorded column can't be MCAR.
#'
#' Each column also gets a reason in plain words, from the data: for MAR,
#' the recorded column its gaps follow most closely and how (e.g. "`income`
#' is missing more often where `age` is higher"); for MNAR, whether the
#' missing values would be high or low going by the other columns. The
#' verdict includes the reasons for the columns that decide it. missr only
#' sees column names and numbers; what the pattern means (older people
#' skipping questions about money, say) is for you to judge.
#'
#' The data frame gets the "worst" mechanism among its columns: MNAR if any
#' column is most likely MNAR, otherwise MAR if any is, otherwise MCAR. Its
#' probability is that of the column deciding it.
#'
#' **Limits.** The best guess learns which patterns usually go with which
#' mechanism; it can't see the missing values. It is weakest when a column
#' can't be predicted from the others (then self-masking leaves no trace;
#' Berrett & Samworth 2023), when values go missing at both extremes or in
#' the middle, and when data are missing by design along the column's best
#' predictor (e.g. everyone under some age), which looks like MNAR. Columns
#' with gaps that are unordered factors with more than two levels are not
#' classified. Questions not asked (see "Before testing" in [mar()]) are
#' classified on the rows where they were asked.
#'
#' The model was trained on data with 150 to 2,000 rows, up to about 10
#' fully recorded covariates and 1 to 3 columns with gaps. Far beyond that
#' (more than 5,000 rows, 20 fully recorded covariates or 6 columns with
#' gaps) its guesses can't be trusted. Such data, if they have at least
#' 2,000 rows, are guessed from pieces instead: for each column with gaps,
#' 5 random pieces of about 2,000 rows, each with the 3 fully recorded
#' columns most linked to its gaps, 6 others at random and 2 other columns
#' with gaps, go to a second model trained on such pieces of made-up
#' questionnaires, and its answers are averaged (averaging over random sets
#' of columns, as the PKLM test of Spohn et al. 2025 does). A column is
#' called MNAR only when its averaged probability is at least 80%: on test
#' questionnaires, 98% of columns called MNAR this way were MNAR, but only
#' about 1 in 7 MNAR columns was found. So from pieces, MAR or MCAR means
#' "no column is clearly MNAR", and is always worded "leaning towards".
#' Smaller data beyond the range get no best guess. Either way missr says
#' what it did under "What missr assumed about your data".
#'
#' **A likely story.** Whenever missr names a mechanism, it also tells a
#' likely story behind the gaps in everyday words, clearly marked as a
#' guess. For MAR: which recorded column the gaps follow most, in which
#' group they are more common (e.g. "people with higher hours worked",
#' with the share missing in and outside it), other columns the gaps
#' follow, and a plausible reason. For MNAR: whether high or low values
#' seem to be going missing and why that might be, and, if the gaps also
#' follow a recorded column, the MAR story that would explain them instead.
#' For MCAR: the kinds of chance events that look like it. Reasons are
#' picked from common topics recognised in a column's name or label (age,
#' sex, education, income, work, migration or language, health, region),
#' otherwise a general one. missr can't know why values went missing:
#' check whether the story fits how the data were collected. Labels are
#' read from the data (attribute `"label"`, and value labels in
#' `"labels"`, as set when haven reads SPSS or Stata files) or given in
#' `labels`. When the columns a story names have no labels, it ends with a
#' tip showing how to add them, with those columns filled in.
#'
#' See [mar()] for what an instrument is and how the tests work, and
#' [mcar()] for Little's test.
#'
#' @inheritParams mar
#' @param model If `TRUE`, also run the learned model and give its best guess
#'   when the formal tests can't settle the mechanism. Experimental. Default
#'   `FALSE`.
#' @param labels Optional: what columns mean, as a named character vector,
#'   e.g. `c(wage = "Monthly wage", hours = "Hours worked per week")`. Used
#'   only for the likely story. Labels stored in the data (attribute
#'   `"label"`) are used when this is not given.
#'
#' @return An object of class `missr_result`, a list with:
#' \item{verdict}{The verdict.}
#' \item{mechanism}{`"MCAR"`, `"MAR"` or `"MNAR"`: the confident answer if
#'   there is one, otherwise the model's best guess with `model = TRUE`.
#'   `NA` if neither gives an answer.}
#' \item{probability}{The estimated probability of `mechanism` for a best
#'   guess; `NA` when missr is confident or `model = FALSE`.}
#' \item{confident}{`TRUE` when formal tests back `mechanism`.}
#' \item{columns}{A [tibble::tibble()] with one row per classified column
#'   with gaps: `variable`, `likely` (its most likely mechanism) and the
#'   probabilities `MCAR`, `MAR` and `MNAR`, and `reason`: why, in terms
#'   of the data. Empty when `model = FALSE`.}
#' \item{next_steps}{What would let missr give a confident answer, as lines
#'   of text (empty when nothing would help or it is already confident).}
#' \item{findings}{What missr found in the gaps, in plain words, as the
#'   lines printed under "What missr found": which column each column's gaps
#'   follow, whether the missing values were probably high or low, which
#'   columns go missing together, and what each pattern means for MCAR, MAR
#'   and MNAR.}
#' \item{mcar}{The full [mcar()] result.}
#' \item{mar}{The full [mar()] result.}
#' \item{alpha, instrument, model, verbose}{The arguments used.}
#' \item{assumptions}{What missr assumed about the data before testing (see
#'   "Before testing" in [mar()]), as lines of text, printed with the result.
#'   Empty for most data.}
#' \item{story}{A likely story behind the gaps, as lines of text, printed
#'   with the result (see "A likely story"). Empty when missr names no
#'   mechanism.}
#'
#' @references
#' Miao W, Tchetgen Tchetgen EJ. On varieties of doubly robust estimators
#' under missingness not at random with a shadow variable. Biometrika.
#' 2016;103(2):475-82. \doi{10.1093/biomet/asw016}
#'
#' Mohan K, Pearl J. On the testability of models with missing data.
#' Proceedings of AISTATS. 2014;33:643-50.
#'
#' Berrett TB, Samworth RJ. Optimal nonparametric testing of Missing
#' Completely At Random and its connections to compatibility. Annals of
#' Statistics. 2023;51(5):2170-93. \doi{10.1214/23-AOS2326}
#'
#' Spohn M-L, Naef J, Michel L, Meinshausen N. PKLM: A flexible MCAR test
#' using classification. Psychometrika. 2025;90:280-303. arXiv:2109.10150.
#'
#' Collins LM, Schafer JL, Kam C-M. A comparison of inclusive and
#' restrictive strategies in modern missing data procedures. Psychological
#' Methods. 2001;6:330-51.
#'
#' @seealso [mcar()] and [mar()] for the individual tests.
#'
#' @export
#'
#' @examples
#' missr(pollutionlevels)
#'
#' missr(companydata)
#'
#' # The learned model's best guess (experimental)
#' res <- missr(companydata, model = TRUE)
#' res$mechanism
#' res$probability
#' res$columns
#'
#' res <- missr(companydata, instrument = c(employees = "employees_last_year"))
#' res
#' res$mechanism
#' print(res, verbose = TRUE)
missr <- function(data, instrument = NULL, alpha = 0.01, model = FALSE,
                  verbose = FALSE, labels = NULL) {
  check_input(data)
  check_alpha(alpha)
  check_model(model)
  check_verbose(verbose)
  check_labels(labels, data)

  # Questions not asked (see gaps.R), found once for all the tests.
  gaps <- inspect_gaps(data)
  mar_res <- new_missr_mar(
    run_mar_tests(data, instrument = instrument, alpha = alpha, gaps = gaps),
    verbose = FALSE
  )
  mcar_res <- mcar_test(data, alpha = alpha, gaps = gaps)

  formal <- combine_results(mcar_res, mar_res, alpha)
  likely <- if (model) {
    likely_mechanism(data, mcar_res, mar_res, alpha, asked = gaps$asked)
  }
  # Data too far beyond the model's training data get no guess, only the
  # reason (an assumption line).
  model_note <- likely$assumptions
  if (isTRUE(likely$skipped)) likely <- NULL
  confident <- !is.na(formal$mechanism)

  if (confident || is.null(likely)) {
    mechanism <- formal$mechanism
    probability <- NA_real_
    verdict <- formal$verdict
  } else {
    mechanism <- likely$mechanism
    probability <- likely$probability
    verdict <- likely_verdict(likely)
  }

  findings <- tryCatch(
    suppressWarnings(
      findings_lines(data, mcar_res, mar_res, alpha, asked = gaps$asked)
    ),
    error = function(e) character(0)
  )

  # The columns the likely story is about.
  story_cols <- if (!confident && !is.null(likely)) {
    if (mechanism == "MCAR") likely$columns$variable else likely$driven_by
  } else if (identical(mechanism, "MNAR")) {
    strsplit(mar_res$overall$driven_by %||% "", ", ")[[1]]
  } else if (identical(mechanism, "MAR")) {
    lk <- mar_res$link
    followed <- lk$variable[!is.na(lk$p_adjusted) & lk$p_adjusted < alpha]
    if (length(followed)) followed else unique(mar_res$tests$variable)
  } else if (identical(mechanism, "MCAR")) {
    "all"
  }
  story <- tryCatch(
    suppressWarnings(story_lines(
      data, mechanism, story_cols,
      asked = gaps$asked, labels = labels, confident = confident
    )),
    error = function(e) character(0)
  )

  structure(
    list(
      verdict = verdict,
      mechanism = mechanism,
      probability = probability,
      confident = confident,
      columns = if (is.null(likely)) empty_columns() else likely$columns,
      next_steps = if (formal$help) {
        next_steps(mar_res, fn = "missr")
      } else {
        character(0)
      },
      findings = findings,
      mcar = mcar_res,
      mar = mar_res,
      alpha = alpha,
      instrument = mar_res$instrument,
      model = model,
      verbose = verbose,
      assumptions = c(
        mar_res$assumptions, mcar_res$assumptions, model_note
      ),
      story = story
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
  # `state` names the case for the plain print-out (see explain.R).
  out <- function(mechanism, verdict, help = is.na(mechanism),
                  state = mechanism) {
    list(mechanism = mechanism, verdict = verdict, help = help, state = state)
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
    ), state = "not_mcar"))
  }
  if (is.na(mcar_p)) {
    return(out(NA_character_, paste(
      "Can't tell. Little's test statistic could not be computed.", mnar_part
    ), state = "no_little"))
  }
  if (!little_ok) {
    return(out(NA_character_, paste(
      "Not enough data to tell. Little's test found no difference between",
      "rows with and without missing values, but with this few rows it",
      "would likely miss one. More rows would help."
    ), help = FALSE, state = "low_power"))
  }
  out(NA_character_, paste(c(
    "The gaps look random (MCAR), but this isn't certain. They don't follow",
    "any recorded column, and Little's test found no difference between",
    "rows with and without missing values. But gaps that depend on the",
    "missing values themselves, such as the highest and lowest values going",
    "missing, can still look random.",
    if (mar_result == "not_testable") mnar_part
  ), collapse = " "), state = "looks_mcar")
}

#' @rdname print.missr_mar
#' @export
print.missr_result <- function(x, verbose = x$verbose, ...) {
  if (!isTRUE(verbose)) {
    cat(plain_lines(x), sep = "\n")
    return(invisible(x))
  }
  wrap <- function(s) strwrap(s, width = 76)
  cat(wrap(x$verdict), sep = "\n")
  if (length(x$story)) cat(x$story, sep = "\n")
  labels <- format(c(
    "MCAR (Little's test):",
    "Gaps follow a recorded column:",
    paste0("MNAR (", mnar_test_label(x$mar), "):"),
    "Learned model, per column:"
  ))
  cat(
    "",
    paste0("  ", labels[1], " ", step_summary_mcar(x$mcar)),
    paste0("  ", labels[2], " ", step_summary_link(x$mar)),
    paste0("  ", labels[3], " ", step_summary_mar(x$mar)),
    sep = "\n"
  )
  model_lines <- step_summary_model(x$columns)
  if (length(model_lines)) {
    cat(
      paste0(
        "  ", c(labels[4], rep(strrep(" ", nchar(labels[4])), length(model_lines) - 1)),
        " ", model_lines
      ),
      sep = "\n"
    )
  }
  if (length(x$next_steps)) {
    cat(x$next_steps, sep = "\n")
  }
  if (length(x$assumptions)) {
    cat(assumptions_block(x$assumptions), sep = "\n")
  }
  if (!isTRUE(x$model) && !isTRUE(x$confident)) {
    cat("\n", model_hint_text, "\n", sep = "")
  }
  cat("\n-- MCAR: Little's test ", strrep("-", 52), "\n", sep = "")
  print_mcar_details(x$mcar)
  cat("\n-- MAR vs MNAR ", strrep("-", 60), "\n", sep = "")
  print_mar_details(x$mar)
  invisible(x)
}

model_hint_text <- "For a best guess from a learned model, use model = TRUE."

check_labels <- function(labels, data) {
  if (is.null(labels)) {
    return(invisible(TRUE))
  }
  if (!is.character(labels) || is.null(names(labels)) ||
    any(!names(labels) %in% names(data))) {
    stop(
      "`labels` must be a named character vector whose names are columns ",
      "of `data`, e.g. c(wage = \"Monthly wage\").",
      call. = FALSE
    )
  }
  invisible(TRUE)
}

check_model <- function(model) {
  if (!is.logical(model) || length(model) != 1 || is.na(model)) {
    stop("`model` must be TRUE or FALSE.", call. = FALSE)
  }
  invisible(TRUE)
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
