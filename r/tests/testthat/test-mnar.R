test_that("mnar() accepts as input a `data.frame` only", {
  expect_error(mnar(c(1, 2)), "Expected a data.frame object.")
  expect_error(mnar(matrix(c(1, 2))), "Expected a data.frame object.")
})

test_that("mnar() accepts data with missing values only", {
  expect_error(
    mnar(testscores),
    "There is no missing data in this dataset."
  )
})

test_that("mnar() no longer labels data MNAR by elimination", {
  # healthcheck is MAR: not MCAR, but that must not make it MNAR.
  testthat::skip_on_cran()
  res <- mnar(healthcheck)
  expect_s3_class(res, "missr_mar")
  expect_false(res$overall$result == "evidence_of_mnar")
})

simulate_with_instrument <- function(seed, mnar) {
  set.seed(seed)
  n <- 2000
  x <- stats::rnorm(n)
  w <- stats::rnorm(n)
  y <- x + w + stats::rnorm(n, sd = 0.5)
  d <- data.frame(x = x, w = w, y = y)
  lp <- if (mnar) 2 * scale(y)[, 1] else 2 * x
  d$y[stats::runif(n) < stats::plogis(-1 + lp)] <- NA
  d
}

test_that("mnar() detects strong MNAR in simulated data", {
  testthat::skip_on_cran()
  d <- simulate_with_instrument(2000, mnar = TRUE)
  res <- mnar(d, instrument = c(y = "w"))
  expect_equal(res$overall$result, "evidence_of_mnar")
})

test_that("mnar() rules MNAR out on MAR data with a strong instrument", {
  # Any single MAR dataset has about a 1 in 100 chance of a false alarm.
  testthat::skip_on_cran()
  d <- simulate_with_instrument(2002, mnar = FALSE)
  expect_equal(mnar(d, instrument = c(y = "w"))$overall$result, "mnar_ruled_out")
  # Without the instrument it can't rule MNAR out.
  expect_false(mnar(d)$overall$result %in% c("evidence_of_mnar", "mnar_ruled_out"))
})
