# Structure in the gaps that missr accounts for before testing (gaps.R):
# questions not asked, ordered categories, categories, few missing values.
# Each must be written down as an assumption, and data without any of them
# must give the same results as before (see "normal data" below).

# A question `q` asked only when `filter` is 1; where asked, answers go
# missing more often for high `x` (MAR).
skip_data <- function(n = 600) {
  set.seed(3)
  d <- data.frame(
    filter = stats::rbinom(n, 1, 0.5), x = stats::rnorm(n),
    z = stats::rbinom(n, 1, 0.4)
  )
  d$q <- stats::rbinom(n, 1, stats::plogis(d$x))
  d$q[d$filter == 0] <- NA
  d$q[d$filter == 1 & stats::runif(n) < stats::plogis(-2 + d$x)] <- NA
  d
}

test_that("a question not asked is tested only where it was asked", {
  d <- skip_data()
  res <- mar(d)
  expect_equal(nrow(res$skips), 1)
  expect_equal(res$skips$variable, "q")
  expect_equal(res$skips$asked_when, "`filter` is 1")
  expect_equal(res$skips$not_asked, sum(d$filter == 0))
  expect_equal(res$skips$missing_answers, sum(is.na(d$q) & d$filter == 1))
  expect_false(is.na(res$tests$p_value))
  # The answers that went missing follow x: the link check sees that on the
  # rows where q was asked.
  expect_lt(res$link$p_value, 0.01)
  text <- paste(res$assumptions, collapse = " ")
  expect_match(text, "Questions not asked")
  expect_match(text, "asked only when `filter` is 1")
  expect_output(print(res), "What missr assumed about your data")
})

test_that("without the rule, the score test could not run on such a column", {
  d <- skip_data()
  prep <- prepare_data(d)
  y <- d$q
  res <- score_test(
    y, build_design(prep$data, prep$complete, 0),
    build_design(prep$data, prep$complete, 3)
  )
  expect_equal(res$note, note_separates)
})

test_that("mcar() leaves out a column with questions not asked, and says so", {
  d <- skip_data()
  d$w <- d$x + stats::rnorm(nrow(d))
  d$w[sample(nrow(d), 40)] <- NA
  res <- suppressWarnings(mcar(d))
  expect_equal(res$left_out, "q")
  expect_false(is.na(res$p_value))
  expect_output(print(res), "Little's test left out `q`")
})

test_that("a column whose every gap is a question not asked is not counted", {
  d <- skip_data()
  d$q <- ifelse(d$filter == 1, stats::rbinom(nrow(d), 1, 0.5), NA)
  d$w <- d$x + stats::rnorm(nrow(d))
  d$w[d$x > 1 & stats::runif(nrow(d)) < 0.5] <- NA
  res <- mar(d)
  row <- res$tests[res$tests$variable == "q", ]
  expect_equal(row$conclusion, "Not asked")
  expect_equal(row$note, note_not_asked)
  expect_true(is.na(res$link$p_value[res$link$variable == "q"]))
  expect_false(grepl("`q`", res$verdict))
  expect_match(paste(res$assumptions, collapse = " "), "nothing is missing")
  out <- missr(d)
  expect_false(any(grepl("Can't be tested", out$next_steps)))
})

test_that("missr() shows the assumptions in the plain and verbose print-outs", {
  res <- suppressWarnings(missr(skip_data()))
  expect_match(paste(res$assumptions, collapse = " "), "Questions not asked")
  plain <- capture.output(print(res))
  expect_true("What missr assumed about your data:" %in% plain)
  verbose <- capture.output(print(res, verbose = TRUE))
  expect_true("What missr assumed about your data:" %in% verbose)
})

test_that("the learned model and findings use only the rows where it was asked", {
  res <- suppressWarnings(missr(skip_data(), model = TRUE))
  expect_true("q" %in% res$columns$variable)
  expect_false(any(grepl("`filter`", res$findings)))
})

test_that("ordered categories with gaps are tested as numbers", {
  set.seed(4)
  n <- 300
  d <- data.frame(x = stats::rnorm(n))
  lev <- c("low", "mid", "high")
  d$o <- factor(lev[findInterval(d$x + stats::rnorm(n), c(-0.5, 0.5)) + 1],
    levels = lev, ordered = TRUE
  )
  d$o[stats::runif(n) < stats::plogis(-2 + d$x)] <- NA
  res <- mar(d)
  expect_false(is.na(res$tests$p_value))
  expect_match(paste(res$assumptions, collapse = " "), "Ordered categories: `o`")
  expect_equal(prepare_data(d)$recoded, "o")
  expect_equal(sort(unique(stats::na.omit(prepare_data(d)$data$o))), c(1, 2, 3))
})

test_that("categories that are numbers are tested as those numbers", {
  x <- factor(c("1", "5", "10", NA))
  expect_true(is_ordinal(x))
  expect_equal(ordinal_scores(x), c(1, 5, 10, NA))
  expect_false(is_ordinal(factor(c("a", "b", "c"))))
  expect_false(is_ordinal(factor(c("1", "2", NA))))
})

test_that("a column with few missing values is compared with fewer columns", {
  set.seed(5)
  n <- 3000
  d <- as.data.frame(matrix(stats::rbinom(n * 80, 1, 0.1), n, 80))
  d$V1 <- stats::rbinom(n, 1, 0.3)
  d$y <- stats::rbinom(n, 1, 0.5)
  # 12 gaps, mostly where V1 is 1 (MAR): too few for 80 covariates.
  d$y[c(sample(which(d$V1 == 1), 10), sample(which(d$V1 == 0), 2))] <- NA
  prep <- prepare_data(d)
  expect_true(separates(
    as.numeric(!is.na(d$y)), build_design(prep$data, prep$complete, 0)
  ))
  res <- mar(d)
  expect_false(is.na(res$tests$p_value))
  text <- paste(res$assumptions, collapse = " ")
  expect_match(text, "Fewer columns compared: for `y`")
  expect_match(text, "y: `V1`")
})

test_that("categories with too many levels are not tested", {
  y <- factor(sample(letters, 100, TRUE))
  res <- category_test(y, matrix(1, 100, 1), matrix(1, 100, 1))
  expect_match(res$note, "too many categories")
})

test_that("the wording of the asked-when rule", {
  expect_equal(
    asked_when_text(list(column = "a", asked = "yes", not_asked = "no")),
    "`a` is \"yes\""
  )
  expect_equal(
    asked_when_text(list(column = "a", asked = c("1", "2", "3"), not_asked = "0")),
    "`a` is not 0"
  )
  expect_equal(
    asked_when_text(list(column = "a", asked = c("1", "2"), not_asked = c("0", "9"))),
    "`a` is 1 or 2"
  )
})

test_that("normal data: nothing is assumed and nothing is printed about it", {
  for (d in list(healthcheck, companydata, pollutionlevels, animalhealth)) {
    res <- suppressWarnings(missr(d))
    expect_length(res$assumptions, 0)
    expect_equal(nrow(res$mar$skips), 0)
    expect_length(res$mcar$left_out, 0)
    expect_false(any(grepl("assumed about", capture.output(print(res)))))
  }
})

test_that("far beyond its training data, the learned model gives no guess", {
  f <- matrix(
    c(log(12000), 50, 90, log(2287), 13, 2),
    nrow = 2, byrow = TRUE,
    dimnames = list(c("big", "benchmark"), c("log_n", "n_cov", "n_gappy"))
  )
  text <- paste(outside_range_lines(f), collapse = " ")
  expect_match(text, "No best guess")
  expect_match(text, "12,000 rows")
  expect_match(text, "50 fully recorded covariates")
  expect_match(text, "90 columns")
  expect_length(outside_range_lines(f["benchmark", , drop = FALSE]), 0)

  # Seven columns with gaps: more than the model handles.
  set.seed(7)
  n <- 300
  d <- data.frame(x = stats::rnorm(n))
  for (i in 1:7) {
    v <- d$x + stats::rnorm(n)
    v[stats::runif(n) < stats::plogis(-2 + d$x)] <- NA
    d[[paste0("y", i)]] <- v
  }
  res <- suppressWarnings(missr(d, model = TRUE))
  expect_equal(nrow(res$columns), 0)
  expect_true(is.na(res$probability))
  expect_match(paste(res$assumptions, collapse = " "), "7 columns with gaps")
  expect_false(any(grepl("Best guess:", capture.output(print(res)))))
})

test_that("the cross check uses at most max_cross other columns", {
  set.seed(6)
  n <- 200
  data <- as.data.frame(matrix(stats::rnorm(n * 15), n, 15))
  d <- stats::rbinom(n, 1, stats::plogis(data$V1))
  expect_equal(cross_columns(d, names(data)[1:5], data), names(data)[1:5])
  picked <- cross_columns(d, names(data), data)
  expect_length(picked, max_cross)
  expect_equal(picked[1], "V1")
})

test_that("long lists of columns are shortened, short ones are not", {
  expect_equal(backtick_some(c("a", "b"), max_listed), "`a` and `b`")
  long <- paste0("v", 1:30)
  expect_match(backtick_some(long, max_listed), "and 22 more columns$")
  lines <- assumption_lines(left_out = long)
  expect_match(paste(lines, collapse = " "), "the 30 columns with questions not asked")
})
