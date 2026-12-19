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
  expect_match(res$verdict, "no column could be tested")
  expect_output(print(res), "Can't be tested for MNAR")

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
      "verdict", "overall", "tests", "link", "candidates", "skips",
      "assumptions", "alpha", "instrument", "verbose"
    )
  )
  expect_named(res$overall, c("result", "driven_by"))
  expect_named(res$tests, c(
    "variable", "test", "instrument", "statistic", "p_value",
    "p_adjusted", "power", "conclusion", "note"
  ))
  expect_named(res$link, c("variable", "p_value", "p_adjusted"))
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
  expect_match(res$verdict, "^Can't tell")
  expect_output(print(res), "no fully recorded columns")
})

test_that("a factor column with more than two levels is tested category by category", {
  set.seed(2)
  d <- data.frame(
    x = stats::rnorm(200),
    g = factor(sample(c("a", "b", "c"), 200, replace = TRUE))
  )
  d$g[1:30] <- NA
  res <- mar(d)
  expect_false(is.na(res$tests$p_value))
  expect_true(is.na(res$tests$note))
  expect_match(paste(res$assumptions, collapse = " "), "each category was tested")
  expect_output(print(res), "What missr assumed about your data")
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
  expect_output(print(res), "What would help")
  expect_output(print(res), "fully recorded column that is linked")
  expect_output(
    print(res),
    'Try: mar\\(data, instrument = c\\(employees = "employees_last_year"\\)\\)'
  )
  expect_output(print(res), "No candidate in your data for `product_rating`")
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

test_that("without an instrument, mar() says it can't tell", {
  res <- mar(pollutionlevels)
  expect_equal(res$overall$result, "no_evidence_of_mnar")
  expect_match(res$verdict, "^Can't tell whether the data are MAR or MNAR")
  expect_no_match(res$verdict, "evidence of MAR", ignore.case = FALSE)
})

test_that("companydata is flagged as MNAR, driven by employees", {
  testthat::skip_on_cran()
  res <- mnar(companydata, instrument = c(employees = "employees_last_year"))
  expect_equal(res$overall$result, "evidence_of_mnar")
  expect_equal(res$overall$driven_by, "employees")
  expect_match(res$verdict, "^MNAR in `employees` \\(confident\\)")
  # With the instrument, both tests catch it on their own.
  emp <- res$tests[res$tests$variable == "employees", ]
  expect_true(all(emp$p_adjusted < 0.01))
  expect_equal(emp$conclusion, c("Evidence of MNAR", "Evidence of MNAR"))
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
  expect_match(res$verdict, "^Can't tell whether the data are MAR or MNAR")
  expect_match(res$verdict, "`y` follow the recorded columns in a curved way")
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

test_that("the instrument tip names a column the verdict is about first", {
  x <- list(
    overall = tibble::tibble(result = "mnar_or_mar", driven_by = "b"),
    tests = tibble::tibble(
      variable = c("a", "b"), test = "score", instrument = NA_character_,
      p_value = c(0.5, 0.001), conclusion = c("No evidence of MNAR", "MNAR or MAR"),
      note = c(NA, note_unconfirmed)
    ),
    candidates = tibble::tibble(
      variable = c("a", "b"), candidate = c("ca", "cb"), correlation = 0.5
    )
  )
  steps <- next_steps(x)
  expect_match(steps[3], "An instrument for `b` and `a`")
  expect_true(any(grepl("c\\(b = \"cb\"\\)", steps)))
})

test_that("a score-test rejection alone is not confident evidence of MNAR", {
  # MNAR with a weak instrument: the score test rejects, the instrument
  # test neither confirms it nor has the power to rule it out.
  set.seed(14)
  n <- 500
  x <- rnorm(n)
  w <- rnorm(n)
  y <- x + 0.5 * w + rnorm(n)
  y[runif(n) < stats::plogis(-1 + scale(y)[, 1])] <- NA
  res <- mar(data.frame(x, w, y), instrument = c(y = "w"))
  expect_equal(res$overall$result, "mnar_or_mar")
  score <- res$tests[res$tests$test == "score", ]
  expect_equal(score$conclusion, "MNAR or MAR")
  expect_match(score$note, "false alarms")
  expect_match(res$verdict, "signs of MNAR in `y`")
  expect_true(any(grepl("More rows", next_steps(res))))
})

test_that("the instrument test catches values missing at both extremes", {
  set.seed(7)
  n <- 3000
  x <- rnorm(n)
  w <- rnorm(n)
  y <- x + w + rnorm(n)
  ys <- (y - mean(y)) / sd(y)
  y[runif(n) < stats::plogis(-2 + 1.2 * ys^2)] <- NA
  res <- mar(data.frame(x, w, y), instrument = c(y = "w"))
  expect_equal(res$overall$result, "evidence_of_mnar")
})

test_that("a strong instrument with plenty of data rules MNAR out", {
  set.seed(8)
  n <- 3000
  x <- rnorm(n)
  w <- rnorm(n)
  y <- x + 2 * w + rnorm(n, sd = 0.5)
  y[runif(n) < stats::plogis(-1 + x)] <- NA # MAR: depends on x only
  res <- mar(data.frame(x, w, y), instrument = c(y = "w"))
  inst <- res$tests[res$tests$test == "instrument", ]
  expect_gte(inst$power, 0.8)
  expect_equal(inst$conclusion, "MNAR ruled out")
  expect_equal(res$overall$result, "mnar_ruled_out")
  expect_match(res$verdict, "^Not MNAR \\(confident\\)")
  expect_length(next_steps(res), 0)
})

test_that("an instrument test with too little power can't rule MNAR out", {
  set.seed(9)
  n <- 200
  x <- rnorm(n)
  w <- rnorm(n)
  y <- x + 0.3 * w + rnorm(n)
  y[runif(n) < stats::plogis(-1 + x)] <- NA
  res <- mar(data.frame(x, w, y), instrument = c(y = "w"))
  inst <- res$tests[res$tests$test == "instrument", ]
  expect_lt(inst$power, 0.8)
  expect_equal(inst$conclusion, "No evidence of MNAR")
  expect_match(inst$note, "too little data")
  expect_true(any(grepl("More rows", next_steps(res))))
})

test_that("the link check finds gaps at both extremes of a recorded column", {
  set.seed(10)
  n <- 1000
  x <- rnorm(n)
  y <- rnorm(n)
  y[abs(x) > 1.2] <- NA
  res <- mar(data.frame(x, y))
  expect_lt(res$link$p_adjusted, 0.001)
})
