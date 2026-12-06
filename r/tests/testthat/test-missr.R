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
    c("verdict", "mechanism", "mcar", "mar", "alpha", "instrument", "verbose")
  )
  expect_equal(res$mcar, mcar(companydata))
  expect_equal(res$mar, mar(companydata, instrument = inst))
  expect_equal(res$instrument, inst)
})

test_that("missr() passes alpha on to both tests", {
  res <- missr(pollutionlevels, alpha = 0.01)
  expect_equal(res$alpha, 0.01)
  expect_equal(res$mcar$alpha, 0.01)
  expect_equal(res$mar$alpha, 0.01)
})

# combine_results() on hand-made results, one per row of the answer key.
fake_mcar <- function(p) list(p_value = p, alpha = 0.05)
fake_mar <- function(result, untested = character(0)) {
  tests <- tibble::tibble(
    variable = c("x", untested),
    conclusion = c("No evidence of MNAR", rep("Not testable", length(untested)))
  )
  list(
    overall = tibble::tibble(
      result = result,
      driven_by = if (result == "evidence_of_mnar") "x" else NA_character_
    ),
    tests = tests,
    verdict = switch(result,
      evidence_of_mnar = "Evidence of MNAR in `x`: whatever.",
      no_evidence_of_mnar = "No evidence of MNAR.",
      not_testable = "Could not test: no fully recorded columns."
    )
  )
}

test_that("missr() follows the answer key", {
  combine <- function(p, result) {
    combine_results(fake_mcar(p), fake_mar(result), 0.05)
  }
  expect_equal(combine(0.5, "no_evidence_of_mnar")$mechanism, "MCAR")
  expect_equal(combine(0.01, "no_evidence_of_mnar")$mechanism, "MAR")
  expect_equal(combine(0.01, "evidence_of_mnar")$mechanism, "MNAR")
  # Evidence of MNAR wins even when Little's test finds nothing.
  expect_equal(combine(0.5, "evidence_of_mnar")$mechanism, "MNAR")

  expect_match(combine(0.5, "no_evidence_of_mnar")$verdict, "^Consistent with MCAR")
  expect_match(combine(0.01, "no_evidence_of_mnar")$verdict, "^Not MCAR, consistent with MAR")
  expect_match(combine(0.01, "evidence_of_mnar")$verdict, "^Evidence of MNAR in `x`")
})

test_that("missr() says what it could not test", {
  combine <- function(p, mar_res) combine_results(fake_mcar(p), mar_res, 0.05)

  res <- combine(0.01, fake_mar("not_testable"))
  expect_true(is.na(res$mechanism))
  expect_match(res$verdict, "Could not test MAR against MNAR: no fully recorded")

  res <- combine(0.5, fake_mar("not_testable"))
  expect_equal(res$mechanism, "MCAR")
  expect_match(res$verdict, "Could not test MAR against MNAR")

  res <- combine(NA_real_, fake_mar("no_evidence_of_mnar"))
  expect_true(is.na(res$mechanism))
  expect_match(res$verdict, "^Could not test for MCAR")

  res <- combine(NA_real_, fake_mar("not_testable"))
  expect_true(is.na(res$mechanism))
  expect_match(res$verdict, "^Could not test: Little's")

  res <- combine(0.01, fake_mar("no_evidence_of_mnar", untested = "colour"))
  expect_equal(res$mechanism, "MAR")
  expect_match(res$verdict, "Could not test `colour` for MNAR.")
})

test_that("missr() prints a verdict, both steps and the instrument tip", {
  res <- missr(companydata)
  expect_output(print(res), "Not MCAR, consistent with MAR")
  expect_output(print(res), "MCAR \\(Little's test\\): +not MCAR \\(p < 0.001\\)")
  expect_output(print(res), "MNAR \\(score test\\): +no evidence of MNAR")
  expect_output(
    print(res),
    "Try: missr(data, instrument = c(employees = \"employees_last_year\"))",
    fixed = TRUE
  )
  expect_output(print(res), "use verbose = TRUE")
})

test_that("missr(verbose = TRUE) prints the statistics of both tests", {
  res <- missr(companydata, instrument = c(employees = "employees_last_year"))
  expect_output(print(res), "Evidence of MNAR in `employees`")
  expect_output(print(res), "score \\+ instrument tests")
  out <- capture.output(print(res, verbose = TRUE))
  expect_true(any(grepl("Little's MCAR test", out)))
  expect_true(any(grepl("Null hypothesis: the data are MAR", out)))
  expect_false(any(grepl("use verbose = TRUE", out)))
  expect_identical(
    capture.output(print(res, verbose = TRUE)),
    capture.output(print(missr(
      companydata,
      instrument = c(employees = "employees_last_year"), verbose = TRUE
    )))
  )
})

test_that("missr() labels the example datasets correctly", {
  testthat::skip_on_cran()
  expect_equal(missr(pollutionlevels)$mechanism, "MCAR")
  expect_equal(missr(healthcheck)$mechanism, "MAR")
  expect_equal(
    missr(companydata, instrument = c(employees = "employees_last_year"))$mechanism,
    "MNAR"
  )
})

test_that("missr() gives no mechanism when it is MNAR or MAR", {
  set.seed(1)
  n <- 600
  x <- runif(n, 0, 20)
  y <- x + rnorm(n)
  z <- rnorm(n)
  y[x < 8 | runif(n) < 0.3] <- NA
  res <- missr(data.frame(x, z, y))
  expect_true(is.na(res$mechanism))
  expect_match(res$verdict, "^Not MCAR\\. MNAR or MAR in `y`")
  expect_output(print(res), "MNAR or MAR, unclear")
})
