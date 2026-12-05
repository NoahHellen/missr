# Checks on the score test internals (Wang, Lu & Liu 2023, Theorem 2).

test_that("the variance formula matches the influence-function variance", {
  # The five-term variance in Theorem 2 is the variance of the score's
  # influence function. Computing that variance directly, from scratch,
  # gives an independent check that every term is coded correctly.
  set.seed(10)
  n <- 20000
  x <- stats::rnorm(n)
  y <- 1 + x + stats::rnorm(n) * exp(0.3 * x)
  y[stats::runif(n) > stats::plogis(0.5 + x)] <- NA
  X <- cbind(1, x)

  res <- missr:::score_test(y, X)

  d <- as.numeric(!is.na(y))
  ys <- (y - mean(y, na.rm = TRUE)) / stats::sd(y, na.rm = TRUE)
  pi_hat <- stats::glm.fit(X, d, family = stats::binomial())$fitted.values
  theta <- stats::lm.fit(X[d == 1, ], ys[d == 1])$coefficients
  mu <- drop(X %*% theta)
  y0 <- ifelse(d == 1, ys, 0)
  w <- pi_hat * (1 - pi_hat)
  psi <- d * (1 - pi_hat) * y0 - (1 - d) * pi_hat * mu
  a_mat <- crossprod(X * w, X) / n
  a1 <- colSums(X * (w * mu)) / n
  b3 <- colSums(X * w) / n
  c1 <- crossprod(X * pi_hat, X) / n
  infl <- psi -
    drop(X %*% solve(a_mat, a1)) * (d - pi_hat) -
    drop(X %*% solve(c1, b3)) * d * (y0 - mu)
  z_direct <- sum(psi) / sqrt(n * mean(infl^2))

  expect_equal(res$statistic, z_direct, tolerance = 0.02)
})

test_that("the score statistic does not depend on the scale of y", {
  set.seed(11)
  n <- 500
  x <- stats::rnorm(n)
  y <- x + stats::rnorm(n)
  y[stats::runif(n) < stats::plogis(-1 + y)] <- NA
  X <- cbind(1, x)
  a <- missr:::score_test(y, X)
  b <- missr:::score_test(1000 + 50 * y, X)
  expect_equal(a$statistic, b$statistic)
})

test_that("with no informative covariates the score test is not testable", {
  set.seed(12)
  y <- stats::rnorm(100)
  y[1:20] <- NA
  res <- missr:::score_test(y, matrix(1, 100, 1))
  expect_true(is.na(res$p_value))
})
