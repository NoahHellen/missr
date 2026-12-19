# Shared engine behind mar() and mnar(). Internal: nothing here is exported.
#
# For each column with gaps ("gappy" column) we run:
#   * the score test of Wang, Lu & Liu (2023, Biometrics) for H0: MAR,
#     using only the fully recorded ("complete") columns as covariates;
#   * optionally, an instrument test (in the spirit of Breunig 2019) when the
#     user names an instrument for that column.
# All p-values in one call are Holm-adjusted together and the whole data
# frame gets one verdict. A score-test rejection is reported as "MNAR or
# MAR" when missingness bends with the fully recorded columns, because a
# linear logistic missingness model then cannot tell the two apart.

# Input checks shared by mar() and mnar() ------------------------------------

check_input <- function(data) {
  if (!is.data.frame(data)) {
    stop("Expected a data.frame object.", call. = FALSE)
  }
  if (!anyNA(data)) {
    stop("There is no missing data in this dataset.", call. = FALSE)
  }
  invisible(TRUE)
}

check_alpha <- function(alpha) {
  if (!is.numeric(alpha) || length(alpha) != 1 || is.na(alpha) ||
    alpha <= 0 || alpha >= 1) {
    stop("`alpha` must be a single number between 0 and 1.", call. = FALSE)
  }
  invisible(TRUE)
}

check_verbose <- function(verbose) {
  if (!is.logical(verbose) || length(verbose) != 1 || is.na(verbose)) {
    stop("`verbose` must be TRUE or FALSE.", call. = FALSE)
  }
  invisible(TRUE)
}

# Turn character and logical columns into factors, then split the columns
# into those with gaps and those that are fully recorded.
prepare_data <- function(data) {
  data <- as.data.frame(data, stringsAsFactors = FALSE)
  data[] <- lapply(data, function(x) {
    if (is.character(x) || is.logical(x)) factor(x) else x
  })
  has_na <- vapply(data, anyNA, logical(1))
  # Columns with gaps whose 3 or more categories have an order (ordered
  # factors, or levels that are all numbers) are tested as numbers. Fully
  # recorded columns stay factors, so the covariates don't change.
  recoded <- names(data)[has_na & vapply(data, is_ordinal, logical(1))]
  for (v in recoded) data[[v]] <- ordinal_scores(data[[v]])
  list(
    data = data,
    gappy = names(data)[has_na],
    complete = names(data)[!has_na],
    recoded = recoded
  )
}

is_ordinal <- function(x) {
  if (!is.factor(x) || nlevels(droplevels(x)) < 3) {
    return(FALSE)
  }
  is.ordered(x) || !anyNA(suppressWarnings(as.numeric(levels(droplevels(x)))))
}

ordinal_scores <- function(x) {
  x <- droplevels(x)
  num <- suppressWarnings(as.numeric(levels(x)))
  if (!anyNA(num)) num[as.integer(x)] else as.numeric(as.integer(x))
}

check_instrument <- function(instrument, prep) {
  if (is.null(instrument)) {
    return(character(0))
  }
  if (!is.character(instrument) || is.null(names(instrument)) ||
    any(names(instrument) == "") || anyNA(instrument)) {
    stop(
      "`instrument` must be a named character vector, e.g. ",
      "`instrument = c(employees = \"employees_last_year\")`.",
      call. = FALSE
    )
  }
  if (anyDuplicated(names(instrument))) {
    stop("Each column can have only one instrument.", call. = FALSE)
  }
  bad_names <- setdiff(names(instrument), prep$gappy)
  if (length(bad_names) > 0) {
    stop(
      "`instrument` names must be columns with missing values. ",
      "Not a column with missing values: ",
      paste0("`", bad_names, "`", collapse = ", "), ".",
      call. = FALSE
    )
  }
  bad_values <- setdiff(instrument, prep$complete)
  if (length(bad_values) > 0) {
    stop(
      "An instrument must be a fully recorded column (no missing values). ",
      "Not fully recorded or not found: ",
      paste0("`", bad_values, "`", collapse = ", "), ".",
      call. = FALSE
    )
  }
  not_numeric <- instrument[!vapply(
    prep$data[instrument], is.numeric, logical(1)
  )]
  if (length(not_numeric) > 0) {
    stop(
      "An instrument must be a numeric column. Not numeric: ",
      paste0("`", not_numeric, "`", collapse = ", "), ".",
      call. = FALSE
    )
  }
  instrument
}

# Design matrix --------------------------------------------------------------

# Covariates for the working models. With spline_df > 0, numeric columns
# with many distinct values enter through a natural cubic spline; otherwise
# linearly. Factors become dummy variables. Aliased columns are dropped.
build_design <- function(data, cols, spline_df = 0) {
  n <- nrow(data)
  parts <- list(matrix(1, nrow = n, ncol = 1, dimnames = list(NULL, "(I)")))
  for (col in cols) {
    x <- data[[col]]
    if (is.numeric(x)) {
      b <- NULL
      if (spline_df > 0 && length(unique(x)) >= 10) {
        # Many tied values (e.g. lots of zeros) make ns() warn that it moved
        # knots; the basis is still valid, so keep the warning quiet.
        b <- tryCatch(
          suppressWarnings(splines::ns(x, df = spline_df)),
          error = function(e) NULL
        )
      }
      if (!is.null(b)) {
        colnames(b) <- paste0(col, "_ns", seq_len(ncol(b)))
        parts[[col]] <- matrix(
          as.numeric(b),
          nrow = n, dimnames = list(NULL, colnames(b))
        )
      } else {
        parts[[col]] <- matrix(x, ncol = 1, dimnames = list(NULL, col))
      }
    } else if (is.factor(x)) {
      x <- droplevels(x)
      if (nlevels(x) < 2 || nlevels(x) > 20) next
      m <- stats::model.matrix(~x)[, -1, drop = FALSE]
      colnames(m) <- paste0(col, "_", levels(x)[-1])
      parts[[col]] <- m
    }
  }
  X <- do.call(cbind, unname(parts))
  q <- qr(X)
  X[, sort(q$pivot[seq_len(q$rank)]), drop = FALSE]
}

# Notes on score-test rejections that are not an answer. The verdict reads
# them back to say why (see mnar_or_mar_reasons()).
note_bends <- "whether values are missing bends with the fully recorded columns"
note_low_power <- "too little data or too weak an instrument to rule out MNAR"
note_disagree <- "the instrument test ruled out MNAR, so the two tests disagree"
note_separates <-
  "the fully recorded columns separate missing from recorded rows (almost) perfectly"
note_not_asked <- "every gap is a question not asked, so no answers are missing"
note_unconfirmed <- paste(
  "the score test alone often raises false alarms; an instrument test can",
  "confirm it"
)

# Score test (Wang, Lu & Liu 2023, Theorem 2) --------------------------------

# y:  the gappy column (numeric, NA where missing).
# X:  covariates for the logistic missingness model, x in pi(x'beta). Must
#     include an intercept column. Linear terms, as in the paper: the test
#     draws its information from this model's shape, so a flexible model here
#     would absorb the very signal being tested.
# Xm: basis for the outcome mean model mu(x, theta) = Xm theta, so that
#     grad_theta mu = Xm. Defaults to X. Must include an intercept column.
# Returns the statistic (z), the two-sided p-value and a note.
#
# Notation follows Section 2.2 of the paper. d = 1 when y is observed.
# pi_hat comes from the logistic fit of d on X (MLE under H0) and
# mu = X theta_hat from least squares on the observed rows, so grad mu = x.
score_test <- function(y, X, Xm = X) {
  d <- as.numeric(!is.na(y))
  n <- length(d)
  obs <- d == 1
  if (ncol(X) < 2) {
    return(untestable("no fully recorded columns to compare against"))
  }
  if (sum(!obs) < 5) {
    return(untestable("fewer than 5 missing values"))
  }
  if (sum(obs) <= max(ncol(X), ncol(Xm)) + 5) {
    return(untestable("too few recorded values"))
  }

  # S2 is unchanged by shifting y (the logistic score sums to zero), and the
  # z statistic is unchanged by rescaling y. Standardising keeps the variance
  # terms well conditioned.
  y_obs <- y[obs]
  sd_y <- stats::sd(y_obs)
  if (!is.finite(sd_y) || sd_y == 0) {
    return(untestable("the recorded values are all the same"))
  }
  y <- (y - mean(y_obs)) / sd_y

  fit_p <- suppressWarnings(
    stats::glm.fit(X, d, family = stats::binomial())
  )
  pi_hat <- fit_p$fitted.values
  # glm.fit can report convergence under quasi-complete separation (e.g.
  # values are never missing in one year), with fitted probabilities pinned
  # at 0 or 1. Treat that as separation too (same rule as separates()).
  separated <- any(pi_hat < 1e-8 | pi_hat > 1 - 1e-8)
  if (!fit_p$converged || separated ||
    any(!is.finite(fit_p$coefficients[!is.na(fit_p$coefficients)]))) {
    return(untestable(note_separates))
  }

  fit_m <- stats::lm.fit(Xm[obs, , drop = FALSE], y[obs])
  theta <- fit_m$coefficients
  theta[is.na(theta)] <- 0
  mu <- drop(Xm %*% theta)
  y0 <- ifelse(obs, y, 0)
  eps <- ifelse(obs, y - mu, 0)
  w <- pi_hat * (1 - pi_hat)

  # Score statistic S2
  s <- sum(d * (1 - pi_hat) * y0 - (1 - d) * pi_hat * mu)

  # Moment estimators of the terms in Theorem 2
  a_mat <- crossprod(X * w, X) / n
  a1 <- colSums(X * (w * mu)) / n
  a2 <- sum((1 - pi_hat)^2 * (d * eps^2 + pi_hat * mu^2)) / n
  b3 <- colSums(Xm * w) / n
  b4 <- sum(pi_hat^2 * (1 - pi_hat) * mu^2) / n
  c1 <- crossprod(Xm * pi_hat, Xm) / n
  c2 <- crossprod(Xm * (d * eps^2), Xm) / n
  c3 <- colSums(Xm * ((1 - pi_hat) * d * eps^2)) / n

  c1_inv_b3 <- tryCatch(solve(c1, b3), error = function(e) NULL)
  a_inv_a1 <- tryCatch(solve(a_mat, a1), error = function(e) NULL)
  if (is.null(c1_inv_b3) || is.null(a_inv_a1)) {
    return(untestable("the model could not be fitted (singular matrix)"))
  }

  sigma2 <- a2 + b4 - sum(a1 * a_inv_a1) +
    drop(crossprod(c1_inv_b3, c2 %*% c1_inv_b3)) -
    2 * sum(c1_inv_b3 * c3)

  if (!is.finite(sigma2) || sigma2 <= 1e-12) {
    return(untestable(
      "the score test has no information here (it needs fully recorded numeric columns that predict this column)"
    ))
  }

  z <- s / sqrt(n * sigma2)
  list(statistic = z, p_value = 2 * stats::pnorm(-abs(z)), note = NA_character_)
}

# Does whether y is missing follow a straight line (on the logistic scale) in
# the fully recorded columns? Compare the linear logistic model the score test
# assumes with an additive spline model by a likelihood ratio test. If
# missingness bends (e.g. values missing only at young ages, or at both
# extremes), the score test can mistake the bend for MNAR. Under MNAR,
# missingness usually bends too, so a small p-value here means the score test
# cannot tell MAR from MNAR. Returns the p-value, or NA if there is nothing to
# bend (no numeric columns with enough distinct values).
logistic_gof <- function(y, X_lin, X_flex) {
  d <- as.numeric(!is.na(y))
  fit0 <- suppressWarnings(stats::glm.fit(X_lin, d, family = stats::binomial()))
  fit1 <- suppressWarnings(stats::glm.fit(X_flex, d, family = stats::binomial()))
  df <- fit1$rank - fit0$rank
  if (df < 1) {
    return(NA_real_)
  }
  stats::pchisq(max(fit0$deviance - fit1$deviance, 0), df, lower.tail = FALSE)
}

# Does whether y is missing depend on any fully recorded column, in a
# straight line or a curve? For each column, compare an intercept-only
# logistic model with one on that column (a spline for numeric columns) by a
# likelihood ratio test, then take the smallest p-value times the number of
# columns (Bonferroni). Little's test only compares averages, so it misses
# values going missing at both extremes of a recorded column; this check
# catches that. One small test per column keeps more power than one test on
# all columns at once. Returns the p-value, or NA.
link_test <- function(y, data, cols) {
  d <- as.numeric(!is.na(y))
  if (sum(d == 0) < 5 || length(cols) == 0) {
    return(NA_real_)
  }
  dev0 <- suppressWarnings(stats::glm.fit(
    matrix(1, length(d), 1), d,
    family = stats::binomial()
  ))$deviance
  p <- vapply(cols, function(col) {
    X1 <- build_design(data, col, spline_df = 3)
    if (ncol(X1) < 2) {
      return(NA_real_)
    }
    fit1 <- suppressWarnings(stats::glm.fit(X1, d, family = stats::binomial()))
    df <- fit1$rank - 1
    if (df < 1) {
      return(NA_real_)
    }
    stats::pchisq(max(dev0 - fit1$deviance, 0), df, lower.tail = FALSE)
  }, numeric(1))
  if (all(is.na(p))) {
    return(NA_real_)
  }
  min(1, min(p, na.rm = TRUE) * sum(!is.na(p)))
}

untestable <- function(reason) {
  list(statistic = NA_real_, p_value = NA_real_, note = reason)
}

# Instrument test --------------------------------------------------------------

# Under MAR, once the other fully recorded columns are accounted for, the
# instrument w should not help predict whether y is missing: w is linked to
# missingness only through y, and y's influence is ruled out by MAR. Under
# MNAR, w carries information about the missing y values and so predicts
# missingness. We compare logistic models with and without w by a
# likelihood ratio test. w enters as a straight line and a square, so the
# test also catches values going missing at both extremes, where missingness
# rises with w on both sides and a straight line alone would see nothing.
instrument_test <- function(y, X_other, w, alpha = 0.01) {
  d <- as.numeric(!is.na(y))
  obs <- d == 1
  if (sum(!obs) < 5) {
    return(c(untestable("fewer than 5 missing values"),
      strength = NA_real_, power = NA_real_
    ))
  }
  strength <- suppressWarnings(stats::cor(w[obs], y[obs]))
  fit0 <- suppressWarnings(
    stats::glm.fit(X_other, d, family = stats::binomial())
  )
  ws <- as.numeric(scale(w))
  X1 <- cbind(X_other, w = ws, w2 = ws^2)
  fit1 <- suppressWarnings(stats::glm.fit(X1, d, family = stats::binomial()))
  df <- fit1$rank - fit0$rank
  if (df < 1) {
    return(c(
      untestable("the instrument is already explained by the other columns"),
      strength = strength, power = NA_real_
    ))
  }
  lr <- max(fit0$deviance - fit1$deviance, 0)
  power <- instrument_power(y, X_other, w, df, alpha)
  note <- NA_character_
  if (is.na(strength) || abs(strength) < 0.3) {
    note <- "Weak instrument (|r| < 0.3): low power to detect MNAR"
  }
  list(
    statistic = lr,
    p_value = stats::pchisq(lr, df = df, lower.tail = FALSE),
    note = note,
    strength = strength,
    power = power
  )
}

# Effect size missr must be able to detect before it rules MNAR out: the
# odds that a value is missing double for each standard deviation of the
# value itself.
mnar_effect <- log(2)

# The instrument test's chance of detecting MNAR of size `mnar_effect`, for
# whichever is harder to detect: missingness rising with the value (a
# straight line) or rising at both extremes (a U shape). The instrument only
# sees the part of y it explains beyond the other columns (delta_r2). Under
# straight-line MNAR the logistic missingness model then gains a term with
# variance mnar_effect^2 * delta_r2; under U-shaped MNAR, one with variance
# mnar_effect^2 * delta_r2^2 (the square of a normal variable keeps only the
# square of the share explained). A likelihood ratio test for such a term is
# approximately noncentral chi-squared with noncentrality
# n * p * (1 - p) * variance, p the share missing.
instrument_power <- function(y, X_other, w, df, alpha) {
  obs <- !is.na(y)
  y_obs <- y[obs]
  if (sum(obs) <= ncol(X_other) + 3 || stats::var(y_obs) == 0) {
    return(NA_real_)
  }
  rss <- function(X) sum(stats::lm.fit(X, y_obs)$residuals^2)
  X0 <- X_other[obs, , drop = FALSE]
  rss0 <- rss(X0)
  rss1 <- rss(cbind(X0, w[obs]))
  delta_r2 <- max(rss0 - rss1, 0) / sum((y_obs - mean(y_obs))^2)
  p <- mean(!obs)
  ncp <- length(y) * p * (1 - p) * mnar_effect^2 * delta_r2^2
  stats::pchisq(stats::qchisq(1 - alpha, df), df, ncp = ncp, lower.tail = FALSE)
}

# Candidate instruments ---------------------------------------------------------

# Complete numeric columns that are at least moderately correlated with the
# gappy column among recorded rows. These are suggestions only and are never
# used automatically: whether a column affects missingness only through the
# gappy column cannot be checked from the data.
find_candidates <- function(prep, gappy, instrument, threshold = 0.3) {
  rows <- list()
  numeric_complete <- prep$complete[vapply(
    prep$data[prep$complete], is.numeric, logical(1)
  )]
  for (g in setdiff(gappy, names(instrument))) {
    y <- prep$data[[g]]
    if (!is.numeric(y) || length(numeric_complete) == 0) next
    obs <- !is.na(y)
    r <- vapply(numeric_complete, function(col) {
      suppressWarnings(stats::cor(prep$data[[col]][obs], y[obs]))
    }, numeric(1))
    keep <- !is.na(r) & abs(r) >= threshold
    if (any(keep)) {
      r <- r[keep]
      r <- r[order(-abs(r))][seq_len(min(3, sum(keep)))]
      rows[[g]] <- tibble::tibble(
        variable = g, candidate = names(r), correlation = unname(r)
      )
    }
  }
  if (length(rows) == 0) {
    return(tibble::tibble(
      variable = character(), candidate = character(), correlation = numeric()
    ))
  }
  do.call(rbind, rows)
}

# Run every test --------------------------------------------------------------

run_mar_tests <- function(data, instrument = NULL, alpha = 0.01,
                          gaps = NULL) {
  check_input(data)
  check_alpha(alpha)
  prep <- prepare_data(data)
  instrument <- check_instrument(instrument, prep)
  # Questions not asked (see gaps.R): each such column is tested only on the
  # rows where it was asked.
  if (is.null(gaps)) gaps <- find_skips(prep)

  # Outcome mean model: flexible (splines), so curves are not mistaken for
  # MNAR. Missingness model: linear logistic, as in Wang, Lu & Liu (2023).
  X_mean_all <- build_design(prep$data, prep$complete, spline_df = 3)
  rows <- list()
  bend_p <- numeric(0) # goodness-of-fit p-value per test row (NA if none)
  link_p <- stats::setNames(rep(NA_real_, length(prep$gappy)), prep$gappy)
  categories <- character(0) # tested one category at a time
  reduced <- list() # tested against fewer fully recorded columns
  not_asked <- character(0) # every gap a question not asked
  for (g in prep$gappy) {
    asked <- gaps$asked[[g]]
    pd <- if (is.null(asked)) prep$data else prep$data[asked, , drop = FALSE]
    X_mean <- if (is.null(asked)) {
      X_mean_all
    } else {
      build_design(pd, prep$complete, spline_df = 3)
    }
    y <- pd[[g]]
    if (is.factor(y) && nlevels(droplevels(y)) == 2) {
      y <- as.numeric(droplevels(y)) - 1
    }
    w_name <- if (g %in% names(instrument)) instrument[[g]] else NA_character_
    # An instrument is assumed not to affect missingness, so it is left out
    # of the missingness model. This exclusion is what gives the tests power.
    others <- setdiff(prep$complete, w_name)

    if (!anyNA(y)) {
      not_asked <- c(not_asked, g)
      bend_p[length(rows) + 1] <- NA_real_
      rows[[length(rows) + 1]] <- tibble::tibble(
        variable = g, test = "score", instrument = w_name,
        statistic = NA_real_, p_value = NA_real_, power = NA_real_,
        note = note_not_asked
      )
      next
    }

    link_p[[g]] <- link_test(y, pd, prep$complete)
    test <- if (is.factor(y)) {
      function(y, X, Xm) category_test(y, X, Xm)
    } else {
      score_test
    }
    if (!is.numeric(y) && !is.factor(y)) {
      res <- untestable("the score test needs a numeric column")
    } else {
      X_prop <- build_design(pd, others, spline_df = 0)
      res <- test(y, X_prop, X_mean)
      if (identical(res$note, note_separates)) {
        few <- few_gaps_test(y, pd, others, X_mean, test)
        if (!is.null(few)) {
          res <- few$res
          X_prop <- build_design(pd, few$cols, spline_df = 0)
          reduced[[g]] <- few$cols
        }
      }
      if (is.factor(y) && !is.na(res$p_value)) categories <- c(categories, g)
    }
    bend_p[length(rows) + 1] <- if (is.na(res$p_value)) {
      NA_real_
    } else {
      cov_cols <- if (is.null(reduced[[g]])) others else reduced[[g]]
      logistic_gof(y, X_prop, build_design(pd, cov_cols, spline_df = 3))
    }
    rows[[length(rows) + 1]] <- tibble::tibble(
      variable = g, test = "score", instrument = w_name,
      statistic = res$statistic, p_value = res$p_value, power = NA_real_,
      note = res$note
    )

    if (!is.na(w_name)) {
      if (!is.numeric(y)) {
        res <- untestable("the instrument test needs a numeric column")
      } else {
        X_other <- build_design(pd, others, spline_df = 3)
        res <- instrument_test(y, X_other, pd[[w_name]], alpha)
      }
      bend_p[length(rows) + 1] <- NA_real_
      rows[[length(rows) + 1]] <- tibble::tibble(
        variable = g, test = "instrument", instrument = w_name,
        statistic = res$statistic, p_value = res$p_value,
        power = res$power %||% NA_real_, note = res$note
      )
    }
  }
  tests <- do.call(rbind, rows)
  tests$p_adjusted <- NA_real_
  ok <- !is.na(tests$p_value)
  tests$p_adjusted[ok] <- stats::p.adjust(tests$p_value[ok], method = "holm")
  reject <- !is.na(tests$p_adjusted) & tests$p_adjusted < alpha
  is_score <- tests$test == "score"
  is_inst <- tests$test == "instrument"
  # Only an instrument test gives confident evidence of MNAR. On data from
  # outside the package, the score test alone rejected about as often under
  # MAR as under MNAR, so a score-test rejection on its own is a sign to
  # follow up with an instrument, not an answer.
  confirmed <- reject & is_inst
  confirmed_vars <- unique(tests$variable[confirmed])
  # An instrument test that found nothing, with enough data to have found
  # MNAR of size `mnar_effect`, rules MNAR out for its column.
  powered <- !is.na(tests$power) & tests$power >= enough_power
  rules_out <- is_inst & ok & !reject & powered
  # Why a score-test rejection is not an answer:
  # * bends: whether values are missing bends with the fully recorded
  #   columns, so MAR with a bend looks the same as MNAR;
  # * disagree: the instrument test rules MNAR out, so the tests disagree;
  # * unconfirmed: nothing else backs it up.
  open_score <- reject & is_score & !tests$variable %in% confirmed_vars
  bends <- open_score & !is.na(bend_p) & bend_p < alpha
  disagree <- open_score & !bends & tests$variable %in% tests$variable[rules_out]
  unconfirmed <- open_score & !bends & !disagree
  rules_out <- rules_out & !tests$variable %in% tests$variable[disagree]
  # An instrument that rules MNAR out also settles a bend.
  ruled_out_cols <- unique(tests$variable[rules_out])
  ambiguous <- (bends & !tests$variable %in% ruled_out_cols) |
    disagree | unconfirmed

  tests$conclusion <- ifelse(
    tests$variable %in% not_asked, "Not asked",
    ifelse(is.na(tests$p_adjusted), "Not testable",
      ifelse(open_score, "MNAR or MAR",
        ifelse(reject, "Evidence of MNAR",
          ifelse(rules_out, "MNAR ruled out", "No evidence of MNAR")
        )
      )
    )
  )
  tests$note[bends] <- paste0(
    note_bends, " (p ",
    ifelse(bend_p[bends] < 0.001, "< 0.001",
      paste("=", signif(bend_p[bends], 2))
    ),
    "), which looks like MNAR to the score test; an instrument can tell ",
    "them apart"
  )
  tests$note[disagree] <- note_disagree
  tests$note[unconfirmed] <- note_unconfirmed
  low_power <- is_inst & ok & !reject & !powered
  tests$note[low_power] <- paste0(
    note_low_power, " (power ",
    round(100 * tests$power[low_power]), "%, needs ",
    100 * enough_power, "%)"
  )
  tests <- tests[, c(
    "variable", "test", "instrument", "statistic", "p_value",
    "p_adjusted", "power", "conclusion", "note"
  )]

  clear <- confirmed
  driven_by <- unique(tests$variable[if (any(clear)) clear else ambiguous])
  result <- if (any(clear)) {
    "evidence_of_mnar"
  } else if (all(setdiff(prep$gappy, not_asked) %in% ruled_out_cols)) {
    "mnar_ruled_out"
  } else if (length(driven_by)) {
    "mnar_or_mar"
  } else if (!any(ok)) {
    "not_testable"
  } else {
    "no_evidence_of_mnar"
  }

  list(
    overall = tibble::tibble(
      result = result,
      driven_by = if (length(driven_by)) {
        paste(driven_by, collapse = ", ")
      } else {
        NA_character_
      }
    ),
    tests = tests,
    link = tibble::tibble(
      variable = names(link_p),
      p_value = unname(link_p),
      p_adjusted = stats::p.adjust(unname(link_p), method = "holm")
    ),
    candidates = find_candidates(prep, setdiff(prep$gappy, not_asked), instrument),
    skips = gaps$skips,
    assumptions = assumption_lines(
      skips = gaps$skips, recoded = prep$recoded, categories = categories,
      reduced = reduced
    ),
    alpha = alpha,
    instrument = instrument
  )
}
