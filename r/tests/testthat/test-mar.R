test_that("mar() accepts as input a data.frame only", {
  expect_error(mar(c(1, 2)), "Expected a data.frame object.")
  expect_error(mar(matrix(c(1, 2))), "Expected a data.frame object.")
})

test_that("mar() accepts data with missing values only", {
  expect_error(
    mar(testscores),
    "There is no missing data in this dataset."
  )
})

test_that("mar() checks alpha and verbose", {
  expect_error(mar(healthcheck, alpha = 2), "`alpha`")
  expect_error(mar(healthcheck, verbose = NA), "`verbose`")
})

test_that("mar() handles character columns as categories, without warning", {
  expect_no_warning(res <- mar(animalhealth))
  expect_s3_class(res, "missr_mar")
  # A single categorical column carries no information for the score test.
  expect_equal(res$overall$result, "not_testable")
  expect_match(res$verdict, "numeric columns")

  set.seed(5)
  n <- 500
  d <- data.frame(
    g = sample(c("a", "b", "c"), n, replace = TRUE),
    x = stats::rnorm(n)
  )
  d$y <- d$x + (d$g == "b") + stats::rnorm(n)
  d$y[sample(n, 100)] <- NA
  expect_no_warning(res <- mar(d))
  expect_false(is.na(res$tests$p_value[1]))
})

test_that("mar() returns the documented structure", {
  res <- mar(healthcheck)
  expect_s3_class(res, "missr_mar")
  expect_named(
    res,
    c(
      "verdict", "overall", "tests", "candidates", "alpha", "instrument",
      "verbose"
    )
  )
  expect_named(res$overall, c("result", "driven_by"))
  expect_named(res$tests, c(
    "variable", "test", "instrument", "statistic", "p_value",
    "p_adjusted", "conclusion", "note"
  ))
  expect_type(res$verdict, "character")
  expect_length(res$verdict, 1)
})

test_that("bad `instrument` input gives clear errors", {
  expect_error(
    mar(companydata, instrument = "employees_last_year"),
    "named character vector"
  )
  expect_error(
    mar(companydata, instrument = c(sales = "employees_last_year")),
    "must be columns with missing values"
  )
  expect_error(
    mar(companydata, instrument = c(employees = "product_rating")),
    "fully recorded column"
  )
  expect_error(
    mar(companydata, instrument = c(employees = "not_a_column")),
    "fully recorded column"
  )
  d <- data.frame(y = c(1, NA, 3, 4), g = c("a", "b", "a", "b"))
  expect_error(mar(d, instrument = c(y = "g")), "numeric column")
})

test_that("p-values are Holm-adjusted across all tests in the call", {
  res <- mar(companydata, instrument = c(employees = "employees_last_year"))
  expect_equal(nrow(res$tests), 3)
  expect_equal(res$tests$p_adjusted, stats::p.adjust(res$tests$p_value, "holm"))
})

test_that("mar() and mnar() give identical results", {
  a <- mar(companydata, instrument = c(employees = "employees_last_year"))
  b <- mnar(companydata, instrument = c(employees = "employees_last_year"))
  expect_identical(unclass(a), unclass(b))
})

test_that("no fully recorded columns gives 'Not testable'", {
  set.seed(1)
  d <- data.frame(a = stats::rnorm(50), b = stats::rnorm(50))
  d$a[1:10] <- NA
  d$b[11:20] <- NA
  res <- mar(d)
  expect_true(all(is.na(res$tests$p_value)))
  expect_true(all(res$tests$conclusion == "Not testable"))
  expect_equal(res$overall$result, "not_testable")
  expect_match(res$verdict, "^Could not test")
  expect_match(res$verdict, "no fully recorded columns")
})

test_that("a factor column with more than two levels is not score-tested", {
  set.seed(2)
  d <- data.frame(
    x = stats::rnorm(200),
    g = factor(sample(c("a", "b", "c"), 200, replace = TRUE))
  )
  d$g[1:30] <- NA
  res <- mar(d)
  expect_true(is.na(res$tests$p_value))
  expect_match(res$tests$note, "numeric column")
})

test_that("a two-level factor column is score-tested as 0/1", {
  set.seed(3)
  x <- stats::rnorm(300)
  d <- data.frame(x = x, g = factor(ifelse(x + stats::rnorm(300) > 0, "y", "n")))
  d$g[sample(300, 60)] <- NA
  res <- mar(d)
  expect_false(is.na(res$tests$p_value))
})

test_that("a weak instrument gets a note", {
  set.seed(4)
  n <- 400
  d <- data.frame(x = stats::rnorm(n), w = stats::rnorm(n))
  d$y <- d$x + stats::rnorm(n)
  d$y[sample(n, 80)] <- NA
  res <- mar(d, instrument = c(y = "w"))
  inst <- res$tests[res$tests$test == "instrument", ]
  expect_match(inst$note, "Weak instrument")
})

test_that("candidate instruments are suggested but never used", {
  res <- mar(companydata)
  expect_false(any(res$tests$test == "instrument"))
  expect_true(all(is.na(res$tests$instrument)))
  expect_true("employees_last_year" %in% res$candidates$candidate)
  expect_output(print(res), "much more reliable with an instrument")
  expect_output(
    print(res),
    'Try: mar\\(data, instrument = c\\(employees = "employees_last_year"\\)\\)'
  )
  expect_output(print(res), "No candidate for `product_rating`")
})

test_that("an instrument is left out of the score test's missingness model", {
  res <- mar(companydata, instrument = c(employees = "employees_last_year"))
  score <- res$tests[res$tests$test == "score" & res$tests$variable == "employees", ]
  expect_equal(score$instrument, "employees_last_year")
})

test_that("no candidates are listed for a column given an instrument", {
  res <- mar(companydata, instrument = c(employees = "employees_last_year"))
  expect_false("employees" %in% res$candidates$variable)
})

test_that("verbose only changes printing", {
  quiet <- mar(companydata, verbose = FALSE)
  loud <- mar(companydata, verbose = TRUE)
  expect_identical(quiet$tests, loud$tests)
  expect_identical(quiet$verdict, loud$verdict)
  expect_output(print(quiet), "verbose = TRUE")
  expect_output(print(loud), "Null hypothesis: the data are MAR")
  expect_output(print(loud), "Assumptions")
  expect_output(print(quiet, verbose = TRUE), "Null hypothesis")
})

test_that("verdicts use plain English, never 'evidence of MAR'", {
  res <- mar(pollutionlevels)
  expect_match(res$verdict, "^No evidence of MNAR")
  expect_match(res$verdict, "does not prove MAR")
  expect_no_match(res$verdict, "evidence of MAR", ignore.case = FALSE)
})

test_that("companydata is flagged as MNAR, driven by employees", {
  testthat::skip_on_cran()
  res <- mnar(companydata, instrument = c(employees = "employees_last_year"))
  expect_equal(res$overall$result, "evidence_of_mnar")
  expect_equal(res$overall$driven_by, "employees")
  expect_match(res$verdict, "^Evidence of MNAR in `employees`")
  # With the instrument, both tests catch it on their own.
  emp <- res$tests[res$tests$variable == "employees", ]
  expect_true(all(emp$p_adjusted < 0.05))
})

test_that("healthcheck (MAR) is not flagged as MNAR", {
  testthat::skip_on_cran()
  res <- mar(healthcheck)
  expect_equal(res$overall$result, "no_evidence_of_mnar")
})

test_that("a score-test rejection is 'MNAR or MAR' when missingness bends", {
  # MAR: y is missing whenever x < 8 (a step, not a logistic curve).
  set.seed(1)
  n <- 600
  x <- runif(n, 0, 20)
  y <- x + rnorm(n)
  z <- rnorm(n)
  y[x < 8 | runif(n) < 0.3] <- NA
  res <- mar(data.frame(x, z, y))
  expect_equal(res$overall$result, "mnar_or_mar")
  expect_equal(res$overall$driven_by, "y")
  expect_equal(res$tests$conclusion, "MNAR or MAR")
  expect_match(res$tests$note, "bends")
  expect_match(res$verdict, "^MNAR or MAR in `y`")
  expect_output(print(res), "c\\(y = \"x\"\\)")
})

test_that("quasi-separation is reported as separation", {
  # v is never missing when yr == 2.
  set.seed(2)
  n <- 300
  yr <- rep(c(1, 2), each = 150)
  w <- rnorm(n)
  v <- w + rnorm(n)
  v[yr == 1 & runif(n) < 0.4] <- NA
  res <- mar(data.frame(yr, w, v))
  expect_match(res$tests$note, "separate missing from recorded rows")
})

test_that("the confirm tip names a column with evidence of MNAR", {
  x <- list(
    overall = tibble::tibble(result = "evidence_of_mnar", driven_by = "b"),
    tests = tibble::tibble(
      variable = c("a", "b"), test = "score", instrument = NA_character_,
      p_value = c(0.5, 0.001)
    ),
    candidates = tibble::tibble(
      variable = c("a", "b"), candidate = c("ca", "cb"), correlation = 0.5
    )
  )
  expect_match(instrument_advice(x)[3], "c\\(b = \"cb\"\\)")
})
