test_that("mcar() accepts as input a data.frame only", {
  expect_error(mcar(c(1, 2)), "Expected a data.frame object.")
  expect_error(mcar(matrix(1, 2)), "Expected a data.frame object.")
})

test_that("mcar() accepts data with missing values only", {
  expect_error(
    mcar(testscores),
    "There is no missing data in this dataset."
  )
})

test_that("mcar() warns users of non-numeric encoding", {
  expect_warning(
    mcar(animalhealth),
    "Non-numeric columns encoded as integers - verify interpretable."
  )
})

test_that("mcar() computes correct number of variables", {
  mcar(pollutionlevels, debug = TRUE)
  p <- getOption("p")
  expect_equal(p, 4)
})

test_that("mcar() computes correct indicator matrix", {
  mcar(pollutionlevels, debug = TRUE)
  ind <- getOption("ind")
  expected <- 1 * !is.na(pollutionlevels)
  colnames(expected) <- colnames(ind)
  expect_equal(ind, expected)
})

test_that("mcar() computes correct total missing patterns", {
  mcar(pollutionlevels, debug = TRUE)
  total_miss <- getOption("total_miss")
  expect_equal(total_miss, 2)
})

test_that("mcar() calculates correct statistics", {
  testthat::skip_on_cran()
  output <- mcar(pollutionlevels)
  expect_equal(output$statistic, 1.4909763)
  expect_equal(output$degrees_freedom, 3)
  expect_equal(output$p_value, 0.684354552)
  expect_equal(output$missing_patterns, 2)
})

test_that("mcar() gives a plain-English verdict", {
  testthat::skip_on_cran()
  expect_match(mcar(companydata)$verdict, "^Not MCAR")
  # Too few rows with gaps to find a medium difference at alpha = 0.01.
  expect_match(mcar(pollutionlevels)$verdict, "^Not enough data to tell")
  expect_match(
    mcar(pollutionlevels, alpha = 0.05)$verdict,
    "^The gaps look random \\(MCAR\\), but"
  )
  big <- missr_benchmarks$data[[which(missr_benchmarks$id == "mcar_quakes_01")]]
  expect_match(mcar(big)$verdict, "^The gaps look random \\(MCAR\\), but")
})

test_that("mcar() power follows the noncentral chi-squared formula", {
  res <- mcar(pollutionlevels)
  ind <- 1 * !is.na(pollutionlevels)
  n <- nrow(ind)
  m <- sum(rowSums(ind) < ncol(ind))
  ncp <- 0.5^2 * m * (n - m) / n
  expect_equal(
    res$power,
    stats::pchisq(stats::qchisq(0.99, 3), 3, ncp = ncp, lower.tail = FALSE)
  )
  expect_lt(res$power, 0.8)
})

test_that("mcar() verbose only changes printing", {
  quiet <- mcar(pollutionlevels)
  loud <- mcar(pollutionlevels, verbose = TRUE)
  expect_identical(quiet$p_value, loud$p_value)
  expect_s3_class(quiet, "missr_mcar")
  expect_output(print(quiet), "verbose = TRUE")
  expect_output(print(loud), "Little's MCAR test")
})

test_that("mcar() handles rows where every column is missing", {
  # Rows 9-10 are entirely missing; the pattern adds nothing to d^2 or df.
  # Reference values from the Python package.
  d <- data.frame(
    x = c(1, 2, 3, 4, 5, 6, 7, 8, NA, NA, 3, 5),
    y = c(2, 1, 4, 3, 6, 5, NA, NA, NA, NA, 4, 7)
  )
  res <- mcar(d)
  expect_equal(res$statistic, 5.411036052188548, tolerance = 1e-6)
  expect_equal(res$degrees_freedom, 1)
  expect_equal(res$missing_patterns, 3)
})

test_that("mcar() leaves out columns with only one recorded value", {
  # `b` has zero variance, which used to make Sigma singular and crash.
  d <- data.frame(
    a = c(1, 2, 3, 4, 5, 6, NA, 8),
    b = c(1, 1, NA, 1, 1, 1, 1, NA),
    c = c(2, 5, 6, 9, 10, 11, 14, NA)
  )
  expect_warning(res <- mcar(d), "only one recorded value")
  expect_true(is.finite(res$p_value))
  expect_equal(res$statistic, suppressWarnings(mcar(d[c("a", "c")]))$statistic)
})

test_that("mcar() gives NA, not an error, when no gaps are left to test", {
  d <- data.frame(a = c(1, 2, 3, 4), b = c(1, NA, 1, 1))
  res <- suppressWarnings(mcar(d))
  expect_true(is.na(res$p_value))
  expect_match(res$verdict, "Could not test")
})

test_that("mcar() leaves out columns that are exact combinations of others", {
  # `total` = `a` + `b` made Sigma singular and crashed the EM algorithm
  # (found on the vertebral column data, where one angle is the sum of two).
  set.seed(3)
  n <- 200
  d <- data.frame(a = rnorm(n), b = rnorm(n), c = rnorm(n))
  d$total <- d$a + d$b
  d$c[sample(n, 40)] <- NA
  expect_warning(res <- mcar(d), "exact combination of other columns")
  expect_true(is.finite(res$p_value))
  expect_equal(
    res$statistic,
    suppressWarnings(mcar(d[c("a", "b", "c")]))$statistic
  )
})
