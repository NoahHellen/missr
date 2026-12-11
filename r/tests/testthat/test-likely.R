# The learned model's reasons and verdicts (likely.R).

test_that("column_reason() explains MAR gaps in terms of their driver", {
  set.seed(11)
  n <- 400
  x <- rnorm(n)
  g <- factor(sample(c("a", "b"), n, replace = TRUE))
  y <- rnorm(n)
  y[g == "b" & runif(n) < 0.5] <- NA
  expect_match(
    column_reason("y", "MAR", prepare_data(data.frame(x, g, y))),
    "^`y` is missing more often when `g` is \"b\" \\([0-9]+% of those rows"
  )

  # Gaps at both extremes of the driver: no shift in its average.
  y <- rnorm(n)
  y[abs(x) > 1.2] <- NA
  expect_match(
    column_reason("y", "MAR", prepare_data(data.frame(x, y))),
    "mostly at its highest or lowest values or in its middle"
  )

  # No fully recorded column to follow.
  a <- rnorm(n)
  y <- rnorm(n)
  a[1:20] <- NA
  y[21:60] <- NA
  expect_identical(
    column_reason("y", "MAR", prepare_data(data.frame(a, y))),
    "The gaps in `y` follow the recorded columns."
  )
})

test_that("column_reason() says what it can about MNAR gaps", {
  set.seed(12)
  n <- 400
  x <- rnorm(n)
  noise <- rnorm(n)

  # Nothing predicts y.
  y <- rnorm(n)
  y[y > 1] <- NA
  expect_match(
    column_reason("y", "MNAR", prepare_data(data.frame(noise, y))),
    "predict it too loosely"
  )

  # Extremes going missing: the predicted averages match.
  y <- x + rnorm(n, sd = 0.5)
  y[abs(y) > 1.5] <- NA
  expect_match(
    column_reason("y", "MNAR", prepare_data(data.frame(x, y))),
    "the highest and lowest values\\s+may be the ones going missing"
  )

  # High values going missing.
  y <- x + rnorm(n, sd = 0.5)
  y[y > 0.8] <- NA
  expect_match(
    column_reason("y", "MNAR", prepare_data(data.frame(x, y))),
    "would be higher than the recorded ones .* so high values seem"
  )

  # No fully recorded column to predict from, or not numeric.
  a <- rnorm(n)
  a[1:20] <- NA
  y <- rnorm(n)
  y[21:60] <- NA
  expect_match(
    column_reason("y", "MNAR", prepare_data(data.frame(a, y))),
    "^Whether `y` is missing seems to depend on its own values\\.$"
  )
  f <- factor(sample(c("p", "q"), n, replace = TRUE))
  f[1:30] <- NA
  expect_match(
    column_reason("f", "MNAR", prepare_data(data.frame(x, f))),
    "^Whether `f` is missing seems to depend on its own values\\.$"
  )
})

test_that("likely_verdict() words each mechanism and a close runner-up", {
  cols <- tibble::tibble(
    variable = c("a", "b"), likely = c("MCAR", "MAR"),
    MCAR = c(0.9, 0.1), MAR = c(0.05, 0.65), MNAR = c(0.05, 0.25),
    reason = c(NA, "`b` follows `x`.")
  )
  v <- likely_verdict(list(
    mechanism = "MAR", probability = 0.65, driven_by = "b", columns = cols
  ))
  expect_match(v, "^Probably MAR \\(estimated probability 65%\\)")
  expect_match(v, "`b` follows `x`.", fixed = TRUE)
  expect_no_match(v, "also possible")

  v <- likely_verdict(list(
    mechanism = "MCAR", probability = 0.55, driven_by = "a", columns = cols
  ))
  expect_match(v, "^Leaning towards MCAR \\(estimated probability 55%\\): the gaps look random")
  expect_match(v, "MAR is also possible \\(5%\\)")
})

test_that("the model's MCAR-only answer yields when Little's test disagrees", {
  mar_res <- mar(pollutionlevels)
  expect_equal(likely_mechanism(pollutionlevels, mcar(pollutionlevels), mar_res, 0.01)$mechanism, "MCAR")
  res <- likely_mechanism(pollutionlevels, list(p_value = 0.001), mar_res, 0.01)
  expect_false(res$mechanism == "MCAR")
  expect_equal(min(res$columns$MCAR), 0)
})

test_that("neg_log_p() caps and handles missing p-values", {
  expect_true(is.na(neg_log_p(NULL)))
  expect_true(is.na(neg_log_p(NA)))
  expect_equal(neg_log_p(0), 30)
  expect_equal(neg_log_p(0.01), 2)
})
