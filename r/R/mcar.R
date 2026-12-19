#' Little's missing completely at random (MCAR) test
#'
#' @description
#' `r lifecycle::badge("stable")`
#' `mcar()` performs Little's test of whether missing data are missing
#' completely at random (MCAR). It prints one verdict:
#'
#' * "Not MCAR": the recorded values differ between rows with and without
#'   missing values.
#' * "Not enough data to tell": no difference found, but the test had less
#'   than an 80% chance of finding a difference of half a standard deviation.
#' * "The gaps look random (MCAR), but this isn't certain": no difference
#'   found with enough data. Little's test only compares averages, so it
#'   misses values going missing at both extremes; [missr()] with an
#'   instrument can check for that.
#'
#' Set `verbose = TRUE` to also see the statistics. The null hypothesis is
#' that the data are MCAR.
#'
#' @details
#' This function reproduces the d^2 statistic in equation (5) from \[1\].
#' Columns with only one recorded value are left out (with a warning): they
#' cannot show a difference in means and would make the covariance matrix
#' singular. If the statistic still cannot be computed, the p-value is `NA`.
#' This statistic is used to test for MCAR. Comments reference variables
#' from `vignette("background")` (in brackets) to improve readability and
#' traceability.
#'
#' @param data A data frame.
#' @param alpha Significance level, default `0.01`. missr only gives a
#'   confident answer when a test passes this level.
#' @param verbose If `TRUE`, print the statistics as well as the verdict.
#'   Only affects printing: the returned object always holds every number.
#' @param debug A logical value used only for unit testing.
#'
#' @return An object of class `missr_mcar`, a list with:
#' \item{verdict}{The verdict.}
#' \item{statistic}{The d^2 statistic}
#' \item{degrees_freedom}{Degrees of freedom of chi-squared distribution}
#' \item{p_value}{P-value of the test}
#' \item{power}{The test's chance of detecting a medium difference (half a
#'   standard deviation) between rows with and without gaps. Below 0.8,
#'   there is not enough data to call the gaps random.}
#' \item{missing_patterns}{Number of missing patterns}
#' \item{alpha, verbose}{The arguments used.}
#' \item{left_out}{Columns left out of the test because some of their gaps
#'   are questions not asked (see "Before testing" in [mar()]). Empty for most
#'   data.}
#' \item{assumptions}{What missr assumed about the data, as lines of text,
#'   printed with the result. Empty for most data.}
#'
#' @note Code is adapted from `mcar_test()` from the naniar package
#' using base R instead of the tidyverse.
#'
#' @export
#'
#' @examples
#' mcar(pollutionlevels)
#' mcar(healthcheck, verbose = TRUE)
#'
#' @references
#' \[1\] Little RJA. A Test of Missing Completely at Random for
#' Multivariate Data with Missing Values. Journal of the
#' American Statistical Association. 1988;83(404):1198-202.
#' \doi{10.1080/01621459.1988.10478722}
mcar <- function(data, alpha = 0.01, verbose = FALSE, debug = FALSE) {
  # Input checks
  if (!is.data.frame(data)) {
    stop("Expected a data.frame object.", call. = FALSE)
  }
  if (!anyNA(data)) {
    stop("There is no missing data in this dataset.", call. = FALSE)
  }
  check_alpha(alpha)
  check_verbose(verbose)
  mcar_test(data, alpha = alpha, verbose = verbose, debug = debug)
}

# Little's test. `gaps` holds the questions not asked (see gaps.R): found
# from the data if NULL; `list()` to skip that step (for one column at a
# time, as in little_column()).
mcar_test <- function(data, alpha = 0.01, verbose = FALSE, debug = FALSE,
                      gaps = NULL) {
  if (is.null(gaps)) gaps <- inspect_gaps(data)
  # A question not asked in some rows makes its gaps follow the column that
  # decides whether it is asked, which Little's test would read as "not
  # MCAR". Its rows can't be left out for one column only, so the column is
  # left out of the test.
  left_out <- as.character(names(gaps$asked))
  data <- data[setdiff(names(data), left_out)]
  if (any(vapply(data, function(x) is.character(x) || is.factor(x), logical(1)))) {
    warning(
      "Non-numeric columns encoded as integers - verify interpretable.",
      call. = FALSE
    )
  }

  # Data matrix (D) with encoded non-numeric columns
  y <- data.frame(data.matrix(data))

  # A column with only one recorded value has zero variance, which makes
  # (hat{Sigma}) singular. Its recorded mean cannot differ between patterns,
  # so it adds nothing to (d^2): leave it out.
  constant <- vapply(y, function(v) length(unique(v[!is.na(v)])) < 2, logical(1))
  if (any(constant)) {
    warning(
      "Left out of Little's test (only one recorded value): ",
      paste0("`", names(y)[constant], "`", collapse = ", "), ".",
      call. = FALSE
    )
    y <- y[!constant]
  }
  # A column that is an exact combination of others (e.g. a total next to
  # its parts) makes (hat{Sigma}) singular too, and adds nothing to (d^2).
  # Find such columns on the fully recorded rows and leave them out.
  aliased <- aliased_columns(y)
  if (length(aliased)) {
    warning(
      "Left out of Little's test (an exact combination of other columns): ",
      paste0("`", aliased, "`", collapse = ", "), ".",
      call. = FALSE
    )
    y <- y[setdiff(names(y), aliased)]
  }
  if (ncol(y) == 0 || !anyNA(y)) {
    return(new_missr_mcar(
      NA_real_, NA_integer_, NA_real_, NA_integer_, NA_real_, alpha, verbose,
      left_out
    ))
  }

  # Number of variables (p)
  p <- ncol(y)
  if (debug) options(p = p)

  # Missing indicator matrix (M)
  ind <- 1 * !is.na(y)
  if (debug) options(ind = ind)

  # MLE with EM algorithm for (hat{mu}) and (hat{Sigma})
  s <- norm::prelim.norm(data.matrix(y))
  fit <- tryCatch(
    {
      theta <- norm::em.norm(s, showits = FALSE)
      norm::getparam.norm(s = s, theta = theta)
    },
    error = function(e) NULL
  )
  if (is.null(fit) || anyNA(fit$sigma) || anyNA(fit$mu)) {
    return(new_missr_mcar(
      NA_real_, NA_integer_, NA_real_, NA_integer_, NA_real_, alpha, verbose,
      left_out
    ))
  }
  mu <- fit$mu
  sigma <- fit$sigma
  colnames(sigma) <- rownames(sigma) <- colnames(y)

  # Missing data patterns (j) and total (J)
  miss_pattern <- apply(ind, 1, paste0, collapse = "")
  miss_pattern <- as.integer(factor(miss_pattern))
  total_miss <- length(unique(miss_pattern))
  if (debug) options(total_miss = total_miss)

  # Split data by group (S)
  grouped_y <- cbind(y, miss_pattern)
  grouped_y <- split(grouped_y, grouped_y$miss_pattern)

  # Vectors for (d^2_j) and (p_j)
  d2j <- numeric()
  pj <- numeric()

  # Compute summands of equation (5) from \[1\] separately
  for (j in seq_along(grouped_y)) {
    # Find group data (S_j) and code-equivalent of (Q_j)
    group_data <- grouped_y[[j]][, 1:p]
    complete_cols <- which(colSums(!is.na(group_data)) > 0) # (Q_j)
    pj[j] <- length(complete_cols)

    # Find (bar{D_{obs,j}} - hat{u_{obs,j}})
    group_mu <- colMeans(group_data, na.rm = TRUE) - mu
    group_mu <- group_mu[complete_cols]

    # Find (m_j)
    mj <- nrow(group_data)

    # Edge case if pattern all NA: no observed columns, so no contribution
    if (pj[j] > 0) {
      # Find (tilde{Sigma^{-1}_{obs,j}}). If it is singular (e.g. columns
      # that are exact combinations of each other) the statistic is undefined.
      inv_sigma <- tryCatch(
        solve(sigma[complete_cols, complete_cols, drop = FALSE]),
        error = function(e) NULL
      )
      d2j[j] <- if (is.null(inv_sigma)) {
        NA_real_
      } else {
        mj * as.numeric(t(group_mu) %*% inv_sigma %*% group_mu)
      }
    } else {
      d2j[j] <- 0
    }
  }

  # Statistic (d^2), degrees of freedom, and p-value
  d2 <- sum(d2j)
  df <- sum(pj) - p
  p_val <- stats::pchisq(d2, df, lower.tail = FALSE)
  power <- mcar_power(ind, df, alpha)

  new_missr_mcar(d2, df, p_val, total_miss, power, alpha, verbose, left_out)
}

# Columns that are exact linear combinations of earlier columns, judged on
# the rows where every column is recorded (centred, so a constant offset
# counts too). Uses R's default QR, like build_design(). Needs more fully
# recorded rows than columns; otherwise nothing is flagged.
aliased_columns <- function(y) {
  cc <- as.matrix(y[stats::complete.cases(y), , drop = FALSE])
  if (nrow(cc) <= ncol(cc) + 1) {
    return(character(0))
  }
  cc <- sweep(cc, 2, colMeans(cc))
  q <- qr(cc)
  keep <- sort(q$pivot[seq_len(q$rank)])
  colnames(cc)[-keep]
}

# Effect size Little's test must be able to detect before missr calls the
# gaps random: rows with and without gaps differ by half a standard
# deviation (a "medium" difference) in one recorded column.
mcar_effect <- 0.5

# Little's test's chance of detecting a difference of size `mcar_effect`.
# With m rows that have gaps out of n, a shift of d standard deviations in
# one column adds about d^2 * m * (n - m) / n to the statistic, which is then
# noncentral chi-squared with the test's degrees of freedom.
# ind: 1 where a value is recorded, 0 where missing.
mcar_power <- function(ind, df, alpha) {
  if (is.na(df) || df < 1) {
    return(NA_real_)
  }
  any_recorded <- rowSums(ind) > 0
  n <- sum(any_recorded)
  m <- sum(any_recorded & rowSums(ind) < ncol(ind))
  ncp <- mcar_effect^2 * m * (n - m) / n
  stats::pchisq(stats::qchisq(1 - alpha, df), df, ncp = ncp, lower.tail = FALSE)
}

new_missr_mcar <- function(d2, df, p_val, total_miss, power, alpha, verbose,
                           left_out = character(0)) {
  structure(
    list(
      verdict = mcar_verdict(p_val, power, alpha),
      statistic = d2,
      degrees_freedom = df,
      p_value = p_val,
      power = power,
      missing_patterns = total_miss,
      alpha = alpha,
      verbose = verbose,
      left_out = left_out,
      assumptions = assumption_lines(left_out = left_out)
    ),
    class = "missr_mcar"
  )
}
