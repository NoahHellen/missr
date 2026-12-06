# Verdicts and print methods shared by mar(), mnar(), mcar().

instrument_explainer <- paste(
  "An instrument is a fully recorded column that is linked to the column",
  "with gaps but does not itself affect whether values go missing, such as",
  "the same measurement taken earlier or from another source."
)

# A short tip on instruments. Shown when no MNAR was found without one
# (the check is weak alone), or to confirm a finding when a candidate exists.
# Returns character lines (possibly none).
instrument_advice <- function(x) {
  score <- x$tests[x$tests$test == "score", ]
  lacking <- score$variable[is.na(score$instrument) & !is.na(score$p_value)]
  cand <- x$candidates[x$candidates$variable %in% lacking, ]
  cand <- cand[!duplicated(cand$variable), ]
  try_line <- if (nrow(cand) > 0) {
    sprintf(
      "  Try: mar(data, instrument = c(%s = \"%s\"))",
      cand$variable[1], cand$candidate[1]
    )
  }
  wrap <- function(...) strwrap(paste0(...), width = 76, exdent = 2)

  if (x$overall$result == "no_evidence_of_mnar" && length(lacking) > 0) {
    no_cand <- setdiff(lacking, cand$variable)
    return(c(
      "",
      wrap(
        "Tip: this check is much more reliable with an instrument: a fully ",
        "recorded column linked to the column with gaps that doesn't affect ",
        "whether it is missing (e.g. the same measurement from last year)."
      ),
      try_line,
      if (length(no_cand) > 0) {
        strwrap(paste0(
          "No candidate for ", backtick(no_cand),
          ": consider adding one to your data."
        ), width = 76, indent = 2, exdent = 2)
      }
    ))
  }
  driven <- strsplit(x$overall$driven_by %||% "", ", ")[[1]]
  # Suggest an instrument for a column the verdict is about.
  cand_driven <- cand[cand$variable %in% driven, ]
  try_driven <- if (nrow(cand_driven) > 0) {
    sprintf(
      "  Try: mar(data, instrument = c(%s = \"%s\"))",
      cand_driven$variable[1], cand_driven$candidate[1]
    )
  }
  if (x$overall$result == "evidence_of_mnar" && nrow(cand_driven) > 0) {
    return(c("", "Tip: to confirm with a second test, name an instrument.", try_driven))
  }
  if (x$overall$result == "mnar_or_mar" && any(driven %in% lacking)) {
    no_cand <- setdiff(intersect(driven, lacking), cand_driven$variable)
    return(c(
      "",
      wrap(
        "Tip: an instrument can tell these apart: a fully recorded column ",
        "linked to the column with gaps that doesn't affect whether it is ",
        "missing (e.g. the same measurement from last year)."
      ),
      if (!is.null(try_driven)) {
        c(try_driven, strwrap(paste0(
          "Only if `", cand_driven$candidate[1], "` does not itself affect ",
          "whether `", cand_driven$variable[1], "` is missing."
        ), width = 76, indent = 2, exdent = 2))
      },
      if (length(no_cand) > 0) {
        strwrap(paste0(
          "No candidate for ", backtick(no_cand),
          ": consider adding one to your data."
        ), width = 76, indent = 2, exdent = 2)
      }
    ))
  }
  character(0)
}

`%||%` <- function(a, b) if (is.null(a) || is.na(a)) b else a

mar_verdict <- function(res) {
  tests <- res$tests
  untested <- unique(tests$variable[tests$conclusion == "Not testable"])
  switch(res$overall$result,
    evidence_of_mnar = paste0(
      "Evidence of MNAR in ", backtick(strsplit(res$overall$driven_by, ", ")[[1]]),
      ": whether a value is missing appears to depend on the missing value itself."
    ),
    mnar_or_mar = paste0(
      "MNAR or MAR in ", backtick(strsplit(res$overall$driven_by, ", ")[[1]]),
      ": whether a value is missing depends either on the missing value ",
      "itself (MNAR) or on the fully recorded columns in a way the score ",
      "test cannot model (MAR). An instrument can tell them apart."
    ),
    no_evidence_of_mnar = paste0(
      "No evidence of MNAR: the data are consistent with MAR ",
      "(this does not prove MAR).",
      if (length(untested)) {
        paste0(" Could not test ", backtick(untested), ".")
      }
    ),
    not_testable = paste0(
      "Could not test: ",
      paste(unique(stats::na.omit(tests$note)), collapse = "; "), "."
    )
  )
}

mcar_verdict <- function(p_value, alpha) {
  if (is.na(p_value)) {
    "Could not test: Little's test statistic could not be computed."
  } else if (p_value < alpha) {
    paste(
      "Evidence the data are not MCAR: the recorded values differ",
      "between rows with and without missing values."
    )
  } else {
    "No evidence against MCAR (this does not prove MCAR)."
  }
}

backtick <- function(x) {
  x <- paste0("`", x, "`")
  if (length(x) <= 1) {
    return(x)
  }
  paste(paste(x[-length(x)], collapse = ", "), "and", x[length(x)])
}

fmt_p <- function(p) {
  ifelse(is.na(p), "-", format.pval(p, digits = 2, eps = 0.001))
}

fmt_num <- function(x) {
  ifelse(is.na(x), "-", formatC(x, digits = 2, format = "f"))
}

#' Print a missr result
#'
#' @param x A result from [missr()], [mar()], [mnar()] or [mcar()].
#' @param verbose Show the statistics behind the verdict? Defaults to the
#'   `verbose` value used when the result was created.
#' @param ... Ignored.
#'
#' @return `x`, invisibly.
#' @export
print.missr_mar <- function(x, verbose = x$verbose, ...) {
  cat(c(x$verdict, instrument_advice(x)), sep = "\n")
  if (isTRUE(verbose)) {
    cat("\n")
    print_mar_details(x)
  } else {
    cat("\nFor the statistics behind this, use verbose = TRUE.\n")
  }
  invisible(x)
}

# The statistics, hypotheses and assumptions behind a mar() result.
print_mar_details <- function(x) {
  n_tests <- sum(!is.na(x$tests$p_value))
  cat(
    "Null hypothesis: the data are MAR. ",
    "One test per column with gaps (plus instrument tests if given).\n",
    "P-values are Holm-adjusted across ", n_tests, " test",
    if (n_tests != 1) "s", "; alpha = ", x$alpha, ".\n\n",
    sep = ""
  )
  shown <- data.frame(
    variable = x$tests$variable,
    test = ifelse(
      is.na(x$tests$instrument), x$tests$test,
      paste0(x$tests$test, " (", x$tests$instrument, ")")
    ),
    statistic = fmt_num(x$tests$statistic),
    p_value = fmt_p(x$tests$p_value),
    p_adjusted = fmt_p(x$tests$p_adjusted),
    conclusion = x$tests$conclusion,
    stringsAsFactors = FALSE
  )
  print(shown, row.names = FALSE, right = FALSE)
  notes <- x$tests[!is.na(x$tests$note), ]
  if (nrow(notes) > 0) {
    cat("\nNotes:\n")
    for (i in seq_len(nrow(notes))) {
      cat("  ", notes$variable[i], " (", notes$test[i], "): ",
        notes$note[i], "\n",
        sep = ""
      )
    }
  }
  cat(
    "\nAssumptions:\n",
    paste(strwrap(paste(
      "- Score test: the chance a value is missing follows a logistic",
      "model in the fully recorded columns and the value itself, and the",
      "column's average is a smooth function of the fully recorded columns.",
      "It has little power if those columns do not predict the column.",
      "A rejection can also mean these working models are wrong."
    ), indent = 2, exdent = 4), collapse = "\n"),
    "\n",
    paste(strwrap(paste(
      "- Instrument test: the instrument affects missingness only through",
      "the column with gaps."
    ), indent = 2, exdent = 4), collapse = "\n"),
    "\n",
    sep = ""
  )
  invisible(x)
}

#' @rdname print.missr_mar
#' @export
print.missr_mcar <- function(x, verbose = x$verbose, ...) {
  cat(x$verdict, "\n", sep = "")
  if (isTRUE(verbose)) {
    cat("\n")
    print_mcar_details(x)
  } else {
    cat("\nFor the statistics behind this, use verbose = TRUE.\n")
  }
  invisible(x)
}

# The statistics and assumptions behind an mcar() result.
print_mcar_details <- function(x) {
  cat(
    "Little's MCAR test. Null hypothesis: the data are MCAR.\n",
    "  statistic (d^2):    ", fmt_num(x$statistic), "\n",
    "  degrees of freedom: ", x$degrees_freedom, "\n",
    "  p-value:            ", fmt_p(x$p_value), " (alpha = ", x$alpha, ")\n",
    "  missing patterns:   ", x$missing_patterns, "\n",
    sep = ""
  )
  cat(
    "\nAssumptions:\n",
    paste(strwrap(paste(
      "- The columns are roughly multivariate normal. The test compares the",
      "averages of recorded values across missing-data patterns, so it can",
      "miss departures from MCAR that do not shift those averages."
    ), indent = 2, exdent = 4), collapse = "\n"),
    "\n",
    sep = ""
  )
  invisible(x)
}
