# "What missr found": the patterns in the gaps, in plain words, each with
# the mechanism it points to and a possible cause in terms of the columns.
# missr() computes these lines from the data and print() shows them.

# Categorical columns are compared against only up to this many levels.
max_levels <- 10
# Columns with gaps described one by one; the rest are summarised.
max_detailed <- 3
# Missing values count as "probably high (low)" when, going by the column
# their gaps follow, they would average this many SDs above (below) the
# recorded ones.
min_shift <- 0.25

# `asked`: for columns with questions not asked (see gaps.R), the rows where
# they were asked. Each such column is described on those rows only, so only
# its missing answers count as gaps.
findings_lines <- function(data, mcar_res, mar_res, alpha, asked = list()) {
  data <- as.data.frame(data, stringsAsFactors = FALSE)
  gappy <- names(data)[vapply(data, anyNA, logical(1))]
  gappy <- gappy[vapply(gappy, function(g) {
    anyNA(asked_rows(data, g, asked)[[g]])
  }, logical(1))]
  if (!length(gappy)) {
    return(character(0))
  }
  drivers <- gap_drivers(data, gappy, alpha, asked)
  pairs <- missing_together(data, gappy, asked)

  items <- list()
  followed <- gappy[!vapply(drivers, is.null, logical(1))]
  for (g in utils::head(followed, max_detailed)) {
    items <- c(items, driver_items(g, asked_rows(data, g, asked), drivers[[g]], mar_res))
  }
  if (length(followed) > max_detailed) {
    rest <- followed[-seq_len(max_detailed)]
    items <- c(items, list(list(head = paste0(
      "The gaps in ", backtick_some(rest), " also follow other columns."
    ))))
  }
  for (i in seq_len(nrow(pairs))) {
    items <- c(items, list(together_item(pairs$g[i], pairs$h[i], pairs$same[i])))
  }
  even <- setdiff(gappy, c(followed, pairs$g, pairs$h))
  if (length(even)) {
    items <- c(items, even_items(even, data, mcar_res, mar_res, alpha, asked))
  }
  format_items(items)
}

asked_mask <- function(asked, g, n) {
  if (is.null(asked[[g]])) rep(TRUE, n) else asked[[g]]
}

# The rows of `data` where column `g` was asked (all rows for most columns).
asked_rows <- function(data, g, asked) {
  rows <- asked[[g]]
  if (is.null(rows)) data else data[rows, , drop = FALSE]
}

# Number the findings and indent their sub-points and tables.
format_items <- function(items) {
  wrap <- function(s, indent, exdent) {
    strwrap(s, width = 76, indent = indent, exdent = exdent)
  }
  out <- character(0)
  for (i in seq_along(items)) {
    it <- items[[i]]
    num <- paste0(i, ". ")
    out <- c(
      out, if (i > 1) "",
      wrap(paste0(num, it$head), 0, nchar(num)),
      it$table,
      unlist(lapply(it$subs, function(s) wrap(paste("-", s), 3, 5))),
      if (length(it$after)) c("", wrap(it$after, 0, 0))
    )
  }
  out
}

backtick_some <- function(x, n = 3) {
  if (length(x) > n + 1) {
    return(paste0(
      paste(paste0("`", x[seq_len(n)], "`"), collapse = ", "), " and ",
      length(x) - n, " more columns"
    ))
  }
  backtick(x)
}

is_categorical <- function(x) {
  is.character(x) || is.factor(x) || is.logical(x)
}

# The groups of a categorical column: its levels, then NA (its gaps) if any.
group_levels <- function(x) {
  lev <- if (is.factor(x)) {
    levels(droplevels(x))
  } else {
    sort(unique(as.character(x[!is.na(x)])))
  }
  c(lev, if (anyNA(x)) NA_character_)
}

in_group <- function(x, level) {
  if (is.na(level)) is.na(x) else !is.na(x) & as.character(x) == level
}

# The column each column's gaps follow most closely, if any. Every column
# is compared with every other: categorical ones (their gaps as a group of
# their own) by a G-test, numeric ones by a logistic regression on the rows
# where they are recorded. Bonferroni-adjusted across all comparisons.
gap_drivers <- function(data, gappy, alpha, asked = list()) {
  res <- stats::setNames(vector("list", length(gappy)), gappy)
  for (g in gappy) {
    dg <- asked_rows(data, g, asked)
    miss <- is.na(dg[[g]])
    tests <- list()
    for (cn in setdiff(names(dg), g)) {
      r <- tryCatch(driver_test(miss, dg[[cn]]), error = function(e) NULL)
      if (!is.null(r) && !is.na(r$p)) {
        r$column <- cn
        tests[[length(tests) + 1]] <- r
      }
    }
    res[[g]] <- tests
  }
  n_tests <- sum(lengths(res))
  out <- stats::setNames(vector("list", length(gappy)), gappy)
  for (g in gappy) {
    if (!length(res[[g]])) next
    p <- vapply(res[[g]], function(r) r$p, numeric(1))
    best <- res[[g]][[which.min(p)]]
    if (best$p * n_tests < alpha) out[g] <- list(best)
  }
  out
}

driver_test <- function(miss, x) {
  if (is_categorical(x)) {
    lev <- group_levels(x)
    if (length(lev) < 2 || sum(!is.na(lev)) > max_levels) {
      return(NULL)
    }
    n <- vapply(lev, function(l) sum(in_group(x, l)), numeric(1))
    m <- vapply(lev, function(l) sum(miss[in_group(x, l)]), numeric(1))
    rate <- sum(m) / sum(n)
    if (rate == 0 || rate == 1) {
      return(NULL)
    }
    obs <- c(m, n - m)
    expd <- c(n * rate, n * (1 - rate))
    g2 <- 2 * sum(ifelse(obs > 0, obs * log(obs / expd), 0))
    return(list(
      type = "cat",
      p = stats::pchisq(g2, length(lev) - 1, lower.tail = FALSE),
      level = unname(lev), n = unname(n), missing = unname(m)
    ))
  }
  if (!is.numeric(x)) {
    return(NULL)
  }
  keep <- !is.na(x)
  d <- as.numeric(miss[keep])
  if (sum(keep) < 10 || length(unique(d)) < 2 || stats::sd(x[keep]) == 0) {
    return(NULL)
  }
  v <- (x[keep] - mean(x[keep])) / stats::sd(x[keep])
  null <- logit_fit(matrix(1, length(d), 1), d)
  full <- logit_fit(cbind(1, v), d)
  list(
    type = "num", p = lr_test_p(null, full),
    m1 = mean(x[keep & miss]), m0 = mean(x[keep & !miss])
  )
}

fmt_group <- function(col, level) {
  if (is.na(level)) {
    paste0("`", col, "` is missing")
  } else {
    paste0("`", col, "` is \"", level, "\"")
  }
}

# Where the MNAR check stands for column g, as a sentence. `what` names
# what was checked: "this" after a sentence about MNAR, or "MNAR".
mnar_status <- function(g, mar_res, what = "this") {
  t <- mar_res$tests[mar_res$tests$variable == g, ]
  if (any(t$conclusion == "Evidence of MNAR")) {
    return("missr's instrument check confirms MNAR.")
  }
  if (any(t$conclusion == "MNAR ruled out")) {
    return("But missr's instrument check ruled MNAR out.")
  }
  if (any(t$conclusion == "MNAR or MAR")) {
    return(paste0("missr's check found hints of ", what, ", but not enough to be sure."))
  }
  if (any(t$conclusion == "No evidence of MNAR")) {
    return(paste0(
      "missr's check found no sign of ", what, ", but isn't strong enough ",
      "here to rule it out."
    ))
  }
  note <- t$note[t$conclusion == "Not testable"]
  lead <- if (what == "this") "missr can't check which:" else "missr can't check for MNAR:"
  paste(lead, plain_note(if (length(note)) note[1] else NA))
}

mnar_settled <- function(g, mar_res) {
  t <- mar_res$tests[mar_res$tests$variable == g, ]
  any(t$conclusion %in% c("Evidence of MNAR", "MNAR ruled out"))
}

# Findings for a column whose gaps follow another column.
driver_items <- function(g, data, drv, mar_res) {
  gb <- paste0("`", g, "`")
  cb <- paste0("`", drv$column, "`")
  if (drv$type == "cat") {
    rate <- drv$missing / drv$n
    rec <- !is.na(drv$level)
    top <- if (any(rec)) drv$level[rec][which.max(rate[rec])] else NA
    hit <- drv$missing > 0
    table <- NULL
    if (sum(hit) == 1) {
      only <- drv$level[hit]
      where <- if (is.na(only)) {
        paste(cb, "is also missing")
      } else {
        paste0(cb, " is \"", only, "\"")
      }
      head <- paste0(
        gb, " is missing only where ", where, " (", drv$missing[hit], " of ",
        drv$n[hit], " rows), and never otherwise (0 of ", sum(drv$n[!hit]),
        " rows)."
      )
      not_mcar <- "So it isn't MCAR: pure chance would spread the gaps over all rows."
      if (is.na(only)) top <- NA
    } else {
      head <- paste0("Whether ", gb, " is missing depends strongly on ", cb, ":")
      labels <- paste0(vapply(drv$level, function(l) fmt_group(drv$column, l), ""), ":")
      table <- paste0(
        "     ", format(labels), "  ",
        format(as.character(drv$missing), justify = "right"), " of ",
        format(as.character(drv$n)), " missing (", fmt_pct(rate), ")"
      )
      not_mcar <- "So it isn't MCAR: pure chance would give similar rates in each group."
    }
    mar_cause <- if (is.na(top)) {
      paste0(
        "It fits MAR: whatever stops ", cb, " being recorded may stop ", gb,
        " too, whatever its value."
      )
    } else {
      paste0(
        "It fits MAR: something about rows where ", cb, " is \"", top,
        "\" may stop ", gb, " being recorded, whatever its value."
      )
    }
    cause <- if (is.na(top)) {
      paste("whatever stops", cb, "being recorded")
    } else {
      paste0("something about rows where ", cb, " is \"", top, "\"")
    }
    direction <- if (!is.na(top)) {
      cat_direction(g, data[[g]], data[[drv$column]], drv$column, top)
    }
  } else {
    up <- drv$m1 > drv$m0
    hl <- if (up) "higher" else "lower"
    head <- paste0(
      gb, " is missing more often where ", cb, " is ", hl, " (", cb,
      " averages ", fmt_avg(drv$m1), " where ", gb, " is missing, against ",
      fmt_avg(drv$m0), " where it was recorded)."
    )
    table <- NULL
    not_mcar <- paste0(
      "So it isn't MCAR: pure chance wouldn't make the gaps follow ", cb, "."
    )
    mar_cause <- paste0(
      "It fits MAR: something linked to ", hl, " ", cb, " may stop ", gb,
      " being recorded, whatever its value."
    )
    cause <- paste(hl, cb)
    direction <- num_direction(g, data[[g]], data[[drv$column]], drv$column)
  }

  t <- mar_res$tests
  if (any(t$variable == g & t$conclusion == "Evidence of MNAR")) {
    mar_cause <- sub("^It fits MAR:", "On its own, this would fit MAR:", mar_cause)
  }
  first <- list(head = head, table = table, subs = c(not_mcar, mar_cause))
  if (is.null(direction)) {
    first$subs <- c(first$subs, paste(
      "It could still be MNAR, if the values of", gb, "themselves decide",
      "what goes missing.", mnar_status(g, mar_res)
    ))
    return(list(first))
  }
  hl <- if (direction$up) "high" else "low"
  second <- list(
    head = direction$text,
    subs = c(
      paste0(
        "That fits MNAR as well: ", hl, " values of ", gb,
        " themselves may be what goes unrecorded."
      ),
      mnar_status(g, mar_res)
    )
  )
  if (!mnar_settled(g, mar_res)) {
    second$after <- paste0(
      "Which is right depends on why ", gb, " is missing: because of ",
      cause, " (MAR), or because the values were ", hl, " (MNAR). How the ",
      "data were collected usually settles this."
    )
  }
  list(first, second)
}

# Does the group whose gaps stand out also have high or low values of `g`?
# Each missing value is guessed as its group's recorded average. Returns the
# sentence and the direction, or NULL.
cat_direction <- function(g, y, x, col, top) {
  if (!is.numeric(y)) {
    return(NULL)
  }
  rec <- !is.na(y)
  lev <- group_levels(x)
  lev <- lev[!is.na(lev)]
  means <- stats::setNames(vapply(lev, function(l) {
    sel <- rec & in_group(x, l)
    if (any(sel)) mean(y[sel]) else NA_real_
  }, numeric(1)), lev)
  if (is.na(means[[top]])) {
    return(NULL)
  }
  guess <- unname(means[as.character(x[!rec])])
  guess <- guess[!is.na(guess)]
  m0 <- mean(y[rec])
  s <- stats::sd(y[rec])
  if (!length(guess) || !is.finite(s) || s == 0) {
    return(NULL)
  }
  m1 <- mean(guess)
  up <- m1 > m0
  if (abs(m1 - m0) < min_shift * s || (means[[top]] > m0) != up) {
    return(NULL)
  }
  ok <- means[!is.na(means)]
  others <- setdiff(names(ok), top)
  others <- others[order(if (up) -ok[others] else ok[others])]
  others <- utils::head(others, 3)
  word <- if (length(ok) >= 3 && means[[top]] == (if (up) max(ok) else min(ok))) {
    if (up) "the highest" else "the lowest"
  } else {
    if (up) "higher" else "lower"
  }
  against <- and_list(paste0(fmt_values(ok[others]), " for \"", others, "\""))
  text <- paste0(
    "Rows where `", col, "` is \"", top, "\" also have ", word,
    " recorded `", g, "` (average ", fmt_avg(means[[top]]), ", against ",
    against, "). So the missing values of `", g, "` were probably ",
    if (up) "high" else "low", " too."
  )
  list(text = text, up = up)
}

# Does a numeric column the gaps follow also predict the values of `g`?
num_direction <- function(g, y, x, col) {
  if (!is.numeric(y)) {
    return(NULL)
  }
  both <- !is.na(y) & !is.na(x)
  guess_rows <- is.na(y) & !is.na(x)
  if (sum(both) < 10 || !any(guess_rows)) {
    return(NULL)
  }
  r <- suppressWarnings(stats::cor(x[both], y[both]))
  if (!is.finite(r) || abs(r) < 0.1) {
    return(NULL)
  }
  b <- stats::lm.fit(cbind(1, x[both]), y[both])$coefficients
  m1 <- mean(b[1] + b[2] * x[guess_rows])
  m0 <- mean(y[!is.na(y)])
  s <- stats::sd(y[!is.na(y)])
  if (!is.finite(s) || s == 0 || abs(m1 - m0) < min_shift * s) {
    return(NULL)
  }
  up <- m1 > m0
  text <- paste0(
    "`", col, "` also predicts `", g, "`: where `", col, "` is higher, `", g,
    "` tends to be ", if (r > 0) "higher" else "lower", ". So the missing ",
    "values of `", g, "` were probably ", if (up) "high" else "low",
    " (about ", fmt_avg(m1), " on average, going by `", col, "`, against ",
    fmt_avg(m0), " for the recorded ones)."
  )
  list(text = text, up = up)
}

# An average for a sentence: one decimal place, or 2 significant digits
# below 1.
fmt_avg <- function(x) {
  if (abs(x) >= 1) {
    formatC(x, format = "f", digits = 1, big.mark = ",")
  } else {
    as.character(signif(x, 2))
  }
}

fmt_values <- function(x) vapply(x, fmt_avg, character(1), USE.NAMES = FALSE)

and_list <- function(x) {
  if (length(x) <= 1) {
    return(x)
  }
  paste(paste(x[-length(x)], collapse = ", "), "and", x[length(x)])
}

# Pairs of columns with gaps where one is always missing when the other is:
# `g` is missing wherever `h` is (`same`: and nowhere else). At most 3.
missing_together <- function(data, gappy, asked = list()) {
  g <- h <- character(0)
  same <- logical(0)
  n <- nrow(data)
  for (hh in gappy) {
    for (gg in gappy) {
      if (gg == hh) next
      # Only rows where both questions were asked.
      rows <- asked_mask(asked, hh, n) & asked_mask(asked, gg, n)
      mh <- is.na(data[[hh]])[rows]
      mg <- is.na(data[[gg]])[rows]
      if (sum(mh) < 5 || !all(mg[mh])) next
      s <- all(mh == mg)
      if (s && match(gg, gappy) < match(hh, gappy)) next
      g <- c(g, gg)
      h <- c(h, hh)
      same <- c(same, s)
    }
  }
  utils::head(data.frame(g = g, h = h, same = same, stringsAsFactors = FALSE), 3)
}

together_item <- function(g, h, same) {
  list(
    head = if (same) {
      paste0("`", g, "` and `", h, "` are always missing together.")
    } else {
      paste0("Where `", h, "` is missing, `", g, "` always is too.")
    },
    subs = paste(
      "Some rows lost both values at once, which suggests one cause behind",
      "both gaps (for example, a whole section of a form left blank). The",
      "data can't show whether that cause was the values themselves (MNAR)."
    )
  )
}

# Findings for columns whose gaps follow no other column. Each is checked
# with Little's test on that column and the fully recorded numeric columns
# (the whole data's test when there are none).
even_items <- function(even, data, mcar_res, mar_res, alpha, asked = list()) {
  prep <- prepare_data(data)
  col_p <- vapply(even, function(v) {
    pv <- subset_prep(prep, asked[[v]])
    p <- tryCatch(little_column(pv$data[[v]], pv), error = function(e) NA_real_)
    if (is.na(p)) mcar_res$p_value else p
  }, numeric(1))
  # One line per MNAR status. When the columns differ, each line says which
  # columns it is about.
  status <- function(cols) {
    s <- vapply(cols, function(v) mnar_status(v, mar_res, "MNAR"), "")
    u <- unique(s)
    if (length(u) <= 1) {
      return(u)
    }
    vapply(u, function(x) {
      x <- sub("^But ", "", x)
      paste0("For ", backtick_some(cols[s == x | s == paste("But", x)]), ": ", x)
    }, "", USE.NAMES = FALSE)
  }
  items <- list()
  differ <- even[!is.na(col_p) & col_p < alpha]
  if (length(differ)) {
    items <- c(items, list(list(
      head = paste(
        "The gaps in", backtick_some(differ), "don't clearly follow any one",
        "column, but rows with a gap still differ from complete rows in their",
        "other values."
      ),
      subs = c(
        "So it isn't MCAR: pure chance wouldn't make those rows differ.",
        paste(
          "Several columns together (MAR) or the missing values themselves",
          "(MNAR) could decide what goes missing."
        ),
        status(differ)
      )
    )))
  }
  even <- setdiff(even, differ)
  if (!length(even)) {
    return(items)
  }
  all_gappy <- length(even) == sum(vapply(data, anyNA, logical(1)))
  which <- if (all_gappy && length(even) > 1) {
    "The gaps"
  } else {
    paste("The gaps in", backtick_some(even))
  }
  others <- setdiff(names(data), even)
  compared <- if (length(even) == 1 && length(others) >= 1 && length(others) <= 3) {
    or_list(paste0("`", others, "`"))
  } else {
    "any of the other columns"
  }
  frac <- fmt_pct(range(vapply(even, function(v) {
    mean(is.na(asked_rows(data, v, asked)[[v]]))
  }, 0)))
  share <- if (length(even) == 1) {
    paste0("About ", frac[1], " of its values are missing")
  } else if (frac[1] == frac[2]) {
    paste0("About ", frac[1], " of each column is missing")
  } else {
    paste0("Between ", frac[1], " and ", frac[2], " of each column is missing")
  }
  p <- mcar_res$p_value
  weak <- is.na(p) || is.na(mcar_res$power) || mcar_res$power < enough_power
  c(items, list(
    list(
      head = paste0(
        which, " are spread evenly. ", share, ", and rows with a gap look ",
        "like complete rows, with similar values in the other columns."
      ),
      subs = c(
        paste0(
          "That fits MCAR. It's what pure chance looks like: for example, a ",
          "recording failing now and then for reasons unrelated to the values.",
          if (weak) " But with this few rows, a pattern could be missed."
        ),
        paste0(
          "No sign of MAR: the gaps don't follow ", compared, ". If gaps were ",
          "more common for some values of another column, that would point ",
          "to MAR."
        )
      )
    ),
    list(
      head = paste0(
        "missr can't rule out MNAR",
        if (!all_gappy) paste(" for", backtick_some(even)),
        ". If values went missing because they were extreme (say, too high ",
        "to measure), the gaps could still look evenly spread."
      ),
      subs = status(even)
    )
  ))
}

or_list <- function(x) {
  if (length(x) <= 1) {
    return(x)
  }
  paste(paste(x[-length(x)], collapse = ", "), "or", x[length(x)])
}
