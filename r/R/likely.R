# Most likely mechanism: a classifier learned from datasets with known
# mechanisms. Internal: used by missr().
#
# For each column with gaps we compute 18 statistics (features) that carry
# information about how its values went missing, and a multinomial logistic
# model, fitted on 4,500 datasets built from 32 real datasets with values
# removed under known rules (see data-raw/mechanism_model/), turns them into
# probabilities of MCAR, MAR and MNAR. The features:
#
# * Little's test (Little 1988) on the column and the fully recorded
#   columns, and the link check (does missingness follow any fully recorded
#   column?): evidence against MCAR.
# * The score test (Wang, Lu & Liu 2023) and the bend check.
# * Index sufficiency. If a column's gaps depend only on its own values
#   (self-masking, so every recorded column is a "shadow variable" in the
#   sense of Miao & Tchetgen Tchetgen 2016), then whether a value is missing
#   depends on the recorded columns only through the column's predicted
#   value E[y | x]. Under MAR it depends on whichever columns drive it. We
#   compare a logistic model of missingness on the predicted value with one
#   on all recorded columns, and measure how aligned the two models'
#   coefficients are.
# * Steepness: under self-masking, missingness can only change with the
#   predicted value as fast as the noise around that prediction allows. A
#   sharper step (e.g. everyone under some age) points to MAR.
# * The cross check (Mohan & Pearl 2014): with two or more columns with
#   gaps, MAR with fully recorded drivers implies that whether y is missing
#   is unrelated to the other gappy columns' values once the recorded
#   columns are known. Self-masking breaks this when those values carry
#   information about y.
#
# None of this proves MAR or MNAR: from the data alone they can't be told
# apart for certain (Molenberghs et al. 2008). The model learns which
# patterns usually go with which mechanism in real data.

# -log10(p), capped, so a feature is on a usable scale.
neg_log_p <- function(p, cap = 30) {
  if (is.null(p) || length(p) != 1 || is.na(p)) {
    return(NA_real_)
  }
  min(cap, -log10(max(p, 1e-300)))
}

# Little's test on one column with gaps and the fully recorded numeric
# columns: does the column's missingness shift their averages? Other
# columns' gaps are left out so they can't decide this column's answer.
little_column <- function(y, prep) {
  num <- prep$complete[vapply(prep$data[prep$complete], is.numeric, logical(1))]
  if (!length(num)) {
    return(NA_real_)
  }
  d <- data.frame(prep$data[num], .y = y)
  tryCatch(
    suppressWarnings(mcar(d))$p_value,
    error = function(e) NA_real_
  )
}

logit_fit <- function(X, d) {
  fit <- suppressWarnings(stats::glm.fit(X, d, family = stats::binomial()))
  list(deviance = fit$deviance, rank = fit$rank, fit = fit)
}

# p-value of a likelihood ratio test of `small` inside `big`.
lr_test_p <- function(small, big) {
  df <- big$rank - small$rank
  if (df < 1) {
    return(NA_real_)
  }
  stats::pchisq(max(small$deviance - big$deviance, 0), df, lower.tail = FALSE)
}

mechanism_feature_names <- c(
  "log_n", "frac", "n_cov", "n_gappy", "little", "link", "lin_all",
  "pseudo_r2", "bend", "r2", "score", "idx_share", "idx_beyond", "idx_p",
  "cosine", "cross", "steep", "steep_max"
)

# Features of one column with gaps. y numeric with NA where missing.
column_features <- function(y, g, prep, X_lin, X_spl) {
  d <- as.numeric(is.na(y)) # 1 = missing
  obs <- d == 0
  n <- length(y)
  f <- stats::setNames(
    as.list(rep(NA_real_, length(mechanism_feature_names))),
    mechanism_feature_names
  )
  f$log_n <- log(n)
  f$frac <- mean(d)
  f$n_cov <- ncol(X_lin) - 1
  f$n_gappy <- length(prep$gappy)
  f$little <- neg_log_p(little_column(y, prep))
  f$link <- neg_log_p(link_test(y, prep$data, prep$complete))
  if (ncol(X_lin) < 2 || sum(!obs) < 5 || sum(obs) <= ncol(X_spl) + 5 ||
    stats::sd(y[obs]) == 0) {
    return(unlist(f))
  }
  y_obs <- y[obs]

  # Missingness on the recorded columns.
  null <- logit_fit(matrix(1, n, 1), d)
  lin <- logit_fit(X_lin, d)
  spl <- logit_fit(X_spl, d)
  f$lin_all <- neg_log_p(lr_test_p(null, lin))
  f$pseudo_r2 <- 1 - spl$deviance / null$deviance
  f$bend <- neg_log_p(lr_test_p(lin, spl))

  # How well the recorded columns predict y (adjusted R^2).
  fm <- stats::lm.fit(X_spl[obs, , drop = FALSE], y_obs)
  theta <- fm$coefficients
  theta[is.na(theta)] <- 0
  mu <- drop(X_spl %*% theta)
  rss <- sum((y_obs - mu[obs])^2)
  tss <- sum((y_obs - mean(y_obs))^2)
  f$r2 <- max(0, 1 - (rss / (sum(obs) - fm$rank)) / (tss / (sum(obs) - 1)))

  # The shape features below only mean something when missingness is
  # related to the recorded columns at all.
  related <- isTRUE(f$lin_all > -log10(0.05)) ||
    isTRUE(lr_test_p(null, spl) < 0.05)

  # Index sufficiency: missingness on a cubic in the predicted value.
  mu_sd <- stats::sd(mu)
  if (related && is.finite(mu_sd) && mu_sd > 0) {
    m <- (mu - mean(mu)) / mu_sd
    idx <- logit_fit(cbind(1, m, m^2, m^3), d)
    both <- logit_fit(cbind(X_spl, m, m^2, m^3), d)
    gain <- null$deviance - spl$deviance
    if (gain > 0) {
      f$idx_share <- min(1, max(0, null$deviance - idx$deviance) / gain)
    }
    f$idx_beyond <- neg_log_p(lr_test_p(idx, both))
    f$idx_p <- neg_log_p(lr_test_p(null, idx))

    # Steepness. Under self-masking, P(missing | x) = E[pi(y) | x] is the
    # selection curve smoothed by the noise of y around its prediction. With
    # normal noise and probit selection it is probit-linear in the
    # predicted value with slope b s / sqrt(1 + b^2 s^2) < 1 per residual
    # SD; a step in y becomes a slope of 1. Missingness that changes faster
    # than that with the predicted value points to MAR. Slopes are on the
    # probit scale per residual SD, over the middle 90% of rows, capped
    # at 10.
    sigma <- sqrt(rss / (sum(obs) - fm$rank))
    if (is.finite(sigma) && sigma > 0) {
      mr <- (mu - mean(mu)) / sigma
      probit <- function(X) {
        fit <- suppressWarnings(
          stats::glm.fit(X, d, family = stats::binomial("probit"))
        )
        cf <- fit$coefficients
        cf[is.na(cf)] <- 0
        cf
      }
      f$steep <- min(10, abs(probit(cbind(1, mr))[2]))
      cub <- probit(cbind(1, mr, mr^2, mr^3))
      grid <- stats::quantile(mr, seq(0.05, 0.95, by = 0.05), names = FALSE)
      slope <- cub[2] + 2 * cub[3] * grid + 3 * cub[4] * grid^2
      f$steep_max <- min(10, max(abs(slope)))
    }
  }

  # Alignment of missingness and outcome coefficients (standardised).
  Xs <- X_lin
  Xs[, -1] <- scale(Xs[, -1])
  a <- suppressWarnings(
    stats::glm.fit(Xs, d, family = stats::binomial())
  )$coefficients[-1]
  b <- stats::lm.fit(Xs[obs, , drop = FALSE], y_obs)$coefficients[-1]
  ok <- !is.na(a) & !is.na(b)
  if (related && sum(ok) >= 2 && sum(a[ok]^2) > 0 && sum(b[ok]^2) > 0) {
    f$cosine <- abs(sum(a[ok] * b[ok])) / sqrt(sum(a[ok]^2) * sum(b[ok]^2))
  }

  st <- score_test(y, X_lin, X_spl)
  f$score <- abs(st$statistic)

  # Cross check against the other columns with gaps.
  cross_p <- numeric(0)
  for (z in setdiff(prep$gappy, g)) {
    zz <- prep$data[[z]]
    if (!is.numeric(zz)) next
    oz <- !is.na(zz)
    if (sum(oz) < 30 || sum(d[oz]) < 5 || sum(1 - d[oz]) < 5 ||
      stats::sd(zz[oz]) == 0) {
      next
    }
    zs <- (zz[oz] - mean(zz[oz])) / stats::sd(zz[oz])
    a0 <- logit_fit(X_spl[oz, , drop = FALSE], d[oz])
    a1 <- logit_fit(cbind(X_spl[oz, , drop = FALSE], zs, zs^2), d[oz])
    cross_p <- c(cross_p, lr_test_p(a0, a1))
  }
  cross_p <- cross_p[!is.na(cross_p)]
  if (length(cross_p)) {
    f$cross <- neg_log_p(min(1, min(cross_p) * length(cross_p)))
  }
  unlist(f)
}

# One row of features per column with gaps that can be classified (numeric
# or two-level factor). Returns a matrix with row names = column names.
mechanism_features <- function(data) {
  prep <- prepare_data(data)
  X_lin <- build_design(prep$data, prep$complete, spline_df = 0)
  X_spl <- build_design(prep$data, prep$complete, spline_df = 3)
  rows <- list()
  for (g in prep$gappy) {
    y <- prep$data[[g]]
    if (is.factor(y)) {
      if (nlevels(droplevels(y)) != 2) next
      y <- as.numeric(droplevels(y)) - 1
    }
    if (!is.numeric(y)) next
    rows[[g]] <- column_features(y, g, prep, X_lin, X_spl)
  }
  if (!length(rows)) {
    return(matrix(
      numeric(0),
      nrow = 0, ncol = length(mechanism_feature_names),
      dimnames = list(NULL, mechanism_feature_names)
    ))
  }
  do.call(rbind, rows)
}

# The model's inputs: the features with missing values filled in, plus
# indicators and interactions. Must match data-raw/mechanism_model/.
model_inputs <- function(f) {
  f <- as.data.frame(f)
  x <- f
  x$has_idx <- as.numeric(!is.na(f$idx_share))
  x$has_cos <- as.numeric(!is.na(f$cosine))
  x$has_cross <- as.numeric(!is.na(f$cross))
  x$has_steep <- as.numeric(!is.na(f$steep))
  x[mechanism_feature_names] <- lapply(x[mechanism_feature_names], function(v) {
    v[is.na(v)] <- 0
    v
  })
  s <- x$lin_all / 30
  x$sig <- pmax(x$little, x$link, x$lin_all)
  x$sig_low <- pmin(x$sig, 3)
  x$sig_high <- pmax(x$sig - 3, 0)
  x$idx_share_s <- x$idx_share * s
  x$idx_beyond_s <- x$idx_beyond / (1 + x$lin_all)
  x$cos_s <- x$cosine * s
  x$idxp_ratio <- x$idx_p / (1 + x$lin_all)
  x$r2_idx <- x$r2 * x$idx_share
  x$r2_s <- x$r2 * s
  x$score_r2 <- x$score * x$r2
  x$steep_excess <- pmax(x$steep_max - 1, 0)
  as.matrix(x)
}

# Probabilities of MCAR, MAR and MNAR per row of features.
predict_mechanism <- function(f, model = mechanism_model) {
  x <- model_inputs(f)[, model$inputs, drop = FALSE]
  z <- sweep(sweep(x, 2, model$center), 2, model$scale, "/")
  eta <- cbind(0, cbind(1, z) %*% t(model$coef))
  p <- exp(eta - apply(eta, 1, max))
  p <- p / rowSums(p)
  dimnames(p) <- list(rownames(f), c("MCAR", "MAR", "MNAR"))
  p
}

# The learned model's view of every column with gaps, adjusted by what the
# formal tests found, and one mechanism for the data frame. Returns NULL if
# no column can be classified.
#
# Formal evidence overrides the model for its column: an instrument test
# that finds MNAR makes the column MNAR; one that rules MNAR out sets its
# MNAR probability to zero; gaps that follow a recorded column (link check)
# set the MCAR probability to zero.
#
# The data frame gets the "worst" mechanism among its columns, as in Rubin's
# definitions: MNAR if any column is most likely MNAR, otherwise MAR if any
# is MAR, otherwise MCAR. `probability` is that of the column deciding it
# (the highest for MNAR or MAR, the lowest for MCAR).
likely_mechanism <- function(data, mcar_res, mar_res, alpha) {
  f <- tryCatch(
    suppressWarnings(mechanism_features(data)),
    error = function(e) NULL
  )
  if (is.null(f) || !nrow(f)) {
    return(NULL)
  }
  p <- predict_mechanism(f)
  tests <- mar_res$tests
  renorm <- function(row) {
    if (sum(row) <= 0) row[] <- c(0, 0.5, 0.5)
    row / sum(row)
  }
  for (v in rownames(p)) {
    inst <- tests$conclusion[tests$variable == v & tests$test == "instrument"]
    if (length(inst) && inst == "Evidence of MNAR") {
      p[v, ] <- c(0, 0, 1)
    } else if (length(inst) && inst == "MNAR ruled out") {
      p[v, "MNAR"] <- 0
    }
    link_p <- mar_res$link$p_adjusted[mar_res$link$variable == v]
    if (length(link_p) && !is.na(link_p) && link_p < alpha) {
      p[v, "MCAR"] <- 0
    }
    p[v, ] <- renorm(p[v, ])
  }
  likely <- colnames(p)[max.col(p, ties.method = "first")]
  # Little's test found the data are not MCAR: at least one column is not.
  little_rejects <- !is.na(mcar_res$p_value) && mcar_res$p_value < alpha
  if (little_rejects && all(likely == "MCAR")) {
    v <- which.min(p[, "MCAR"])
    p[v, "MCAR"] <- 0
    p[v, ] <- renorm(p[v, ])
    likely[v] <- colnames(p)[which.max(p[v, ])]
  }

  prep <- prepare_data(data)
  reason <- vapply(seq_along(likely), function(i) {
    tryCatch(
      suppressWarnings(column_reason(rownames(p)[i], likely[i], prep)),
      error = function(e) NA_character_
    )
  }, character(1))
  columns <- tibble::tibble(
    variable = rownames(p),
    likely = likely,
    MCAR = unname(p[, "MCAR"]),
    MAR = unname(p[, "MAR"]),
    MNAR = unname(p[, "MNAR"]),
    reason = reason
  )
  mechanism <- if (any(likely == "MNAR")) {
    "MNAR"
  } else if (any(likely == "MAR")) {
    "MAR"
  } else {
    "MCAR"
  }
  deciding <- likely == mechanism
  probability <- if (mechanism == "MCAR") {
    min(p[, "MCAR"])
  } else {
    max(p[deciding, mechanism])
  }
  list(
    mechanism = mechanism,
    probability = probability,
    driven_by = rownames(p)[deciding],
    columns = columns
  )
}

empty_columns <- function() {
  tibble::tibble(
    variable = character(), likely = character(), MCAR = numeric(),
    MAR = numeric(), MNAR = numeric(), reason = character()
  )
}

# A number for a sentence: 3 significant digits, thousands separated.
fmt_value <- function(x) {
  v <- signif(x, 3)
  if (v == round(v) && abs(v) < 1e15) {
    return(formatC(v, format = "f", digits = 0, big.mark = ","))
  }
  as.character(v)
}

# The fully recorded column that best predicts where `g` is missing, by a
# likelihood ratio test of missingness on that column alone. NULL if none.
strongest_driver <- function(miss, prep) {
  d <- as.numeric(miss)
  null <- logit_fit(matrix(1, length(d), 1), d)
  best <- NULL
  best_p <- Inf
  for (col in prep$complete) {
    X <- build_design(prep$data, col, spline_df = 0)
    if (ncol(X) < 2) next
    p <- lr_test_p(null, logit_fit(X, d))
    if (!is.na(p) && p < best_p) {
      best <- col
      best_p <- p
    }
  }
  best
}

# One sentence on why the model sees column `g` as `likely`, in terms of the
# data: which recorded column its gaps follow (MAR), or whether the missing
# values would be high or low going by the other columns (MNAR). It
# describes the pattern the model saw; what the pattern means is for the
# user to judge.
column_reason <- function(g, likely, prep) {
  y <- prep$data[[g]]
  miss <- is.na(y)
  gb <- paste0("`", g, "`")
  if (likely == "MCAR") {
    return(paste0(
      "Rows where ", gb, " is missing look much like the rest, so its gaps ",
      "look random."
    ))
  }
  if (likely == "MAR") {
    drv <- strongest_driver(miss, prep)
    if (is.null(drv)) {
      return(paste0("The gaps in ", gb, " follow the recorded columns."))
    }
    x <- prep$data[[drv]]
    db <- paste0("`", drv, "`")
    if (is.factor(x)) {
      x <- droplevels(x)
      rates <- vapply(levels(x), function(l) mean(miss[x == l]), numeric(1))
      top <- levels(x)[which.max(rates)]
      rest <- mean(miss[x != top])
      return(paste0(
        gb, " is missing more often when ", db, " is \"", top, "\" (",
        fmt_pct(max(rates)), " of those rows, against ", fmt_pct(rest),
        " of the rest)."
      ))
    }
    m1 <- mean(x[miss])
    m0 <- mean(x[!miss])
    if (abs(m1 - m0) < 0.1 * stats::sd(x)) {
      return(paste0(
        "The gaps in ", gb, " follow ", db, ", mostly at its highest or ",
        "lowest values or in its middle."
      ))
    }
    return(paste0(
      gb, " is missing more often where ", db, " is ",
      if (m1 > m0) "higher" else "lower", " (", db, " averages ",
      fmt_value(m1), " where ", gb, " is missing, against ", fmt_value(m0),
      " where it was recorded)."
    ))
  }
  # MNAR: going by the other columns, would the missing values be high or
  # low?
  vague <- paste0("Whether ", gb, " is missing seems to depend on its own values.")
  if (!is.numeric(y)) {
    return(vague)
  }
  X <- build_design(prep$data, prep$complete, spline_df = 0)
  obs <- !miss
  if (ncol(X) < 2 || sum(obs) <= ncol(X) + 1) {
    return(vague)
  }
  fm <- stats::lm.fit(X[obs, , drop = FALSE], y[obs])
  theta <- fm$coefficients
  theta[is.na(theta)] <- 0
  mu <- drop(X %*% theta)
  r2 <- 1 - sum((y[obs] - mu[obs])^2) / sum((y[obs] - mean(y[obs]))^2)
  if (!is.finite(r2) || r2 < 0.05) {
    return(paste(
      vague, "The other columns predict it too loosely to say whether high",
      "or low values go missing."
    ))
  }
  m1 <- mean(mu[miss])
  m0 <- mean(y[obs])
  if (abs(m1 - m0) < 0.1 * stats::sd(y[obs])) {
    return(paste(
      vague, "Going by the other columns, the missing values would average",
      "about the same as the recorded ones, so the highest and lowest values",
      "may be the ones going missing."
    ))
  }
  paste0(
    "Going by the other columns, the missing values of ", gb, " would be ",
    if (m1 < m0) "lower" else "higher", " than the recorded ones (about ",
    fmt_value(m1), " on average, against ", fmt_value(m0), "), so ",
    if (m1 < m0) "low" else "high", " values seem to be the ones going missing."
  )
}

likely_verdict <- function(likely) {
  prob <- likely$probability
  lead <- if (prob >= 0.8) {
    "Most likely"
  } else if (prob >= 0.6) {
    "Probably"
  } else {
    "Leaning towards"
  }
  cols <- backtick(likely$driven_by)
  head <- switch(likely$mechanism,
    MCAR = paste0(
      lead, " MCAR (estimated probability ", fmt_pct(prob), "): the gaps ",
      "look random."
    ),
    MAR = paste0(
      lead, " MAR (estimated probability ", fmt_pct(prob), "): whether a ",
      "value of ", cols, " is missing seems to depend on values that were ",
      "recorded, not on the missing values."
    ),
    MNAR = paste0(
      lead, " MNAR in ", cols, " (estimated probability ", fmt_pct(prob),
      "): whether a value is missing seems to depend on the missing value ",
      "itself."
    )
  )
  # Why, in terms of the data, for the columns deciding a MAR or MNAR answer.
  why <- NULL
  if (likely$mechanism != "MCAR") {
    rows <- likely$columns[likely$columns$variable %in% likely$driven_by, ]
    why <- rows$reason[!is.na(rows$reason)]
  }
  # The runner-up, when it is close.
  runner <- NULL
  if (prob < 0.6) {
    row <- likely$columns[likely$columns$variable == likely$driven_by[1], ]
    others <- setdiff(c("MCAR", "MAR", "MNAR"), likely$mechanism)
    vals <- vapply(others, function(m) row[[m]], numeric(1))
    best <- others[which.max(vals)]
    runner <- paste0(best, " is also possible (", fmt_pct(max(vals)), ").")
  }
  paste(c(
    head, why, runner,
    paste(
      "This is a best guess learned from thousands of datasets with known",
      "mechanisms, not a proof: the data alone can't settle it."
    )
  ), collapse = " ")
}

# "`y`: MNAR 87% (MAR 10%, MCAR 3%)", one line per column.
step_summary_model <- function(columns) {
  if (is.null(columns) || !nrow(columns)) {
    return(character(0))
  }
  vapply(seq_len(nrow(columns)), function(i) {
    row <- columns[i, ]
    probs <- c(MCAR = row$MCAR, MAR = row$MAR, MNAR = row$MNAR)
    others <- names(sort(probs[names(probs) != row$likely], decreasing = TRUE))
    paste0(
      "`", row$variable, "`: ", row$likely, " ", fmt_pct(probs[[row$likely]]),
      " (", paste(others, fmt_pct(probs[others]), collapse = ", "), ")"
    )
  }, character(1))
}
