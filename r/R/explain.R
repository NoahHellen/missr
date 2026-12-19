# The default print-out of a missr() result, in plain words for readers who
# may not know what MCAR, MAR and MNAR mean. print(x, verbose = TRUE) shows
# the tests and numbers instead.

plain_glossary <- c(
  "Values can go missing in three ways:",
  "  MCAR  Missing completely at random: pure chance decides which values",
  "        are lost, like a coin toss.",
  "  MAR   Missing at random (despite the name, not pure chance): the gaps",
  "        depend on other columns you recorded. For example, older people",
  "        skip a question more often.",
  "  MNAR  Missing not at random: the gaps depend on the missing values",
  "        themselves. For example, people with high incomes don't report",
  "        their income."
)

plain_lines <- function(x) {
  formal <- combine_results(x$mcar, x$mar, x$alpha)
  wrap <- function(s, indent = 0, exdent = indent) {
    strwrap(s, width = 76, indent = indent, exdent = exdent)
  }
  help <- if (length(x$next_steps)) {
    next_steps(x$mar, fn = "missr", untested = FALSE)
  }
  c(
    plain_glossary,
    "",
    wrap(plain_answer(formal$state, x)),
    plain_guess(x, wrap),
    x$story,
    assumptions_block(x$assumptions),
    "",
    "What missr found:",
    "",
    if (length(x$findings)) x$findings else "Nothing to describe.",
    "",
    "What this means for you:",
    wrap(plain_advice(formal$state), 2),
    help,
    "",
    if (!isTRUE(x$model) && !isTRUE(x$confident)) {
      "For missr's best guess, use model = TRUE."
    },
    "For the tests and numbers behind this, use verbose = TRUE."
  )
}

plain_answer <- function(state, x) {
  driven <- strsplit(x$mar$overall$driven_by %||% "", ", ")[[1]]
  switch(state,
    MCAR = "Answer: MCAR. The values went missing by pure chance.",
    MAR = paste(
      "Answer: MAR. The gaps depend on other columns you recorded, not on",
      "the missing values themselves."
    ),
    MNAR = paste0(
      "Answer: MNAR in ", backtick(driven), ". Whether a value is missing ",
      "depends on the value itself."
    ),
    not_mcar = paste(
      "Answer: not pure chance, so not MCAR. Something decides which values",
      "go missing, but missr can't tell whether it is other columns you",
      "recorded (MAR) or the missing values themselves (MNAR)."
    ),
    looks_mcar = paste(
      "Answer: probably pure chance (MCAR), but missr can't be sure. Gaps",
      "caused by the missing values themselves (MNAR), such as only the",
      "highest and lowest values going missing, can look like chance too."
    ),
    low_power = paste(
      "Answer: can't tell yet. With this few rows, missr can't tell pure",
      "chance from a pattern."
    ),
    no_little = paste(
      "Answer: can't tell. missr couldn't compare rows with and without",
      "missing values."
    )
  )
}

# The learned model's best guess, when it gave one (model = TRUE and the
# tests couldn't settle it). The data behind it are under "What missr found".
plain_guess <- function(x, wrap) {
  if (isTRUE(x$confident) || is.na(x$mechanism) || !nrow(x$columns)) {
    return(NULL)
  }
  prob <- x$probability
  pieces <- from_pieces(x) && x$mechanism != "MNAR"
  lead <- if (pieces) {
    "leaning towards"
  } else if (prob >= 0.8) {
    "most likely"
  } else if (prob >= 0.6) {
    "probably"
  } else {
    "leaning towards"
  }
  cols <- x$columns
  deciding <- cols$variable[cols$likely == x$mechanism]
  meaning <- switch(x$mechanism,
    MCAR = "the gaps look like pure chance.",
    MAR = paste0(
      "the gaps in ", backtick_some(deciding, max_listed), " seem to depend ",
      "on other columns you recorded."
    ),
    MNAR = paste0(
      "whether a value of ", backtick_some(deciding, max_listed), " is ",
      "missing seems to depend on the value itself."
    )
  )
  runner <- NULL
  if (prob < 0.6) {
    row <- cols[cols$variable == deciding[1], ]
    others <- setdiff(c("MCAR", "MAR", "MNAR"), x$mechanism)
    vals <- vapply(others, function(m) row[[m]], numeric(1))
    runner <- paste0(
      others[which.max(vals)], " is also possible (", fmt_pct(max(vals)), ")."
    )
  }
  c(
    "",
    wrap(paste(c(
      paste0(
        "Best guess: ", lead, " ", x$mechanism, " (", fmt_pct(prob),
        " likely): ", meaning
      ),
      runner,
      if (pieces) {
        paste(
          "No column is clearly MNAR, but on data this large missr can't",
          "rule MNAR out (see what missr assumed)."
        )
      },
      paste(
        "This guess comes from a model trained on thousands of datasets",
        "where the cause was known. It is not proof."
      )
    ), collapse = " ")),
    plain_per_column(cols)
  )
}

# "`y`: MNAR 59%, MAR 41%, MCAR 0%" per column, shortening long lists of
# columns that all look random.
plain_per_column <- function(cols) {
  if (nrow(cols) < 2) {
    return(NULL)
  }
  line <- function(i) {
    probs <- c(MCAR = cols$MCAR[i], MAR = cols$MAR[i], MNAR = cols$MNAR[i])
    probs <- sort(probs, decreasing = TRUE)
    paste0(
      "  `", cols$variable[i], "`: ",
      paste(names(probs), fmt_pct(probs), collapse = ", ")
    )
  }
  if (nrow(cols) <= 6) {
    return(c("", "Per column:", vapply(seq_len(nrow(cols)), line, "")))
  }
  odd <- which(cols$likely != "MCAR")
  rest <- which(cols$likely == "MCAR")
  rest_line <- if (length(rest)) {
    paste0(
      "  ", if (length(odd)) "The other " else "All ", length(rest),
      " columns: most likely MCAR (", fmt_pct(min(cols$MCAR[rest])), " to ",
      fmt_pct(max(cols$MCAR[rest])), ")"
    )
  }
  more <- NULL
  if (length(odd) > max_lines) {
    more <- paste0(
      "  ... and ", length(odd) - max_lines, " more columns (see `columns`)"
    )
    odd <- odd[seq_len(max_lines)]
  }
  c("", "Per column:", vapply(odd, line, ""), more, rest_line)
}

plain_note <- function(note) {
  if (is.na(note)) {
    return("the check could not be run on this data.")
  }
  switch(note,
    "no fully recorded columns to compare against" = paste(
      "every column has gaps, and the check needs columns without gaps to",
      "predict the missing values from."
    ),
    "the fully recorded columns separate missing from recorded rows (almost) perfectly" = paste(
      "the other columns predict almost exactly which rows have gaps, so",
      "there are no similar rows with and without gaps to compare."
    ),
    "the score test has no information here (it needs fully recorded numeric columns that predict this column)" = paste(
      "the check predicts the missing values from the columns without",
      "gaps, and those columns don't predict these values."
    ),
    "fewer than 5 missing values" = "there are fewer than 5 missing values.",
    "too few recorded values" = "there are too few recorded values.",
    "the recorded values are all the same" = "the recorded values are all the same.",
    "the score test needs a numeric column" = "the check only works on numbers.",
    paste0(note, ".")
  )
}

plain_advice <- function(state) {
  switch(state,
    MCAR = ,
    looks_mcar = paste(
      "Dropping the rows with gaps is fine: the rows left still represent",
      "the whole data, there are just fewer of them."
    ),
    MAR = paste(
      "Don't just drop the rows with gaps: the rows left would not represent",
      "the whole data. Fill the gaps in using the other columns instead, for",
      "example with multiple imputation (the mice package)."
    ),
    MNAR = paste(
      "Neither dropping rows nor filling gaps in from the other columns fully",
      "fixes this, because the missing values differ in a way the data can't",
      "show. Check how much your results change under different guesses",
      "about the missing values (a sensitivity analysis)."
    ),
    not_mcar = paste(
      "Don't just drop the rows with gaps: the rows left may not represent",
      "the whole data. Filling the gaps in using the other columns (multiple",
      "imputation, e.g. the mice package) handles MAR. In case it is MNAR,",
      "also check how much your results change if the missing values were",
      "higher or lower than the filled-in ones (a sensitivity analysis)."
    ),
    low_power = ,
    no_little = paste(
      "Think about why values could be missing in your study: knowing how",
      "the data were collected often settles it."
    )
  )
}

# Whether the best guess in `x` (from missr()) came from pieces of the data
# (pieces.R), because the data are larger than the main model's range.
from_pieces <- function(x) {
  a <- x$assumptions
  !is.null(a) && any(startsWith(a, "  - Best guess from pieces"))
}
