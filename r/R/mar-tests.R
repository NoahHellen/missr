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
  list(
    data = data,
    gappy = names(data)[has_na],
    complete = names(data)[!has_na]
  )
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
  # at 0 or 1. Treat that as separation too.
  separated <- any(pi_hat < 1e-8 | pi_hat > 1 - 1e-8)
  if (!fit_p$converged || separated ||
    any(!is.finite(fit_p$coefficients[!is.na(fit_p$coefficients)]))) {
    return(untestable(
      "the fully recorded columns separate missing from recorded rows (almost) perfectly"
    ))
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

untestable <- function(reason) {
  list(statistic = NA_real_, p_value = NA_real_, note = reason)
}

# Instrument test --------------------------------------------------------------

# Under MAR, once the other fully recorded columns are accounted for, the
# instrument w should not help predict whether y is missing: w is linked to
# missingness only through y, and y's influence is ruled out by MAR. Under
# MNAR, w carries information about the missing y values and so predicts
# missingness. We compare logistic models with and without w by a
# likelihood ratio test.
instrument_test <- function(y, X_other, w) {
  d <- as.numeric(!is.na(y))
  obs <- d == 1
  if (sum(!obs) < 5) {
    return(c(untestable("fewer than 5 missing values"), strength = NA_real_))
  }
  strength <- suppressWarnings(stats::cor(w[obs], y[obs]))
  fit0 <- suppressWarnings(
    stats::glm.fit(X_other, d, family = stats::binomial())
  )
  X1 <- cbind(X_other, w = as.numeric(scale(w)))
  fit1 <- suppressWarnings(stats::glm.fit(X1, d, family = stats::binomial()))
  df <- fit1$rank - fit0$rank
  if (df < 1) {
    return(c(
      untestable("the instrument is already explained by the other columns"),
      strength = strength
    ))
  }
  lr <- max(fit0$deviance - fit1$deviance, 0)
  note <- NA_character_
  if (is.na(strength) || abs(strength) < 0.3) {
    note <- "Weak instrument (|r| < 0.3): low power to detect MNAR"
  }
  list(
    statistic = lr,
    p_value = stats::pchisq(lr, df = df, lower.tail = FALSE),
    note = note,
    strength = strength
  )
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

run_mar_tests <- function(data, instrument = NULL, alpha = 0.05) {
  check_input(data)
  check_alpha(alpha)
  prep <- prepare_data(data)
  instrument <- check_instrument(instrument, prep)

  # Outcome mean model: flexible (splines), so curves are not mistaken for
  # MNAR. Missingness model: linear logistic, as in Wang, Lu & Liu (2023).
  X_mean <- build_design(prep$data, prep$complete, spline_df = 3)
  rows <- list()
  bend_p <- numeric(0) # goodness-of-fit p-value per test row (NA if none)
  for (g in prep$gappy) {
    y <- prep$data[[g]]
    if (is.factor(y) && nlevels(droplevels(y)) == 2) {
      y <- as.numeric(droplevels(y)) - 1
    }
    w_name <- if (g %in% names(instrument)) instrument[[g]] else NA_character_
    # An instrument is assumed not to affect missingness, so it is left out
    # of the missingness model. This exclusion is what gives the tests power.
    others <- setdiff(prep$complete, w_name)

    if (!is.numeric(y)) {
      res <- untestable("the score test needs a numeric column")
    } else {
      X_prop <- build_design(prep$data, others, spline_df = 0)
      res <- score_test(y, X_prop, X_mean)
    }
    bend_p[length(rows) + 1] <- if (is.na(res$p_value)) {
      NA_real_
    } else {
      logistic_gof(y, X_prop, build_design(prep$data, others, spline_df = 3))
    }
    rows[[length(rows) + 1]] <- tibble::tibble(
      variable = g, test = "score", instrument = w_name,
      statistic = res$statistic, p_value = res$p_value, note = res$note
    )

    if (!is.na(w_name)) {
      if (!is.numeric(y)) {
        res <- untestable("the instrument test needs a numeric column")
      } else {
        X_other <- build_design(prep$data, others, spline_df = 3)
        res <- instrument_test(y, X_other, prep$data[[w_name]])
      }
      bend_p[length(rows) + 1] <- NA_real_
      rows[[length(rows) + 1]] <- tibble::tibble(
        variable = g, test = "instrument", instrument = w_name,
        statistic = res$statistic, p_value = res$p_value, note = res$note
      )
    }
  }
  tests <- do.call(rbind, rows)
  tests$p_adjusted <- NA_real_
  ok <- !is.na(tests$p_value)
  tests$p_adjusted[ok] <- stats::p.adjust(tests$p_value[ok], method = "holm")
  reject <- !is.na(tests$p_adjusted) & tests$p_adjusted < alpha
  # A score-test rejection is ambiguous when missingness bends with the
  # fully recorded columns: MAR with a bend looks the same as MNAR.
  ambiguous <- reject & tests$test == "score" & !is.na(bend_p) & bend_p < alpha
  tests$conclusion <- ifelse(
    is.na(tests$p_adjusted), "Not testable",
    ifelse(ambiguous, "MNAR or MAR",
      ifelse(reject, "Evidence of MNAR", "No evidence of MNAR")
    )
  )
  tests$note[ambiguous] <- paste0(
    "whether values are missing bends with the fully recorded columns (p ",
    ifelse(bend_p[ambiguous] < 0.001, "< 0.001",
      paste("=", signif(bend_p[ambiguous], 2))
    ),
    "), which looks like MNAR to the score test; an instrument can tell ",
    "them apart"
  )
  tests <- tests[, c(
    "variable", "test", "instrument", "statistic", "p_value",
    "p_adjusted", "conclusion", "note"
  )]

  clear <- reject & !ambiguous
  # A column with clear evidence from any test counts as MNAR.
  driven_by <- unique(tests$variable[if (any(clear)) clear else ambiguous])
  result <- if (any(clear)) {
    "evidence_of_mnar"
  } else if (any(ambiguous)) {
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
    candidates = find_candidates(prep, prep$gappy, instrument),
    alpha = alpha,
    instrument = instrument
  )
}
