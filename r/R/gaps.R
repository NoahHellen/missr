# Structure in the gaps that missr accounts for before testing, so that more
# columns can be tested. Each step only changes columns that missr 2.3.1
# could not test at all, and each is written down as an assumption that is
# printed with the result:
#
# * Questions not asked (skip logic). A column with gaps is missing in every
#   row where a fully recorded column has certain values, e.g. "If yes: ..."
#   questions in a questionnaire. Those gaps are not missing answers: there
#   was nothing to answer. The column is tested on the rows where it was
#   asked. Only used when the fully recorded columns separate missing from
#   recorded rows, the case where the score test can't run.
# * Ordered categories with gaps (ordered factors, or factors whose levels
#   are all numbers) are tested as the numbers 1, 2, 3, ... (prepare_data()).
# * Other categories with gaps (3 or more levels) are tested one category at
#   a time, as yes/no columns (category_test()).
# * Too few missing values for all the fully recorded columns at once (the
#   logistic missingness model separates): the score test uses only the
#   columns most linked to the gaps (few_gaps_test()).

# Rows where a value of a gate column covers at least this many rows before
# missr reads "always missing there" as "not asked there".
min_not_asked <- 20
# Rules of the kind "asked only when ..." found per column, at most.
max_skip_rules <- 3
# A logistic model needs about this many missing values per covariate.
gaps_per_covariate <- 10

# Does a linear logistic model of `d` on `X` separate (fitted probabilities
# pinned at 0 or 1, or no convergence)? Same rule as score_test().
separates <- function(d, X) {
  fit <- suppressWarnings(stats::glm.fit(X, d, family = stats::binomial()))
  p <- fit$fitted.values
  !fit$converged || any(p < 1e-8 | p > 1 - 1e-8) ||
    any(!is.finite(fit$coefficients[!is.na(fit$coefficients)]))
}

# Values a column can gate on: factors, and numeric columns with at most 10
# distinct values. NULL otherwise.
gate_values <- function(x) {
  if (is.factor(x)) {
    return(as.character(droplevels(x)))
  }
  if (is.numeric(x) && length(unique(x)) <= 10) {
    return(as.character(x))
  }
  NULL
}

# The fully recorded column whose values mark the most rows where `miss` is
# always TRUE. NULL if no value covers `min_not_asked` rows.
find_gate <- function(miss, data, cols) {
  best <- NULL
  for (col in cols) {
    key <- gate_values(data[[col]])
    if (is.null(key)) next
    n_all <- table(key)
    n_miss <- table(factor(key[miss], levels = names(n_all)))
    always <- names(n_all)[n_miss == n_all]
    if (!length(always) || length(always) == length(n_all)) next
    n_out <- sum(n_all[always])
    if (n_out < min_not_asked) next
    if (is.null(best) || n_out > best$rows) {
      best <- list(
        column = col, not_asked = always,
        asked = setdiff(names(n_all), always), rows = n_out
      )
    }
  }
  best
}

# Skip rules for every column with gaps. Returns `asked` (a named list of
# logical vectors, TRUE where the column was asked; only columns with a
# rule) and `skips` (a tibble describing the rules).
find_skips <- function(prep) {
  data <- prep$data
  n <- nrow(data)
  X_all <- NULL
  asked <- list()
  rows <- list()
  for (g in prep$gappy) {
    keep <- rep(TRUE, n)
    rules <- list()
    for (k in seq_len(max_skip_rules)) {
      miss <- is.na(data[[g]][keep])
      if (sum(miss) == 0) break
      sub <- data[keep, , drop = FALSE]
      gate <- find_gate(miss, sub, prep$complete)
      if (is.null(gate)) break
      # Only where the score test could not run on these rows anyway.
      X <- if (k == 1) {
        if (is.null(X_all)) X_all <- build_design(data, prep$complete, spline_df = 0)
        X_all
      } else {
        build_design(sub, prep$complete, spline_df = 0)
      }
      if (!separates(as.numeric(!miss), X)) break
      rules[[k]] <- gate
      keep[keep] <- !(gate_values(sub[[gate$column]]) %in% gate$not_asked)
    }
    if (!length(rules)) next
    asked[[g]] <- keep
    rows[[g]] <- tibble::tibble(
      variable = g,
      asked_when = paste(vapply(rules, asked_when_text, ""), collapse = " and "),
      not_asked = sum(!keep),
      missing_answers = sum(is.na(data[[g]][keep]))
    )
  }
  skips <- if (length(rows)) {
    do.call(rbind, unname(rows))
  } else {
    tibble::tibble(
      variable = character(), asked_when = character(),
      not_asked = integer(), missing_answers = integer()
    )
  }
  list(asked = asked, skips = skips)
}

# "`q7` is 1", "`q7` is 1 or 2", or "`q7` is not 0".
asked_when_text <- function(rule) {
  q <- function(v) {
    ifelse(grepl("^-?[0-9.]+$", v), v, paste0("\"", v, "\""))
  }
  if (length(rule$asked) <= 2 || length(rule$asked) <= length(rule$not_asked)) {
    paste0("`", rule$column, "` is ", paste(q(rule$asked), collapse = " or "))
  } else {
    paste0("`", rule$column, "` is not ", paste(q(rule$not_asked), collapse = " or "))
  }
}

# Rows of `prep` only (the columns stay).
subset_prep <- function(prep, rows) {
  if (is.null(rows)) {
    return(prep)
  }
  prep$data <- prep$data[rows, , drop = FALSE]
  prep
}

# The skip rules found for `data`, computed once and shared by mar(), mcar()
# and missr(). Columns are prepared as in mar().
inspect_gaps <- function(data) {
  prep <- prepare_data(data)
  c(find_skips(prep), list(recoded = prep$recoded))
}

# Per-column tests for gappy factors with 3 or more categories --------------

# Score test of each category as a yes/no column (1 = this category). The
# p-value is the smallest one times the number of categories tested
# (Bonferroni), and the statistic is that category's z.
category_test <- function(y, X, Xm, test = score_test) {
  lev <- levels(droplevels(y))
  if (length(lev) > 20) {
    return(untestable("too many categories (more than 20)"))
  }
  res <- lapply(lev, function(l) test(as.numeric(y == l), X, Xm))
  p <- vapply(res, function(r) r$p_value, numeric(1))
  if (all(is.na(p))) {
    return(res[[1]])
  }
  best <- which.min(p)
  list(
    statistic = res[[best]]$statistic,
    p_value = min(1, p[best] * sum(!is.na(p))),
    note = NA_character_
  )
}

# The score test with only the fully recorded columns most linked to the
# gaps, when there are too few missing values for all of them (the logistic
# model separates). Keeps one column per `gaps_per_covariate` missing values,
# at least one. Returns the test result and the columns used, or NULL if this
# doesn't apply or doesn't help.
few_gaps_test <- function(y, data, cols, Xm, test) {
  d <- as.numeric(!is.na(y))
  n_miss <- sum(d == 0)
  k <- max(1, floor(n_miss / gaps_per_covariate))
  if (n_miss < 5 || k >= length(cols)) {
    return(NULL)
  }
  dev0 <- suppressWarnings(stats::glm.fit(
    matrix(1, length(d), 1), d,
    family = stats::binomial()
  ))$deviance
  p <- vapply(cols, function(col) {
    X1 <- build_design(data, col, spline_df = 0)
    if (ncol(X1) < 2) {
      return(NA_real_)
    }
    fit <- suppressWarnings(stats::glm.fit(X1, d, family = stats::binomial()))
    stats::pchisq(max(dev0 - fit$deviance, 0), fit$rank - 1, lower.tail = FALSE)
  }, numeric(1))
  if (all(is.na(p))) {
    return(NULL)
  }
  # Most linked first, skipping any column that would make the model
  # separate again (with few gaps, the column most linked to them often has
  # a category without any).
  top <- character(0)
  for (col in cols[order(p, na.last = NA)]) {
    if (length(top) >= k) break
    if (!separates(d, build_design(data, c(top, col), spline_df = 0))) {
      top <- c(top, col)
    }
  }
  if (!length(top)) {
    return(NULL)
  }
  res <- test(y, build_design(data, top, spline_df = 0), Xm)
  if (is.na(res$p_value)) {
    return(NULL)
  }
  list(res = res, cols = top)
}

# Assumptions, in plain words ---------------------------------------------------

# Lines describing every assumption, for print(). `skips`, `recoded`,
# `categories` and `reduced` come from run_mar_tests(); `left_out` from
# mcar(). Empty when missr assumed nothing beyond its usual tests.
assumption_lines <- function(skips = NULL, recoded = character(0),
                             categories = character(0),
                             reduced = list(), left_out = character(0)) {
  wrap <- function(s, indent = 2, exdent = 4) {
    strwrap(s, width = 76, indent = indent, exdent = exdent)
  }
  out <- character(0)
  if (!is.null(skips) && nrow(skips)) {
    n <- nrow(skips)
    out <- c(out, wrap(paste0(
      "- Questions not asked: ", n, " column", if (n > 1) "s are" else " is",
      " missing in every row where another, fully recorded column has ",
      "certain values, as when a questionnaire skips questions that don't ",
      "apply. missr took those gaps as questions not asked, not as missing ",
      "answers, and tested each column only on the rows where it was asked:"
    )))
    for (w in unique(skips$asked_when)) {
      s <- skips[skips$asked_when == w, ]
      out <- c(out, wrap(paste0(
        "asked only when ", w, " (not asked in ",
        fmt_count(max(s$not_asked)), " rows): ", backtick(s$variable)
      ), indent = 4, exdent = 6))
    }
    none <- skips$variable[skips$missing_answers == 0]
    if (length(none)) {
      out <- c(out, wrap(paste0(
        "Every gap in ", backtick(none), " is a question not asked, so ",
        "nothing is missing there."
      ), indent = 4, exdent = 6))
    }
  }
  if (length(recoded)) {
    out <- c(out, wrap(paste0(
      "- Ordered categories: ", backtick_some(recoded, max_listed),
      " were tested as the ",
      "numbers 1, 2, 3, ... in the order of their categories, as if the ",
      "steps between categories were equal."
    )))
  }
  if (length(categories)) {
    out <- c(out, wrap(paste0(
      "- Categories: ", backtick_some(categories, max_listed),
      " have 3 or more categories ",
      "with no order missr can use, so each category was tested as its own ",
      "yes/no column."
    )))
  }
  if (length(reduced)) {
    cols <- names(reduced)
    out <- c(out, wrap(paste0(
      "- Fewer columns compared: for ", backtick(cols), ", the fully ",
      "recorded columns together predict almost exactly which rows have ",
      "gaps, usually because there are too few gaps for that many columns ",
      "(a model needs about ", gaps_per_covariate, " gaps per column). missr ",
      "compared their gaps only with the columns most linked to them that ",
      "don't do this: ",
      paste0(cols, ": ", vapply(reduced, backtick, ""), collapse = "; "), ". ",
      "If a column left out decides which values go missing, this check ",
      "can mistake that for MNAR."
    )))
  }
  if (length(left_out)) {
    which <- if (length(left_out) > max_listed) {
      paste("the", length(left_out), "columns with questions not asked")
    } else {
      backtick(left_out)
    }
    out <- c(out, wrap(paste0(
      "- Little's test left out ", which, ": it compares whole rows, so it ",
      "can't leave out only the rows where a question was not asked."
    )))
  }
  out
}

fmt_count <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)

assumptions_block <- function(lines) {
  if (!length(lines)) {
    return(character(0))
  }
  c("", "What missr assumed about your data:", lines)
}
