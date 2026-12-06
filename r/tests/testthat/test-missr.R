test_that("missr() accepts as input a `data.frame` only", {
  expect_error(missr(c(1, 2)), "Expected a data.frame object.")
  expect_error(missr(matrix(c(1, 2))), "Expected a data.frame object.")
})

test_that("missr() accepts data with missing values only", {
  expect_error(missr(testscores), "There is no missing data in this dataset.")
})

test_that("missr() checks alpha, verbose and instrument", {
  expect_error(missr(pollutionlevels, alpha = 2), "`alpha` must be")
  expect_error(missr(pollutionlevels, verbose = NA), "`verbose` must be")
  expect_error(
    missr(companydata, instrument = "employees_last_year"),
    "`instrument` must be a named character vector"
  )
})

test_that("missr() returns the full mcar() and mar() results", {
  inst <- c(employees = "employees_last_year")
  res <- missr(companydata, instrument = inst)
  expect_s3_class(res, "missr_result")
  expect_named(
    res,
    c(
      "verdict", "mechanism", "next_steps", "mcar", "mar", "alpha",
      "instrument", "verbose"
    )
  )
  expect_equal(res$mcar, mcar(companydata))
  expect_equal(res$mar, mar(companydata, instrument = inst))
  expect_equal(res$instrument, inst)
})

test_that("missr() passes alpha on to both tests", {
  res <- missr(pollutionlevels, alpha = 0.05)
  expect_equal(res$alpha, 0.05)
  expect_equal(res$mcar$alpha, 0.05)
  expect_equal(res$mar$alpha, 0.05)
  expect_equal(missr(pollutionlevels)$alpha, 0.01)
})

# combine_results() on hand-made results, one per row of the answer key.
fake_mcar <- function(p, power = 0.9) list(p_value = p, power = power, alpha = 0.01)
fake_mar <- function(result, link_p = 0.5, note = NA_character_) {
  conclusion <- switch(result,
    evidence_of_mnar = "Evidence of MNAR",
    mnar_ruled_out = "MNAR ruled out",
    mnar_or_mar = "MNAR or MAR",
    no_evidence_of_mnar = "No evidence of MNAR",
    not_testable = "Not testable"
  )
  list(
    overall = tibble::tibble(
      result = result,
      driven_by = if (result %in% c("evidence_of_mnar", "mnar_or_mar")) "x" else NA_character_
    ),
    tests = tibble::tibble(
      variable = "x", test = "score", conclusion = conclusion, note = note
    ),
    link = tibble::tibble(variable = "x", p_value = link_p, p_adjusted = link_p),
    verdict = "MNAR in `x` (confident): whatever."
  )
}
combine <- function(p, result, power = 0.9, link_p = 0.5, note = NA_character_) {
  combine_results(fake_mcar(p, power), fake_mar(result, link_p, note), 0.01)
}

test_that("missr() names a mechanism only when it is confident", {
  expect_equal(combine(0.5, "mnar_ruled_out")$mechanism, "MCAR")
  expect_equal(combine(0.001, "mnar_ruled_out")$mechanism, "MAR")
  # The gaps follow a recorded column: not MCAR even if Little's test agrees.
  expect_equal(combine(0.5, "mnar_ruled_out", link_p = 0.001)$mechanism, "MAR")
  expect_equal(combine(0.001, "evidence_of_mnar")$mechanism, "MNAR")
  expect_equal(combine(0.5, "evidence_of_mnar")$mechanism, "MNAR")

  expect_match(combine(0.5, "mnar_ruled_out")$verdict, "^MCAR \\(confident\\)")
  expect_match(combine(0.001, "mnar_ruled_out")$verdict, "^MAR \\(confident\\)")

  # Without MNAR ruled out, no mechanism.
  for (result in c("no_evidence_of_mnar", "mnar_or_mar", "not_testable")) {
    expect_true(is.na(combine(0.001, result)$mechanism))
    expect_true(is.na(combine(0.5, result)$mechanism))
  }
  # MCAR needs power too.
  expect_true(is.na(combine(0.5, "mnar_ruled_out", power = 0.5)$mechanism))
})

test_that("missr() says why it can't tell, and whether help exists", {
  res <- combine(0.001, "no_evidence_of_mnar")
  expect_match(res$verdict, "^Not MCAR, but can't tell whether it is MAR or MNAR")
  expect_true(res$help)

  res <- combine(0.5, "no_evidence_of_mnar", power = 0.3)
  expect_match(res$verdict, "^Not enough data to tell")
  expect_match(res$verdict, "More rows would help")
  expect_false(res$help)

  res <- combine(0.5, "no_evidence_of_mnar")
  expect_match(res$verdict, "^The gaps look random \\(MCAR\\), but this isn't certain")
  expect_true(res$help)

  res <- combine(0.5, "mnar_or_mar", note = note_unconfirmed)
  expect_match(res$verdict, "^Not MCAR, but can't tell")
  expect_match(res$verdict, "signs of MNAR in `x`")

  res <- combine(0.001, "not_testable")
  expect_match(res$verdict, "No column could be tested for MNAR")

  res <- combine(NA_real_, "no_evidence_of_mnar")
  expect_match(res$verdict, "^Can't tell\\. Little's test statistic could not be computed")
})

test_that("missr() prints a verdict, both steps and what would help", {
  res <- missr(companydata)
  expect_true(is.na(res$mechanism))
  expect_output(print(res), "Not MCAR, but can't tell whether it is MAR or MNAR")
  expect_output(print(res), "MCAR \\(Little's test\\): +not MCAR \\(p < 0.001\\)")
  expect_output(print(res), "MNAR \\(score test\\): +")
  expect_output(print(res), "What would help")
  expect_output(
    print(res),
    "Try: missr(data, instrument = c(employees = \"employees_last_year\"))",
    fixed = TRUE
  )
  expect_output(print(res), "use verbose = TRUE")
})

test_that("missr(verbose = TRUE) prints the statistics of both tests", {
  res <- missr(companydata, instrument = c(employees = "employees_last_year"))
  expect_output(print(res), "MNAR in `employees` \\(confident\\)")
  expect_output(print(res), "score \\+ instrument tests")
  expect_length(res$next_steps, 0)
  out <- capture.output(print(res, verbose = TRUE))
  expect_true(any(grepl("Little's MCAR test", out)))
  expect_true(any(grepl("Null hypothesis: the data are MAR", out)))
  expect_true(any(grepl("Do the gaps follow a recorded column", out)))
  expect_false(any(grepl("use verbose = TRUE", out)))
  expect_identical(
    capture.output(print(res, verbose = TRUE)),
    capture.output(print(missr(
      companydata,
      instrument = c(employees = "employees_last_year"), verbose = TRUE
    )))
  )
})

test_that("missr() labels the example datasets", {
  testthat::skip_on_cran()
  expect_match(missr(pollutionlevels)$verdict, "^Not enough data to tell")
  expect_match(missr(healthcheck)$verdict, "^Not MCAR, but can't tell")
  expect_equal(
    missr(companydata, instrument = c(employees = "employees_last_year"))$mechanism,
    "MNAR"
  )
})

test_that("missr() gives no mechanism when missingness bends", {
  set.seed(1)
  n <- 600
  x <- runif(n, 0, 20)
  y <- x + rnorm(n)
  z <- rnorm(n)
  y[x < 8 | runif(n) < 0.3] <- NA
  res <- missr(data.frame(x, z, y))
  expect_true(is.na(res$mechanism))
  expect_match(res$verdict, "^Not MCAR, but can't tell whether it is MAR or MNAR")
  expect_match(res$verdict, "curved way")
  expect_output(print(res), "MNAR or MAR, unclear")
})
