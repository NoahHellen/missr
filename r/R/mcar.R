#' Little's missing completely at random (MCAR) test
#'
#' @description
#' `r lifecycle::badge("stable")`
#' `mcar()` performs Little's test of whether missing data are missing
#' completely at random (MCAR). It prints one verdict:
#'
#' * "Evidence the data are not MCAR": the recorded values differ between
#'   rows with and without missing values.
#' * "No evidence against MCAR". This does not prove MCAR.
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
#' @param alpha Significance level, default `0.05`.
#' @param verbose If `TRUE`, print the statistics as well as the verdict.
#'   Only affects printing: the returned object always holds every number.
#' @param debug A logical value used only for unit testing.
#'
#' @return An object of class `missr_mcar`, a list with:
#' \item{verdict}{The verdict.}
#' \item{statistic}{The d^2 statistic}
#' \item{degrees_freedom}{Degrees of freedom of chi-squared distribution}
#' \item{p_value}{P-value of the test}
#' \item{missing_patterns}{Number of missing patterns}
#' \item{alpha, verbose}{The arguments used.}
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
mcar <- function(data, alpha = 0.05, verbose = FALSE, debug = FALSE) {
  # Input checks
  if (!is.data.frame(data)) {
    stop("Expected a data.frame object.", call. = FALSE)
  }
  if (!anyNA(data)) {
    stop("There is no missing data in this dataset.", call. = FALSE)
  }
  check_alpha(alpha)
  check_verbose(verbose)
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
  if (ncol(y) == 0 || !anyNA(y)) {
    return(new_missr_mcar(NA_real_, NA_integer_, NA_real_, NA_integer_, alpha, verbose))
  }

  # Number of variables (p)
  p <- ncol(y)
  if (debug) options(p = p)

  # Missing indicator matrix (M)
  ind <- 1 * !is.na(y)
  if (debug) options(ind = ind)

  # MLE with EM algorithm for (hat{mu}) and (hat{Sigma})
  s <- norm::prelim.norm(data.matrix(y))
  theta <- norm::em.norm(s, showits = FALSE)
  fit <- norm::getparam.norm(s = s, theta = theta)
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

  new_missr_mcar(d2, df, p_val, total_miss, alpha, verbose)
}

new_missr_mcar <- function(d2, df, p_val, total_miss, alpha, verbose) {
  structure(
    list(
      verdict = mcar_verdict(p_val, alpha),
      statistic = d2,
      degrees_freedom = df,
      p_value = p_val,
      missing_patterns = total_miss,
      alpha = alpha,
      verbose = verbose
    ),
    class = "missr_mcar"
  )
}
