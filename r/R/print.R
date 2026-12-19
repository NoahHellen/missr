# Verdicts and print methods shared by mar(), mnar(), mcar().

instrument_explainer <- paste(
  "An instrument is a fully recorded column that is linked to the column",
  "with gaps but doesn't itself affect whether values go missing. For",
  "example, last year's staff count is an instrument for this year's."
)

# What would let missr give a confident answer about MNAR, as character
# lines (possibly none). `fn` is the function to show in the example call.
# Three cases per column: no instrument (an instrument would help), an
# instrument with too little power (more rows or a closer instrument would
# help), or not testable (nothing in this data would help; say why).
next_steps <- function(x, fn = "mar", untested = TRUE) {
  show_untested <- untested
  if (x$overall$result %in% c("evidence_of_mnar", "mnar_ruled_out")) {
    return(character(0))
  }
  tests <- x$tests
  score <- tests[tests$test == "score", ]
  inst <- tests[tests$test == "instrument", ]
  ruled_out <- inst$variable[inst$conclusion == "MNAR ruled out"]
  testable <- score$variable[!is.na(score$p_value)]
  needs_instrument <- setdiff(
    score$variable[is.na(score$instrument) & !is.na(score$p_value)],
    ruled_out
  )
  weak <- inst$variable[!is.na(inst$note) &
    startsWith(inst$note, note_low_power)]
  untested <- unique(tests$variable[tests$conclusion == "Not testable" &
    !tests$variable %in% c(testable, ruled_out)])
  wrap <- function(..., indent = 0) {
    strwrap(paste0(...), width = 76, indent = indent, exdent = 2)
  }

  out <- character(0)
  # Columns the verdict is about come first.
  driven <- strsplit(x$overall$driven_by %||% "", ", ")[[1]]
  needs_instrument <- c(
    intersect(driven, needs_instrument), setdiff(needs_instrument, driven)
  )
  if (length(needs_instrument) > 0) {
    cand <- x$candidates[x$candidates$variable %in% needs_instrument, ]
    cand <- cand[order(match(cand$variable, needs_instrument)), ]
    cand <- cand[!duplicated(cand$variable), ]
    no_cand <- setdiff(needs_instrument, cand$variable)
    out <- c(
      out,
      wrap(
        "- An instrument for ", backtick_some(needs_instrument, max_listed),
        ". ", instrument_explainer
      ),
      if (nrow(cand) > 0) {
        c(
          sprintf(
            "  Try: %s(data, instrument = c(%s = \"%s\"))",
            fn, cand$variable[1], cand$candidate[1]
          ),
          wrap("Only if `", cand$candidate[1], "` doesn't itself affect ",
            "whether `", cand$variable[1], "` is missing.",
            indent = 2
          )
        )
      },
      if (length(no_cand) > 0) {
        wrap("No candidate in your data for ",
          if (length(no_cand) == length(needs_instrument) &&
            length(no_cand) > max_listed) {
            "any of them"
          } else {
            backtick_some(no_cand, max_listed)
          },
          ": consider adding one.",
          indent = 2
        )
      }
    )
  }
  if (length(weak) > 0) {
    out <- c(out, wrap(
      "- More rows, or an instrument more closely linked to ",
      backtick_some(weak, max_listed), ". The instrument test found no sign of MNAR, but ",
      "had too little data to rule it out."
    ))
  }
  if (length(out)) out <- c("", "What would help:", out)
  if (!show_untested) {
    return(out)
  }
  if (length(untested) > 0) {
    rows <- tests[tests$variable %in% untested &
      tests$conclusion == "Not testable", ]
    rows <- rows[!duplicated(rows$variable), ]
    shown <- seq_len(min(nrow(rows), max_lines))
    out <- c(
      out, "", "Can't be tested for MNAR:",
      unlist(lapply(shown, function(i) {
        strwrap(paste0("`", rows$variable[i], "`: ", rows$note[i]),
          width = 76, indent = 2, exdent = 4
        )
      })),
      if (nrow(rows) > max_lines) {
        paste0("  ... and ", nrow(rows) - max_lines, " more (see `tests`)")
      }
    )
  }
  out
}

`%||%` <- function(a, b) if (is.null(a) || is.na(a)) b else a

# Longest list of columns printed in full in a sentence, and most per-column
# reasons or lines shown; beyond that, "... and 12 more columns". Data with
# a handful of columns with gaps are never shortened.
max_listed <- 8
max_reasons <- 3
max_lines <- 10

# Why a "MNAR or MAR" result is not an answer, one sentence per reason.
mnar_or_mar_reasons <- function(res) {
  tests <- res$tests
  driven <- strsplit(res$overall$driven_by %||% "", ", ")[[1]]
  open <- tests$test == "score" & tests$conclusion == "MNAR or MAR" &
    tests$variable %in% driven & !is.na(tests$note)
  cols <- function(prefix) {
    tests$variable[open & startsWith(tests$note, prefix)]
  }
  bends <- cols(note_bends)
  disagree <- cols(note_disagree)
  unconfirmed <- cols(note_unconfirmed)
  paste(c(
    if (length(unconfirmed)) {
      paste0(
        "The score test found signs of MNAR in ", backtick(unconfirmed),
        ", but on its own it often raises false alarms."
      )
    },
    if (length(bends)) {
      paste0(
        "The gaps in ", backtick(bends), " follow the recorded columns in ",
        "a curved way, which the score test can't tell apart from MNAR."
      )
    },
    if (length(disagree)) {
      paste0(
        "For ", backtick(disagree), ", the score test found MNAR but the ",
        "instrument test ruled it out."
      )
    }
  ), collapse = " ")
}

mar_verdict <- function(res) {
  driven <- strsplit(res$overall$driven_by %||% "", ", ")[[1]]
  switch(res$overall$result,
    evidence_of_mnar = paste0(
      "MNAR in ", backtick(driven), " (confident): whether a value is ",
      "missing depends on the missing value itself."
    ),
    mnar_ruled_out = paste0(
      "Not MNAR (confident): the instrument test had enough data to find ",
      "MNAR and found none. The gaps depend only on recorded values (MAR) ",
      "or on nothing at all (MCAR; see mcar())."
    ),
    mnar_or_mar = paste(
      "Can't tell whether the data are MAR or MNAR.", mnar_or_mar_reasons(res)
    ),
    no_evidence_of_mnar = paste0(
      "Can't tell whether the data are MAR or MNAR. The MNAR check found ",
      "nothing, but it isn't strong enough here to rule MNAR out."
    ),
    not_testable = paste0(
      "Can't tell whether the data are MAR or MNAR: no column could be ",
      "tested for MNAR."
    )
  )
}

mcar_verdict <- function(p_value, power, alpha) {
  if (is.na(p_value)) {
    "Could not test: Little's test statistic could not be computed."
  } else if (p_value < alpha) {
    paste(
      "Not MCAR: the recorded values differ between rows with and without",
      "missing values."
    )
  } else if (is.na(power) || power < enough_power) {
    paste(
      "Not enough data to tell. Little's test found no difference between",
      "rows with and without missing values, but with this few rows it would",
      "likely miss one. More rows would help."
    )
  } else {
    paste(
      "The gaps look random (MCAR), but this isn't certain. Little's test",
      "found no difference between rows with and without missing values.",
      "It only compares averages, so it misses values going missing at both",
      "extremes (very high and very low). To check for that, run missr()",
      "with an instrument."
    )
  }
}

# Power a test needs before missr treats "found nothing" as an answer.
enough_power <- 0.8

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

fmt_pct <- function(x) {
  ifelse(is.na(x), "-", paste0(round(100 * x), "%"))
}

# "p = 0.03" or "p < 0.001", vectorised.
fmt_p_eq_vec <- function(p) {
  f <- fmt_p(p)
  ifelse(startsWith(f, "<"), paste("p <", sub("^< *", "", f)), paste("p =", f))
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
  cat(c(
    strwrap(x$verdict, width = 76), next_steps(x),
    assumptions_block(x$assumptions)
  ), sep = "\n")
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
    power = fmt_pct(x$tests$power),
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
  link <- x$link[!is.na(x$link$p_value), ]
  if (nrow(link) > 0) {
    cat(
      "\nDo the gaps follow a recorded column? (Holm-adjusted p)\n",
      paste0("  ", link$variable, ": ", fmt_p_eq_vec(link$p_adjusted), "\n"),
      sep = ""
    )
  }
  cat(
    "\nPower: the instrument test's chance of finding MNAR where the odds of\n",
    "a value going missing double for each standard deviation of the value\n",
    "(rising with the value or at both extremes). MNAR is ruled out only when\n",
    "the test finds nothing and power is at least ", 100 * enough_power, "%.\n",
    sep = ""
  )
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
  cat(c(strwrap(x$verdict, width = 76), assumptions_block(x$assumptions)),
    sep = "\n"
  )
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
    "  power:              ", fmt_pct(x$power),
    " (chance of finding a half-SD difference; needs ", 100 * enough_power,
    "%)\n",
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
