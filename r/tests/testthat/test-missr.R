test_that("missr() accepts as input a `data.frame` only", {
  expect_error(missr(c(1, 2)), "Expected a data.frame object.")
  expect_error(missr(matrix(c(1, 2))), "Expected a data.frame object.")
})

test_that("missr() accepts data with missing values only", {
  expect_error(missr(testscores), "There is no missing data in this dataset.")
})

test_that("missr() checks alpha, model, verbose and instrument", {
  expect_error(missr(pollutionlevels, alpha = 2), "`alpha` must be")
  expect_error(missr(pollutionlevels, model = NA), "`model` must be")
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
      "verdict", "mechanism", "probability", "confident", "columns",
      "next_steps", "findings", "mcar", "mar", "alpha", "instrument",
      "model", "verbose", "assumptions", "story"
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

test_that("by default, missr() names no mechanism it isn't confident of", {
  res <- missr(companydata)
  expect_true(is.na(res$mechanism))
  expect_false(res$confident)
  expect_true(is.na(res$probability))
  expect_equal(nrow(res$columns), 0)
  expect_false(res$model)
  expect_match(res$verdict, "^Not MCAR, but can't tell whether it is MAR or MNAR")
  out <- capture.output(print(res))
  expect_false(any(grepl("Learned model", out)))
  expect_true(any(grepl("use model = TRUE", out, fixed = TRUE)))
  # No hint once missr is confident.
  res <- missr(companydata, instrument = c(employees = "employees_last_year"))
  expect_false(any(grepl("use model = TRUE", capture.output(print(res)), fixed = TRUE)))
})

test_that("missr(model = TRUE) prints a verdict, both steps and what would help", {
  res <- missr(companydata, model = TRUE)
  expect_equal(res$mechanism, "MNAR")
  expect_false(res$confident)
  expect_output(print(res), "Best guess: [a-z ]+ MNAR \\([0-9]+% likely\\)")
  expect_match(res$verdict, "best guess")
  expect_output(print(res), "`product_rating`: MCAR")
  expect_output(print(res), "So it isn't MCAR")
  out <- capture.output(print(res, verbose = TRUE))
  expect_true(any(grepl("MNAR in `employees` \\(estimated probability", out)))
  expect_true(any(grepl("Learned model, per column: +`product_rating`: MCAR", out)))
  expect_true(any(grepl("MCAR \\(Little's test\\): +not MCAR \\(p < 0.001\\)", out)))
  expect_true(any(grepl("MNAR \\(score test\\): +", out)))
  expect_output(print(res), "What would help")
  expect_output(
    print(res),
    "Try: missr(data, instrument = c(employees = \"employees_last_year\"))",
    fixed = TRUE
  )
  expect_output(print(res), "use verbose = TRUE")
  expect_false(any(grepl("use model = TRUE", capture.output(print(res)), fixed = TRUE)))
})

test_that("missr(verbose = TRUE) prints the statistics of both tests", {
  res <- missr(companydata, instrument = c(employees = "employees_last_year"))
  expect_output(print(res), "Answer: MNAR in `employees`")
  expect_output(print(res, verbose = TRUE), "MNAR in `employees` \\(confident\\)")
  expect_output(print(res, verbose = TRUE), "score \\+ instrument tests")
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
  expect_equal(missr(pollutionlevels, model = TRUE)$mechanism, "MCAR")
  expect_equal(suppressWarnings(missr(animalhealth, model = TRUE))$mechanism, "MCAR")
  expect_true(missr(healthcheck, model = TRUE)$mechanism %in% c("MAR", "MNAR"))
  res <- missr(companydata, model = TRUE)
  expect_equal(res$columns$likely, c("MCAR", "MNAR"))
  res <- missr(companydata, instrument = c(employees = "employees_last_year"))
  expect_equal(res$mechanism, "MNAR")
  expect_true(res$confident)
  expect_true(is.na(res$probability))
})

test_that("missr(model = TRUE) gives per-column probabilities that sum to one", {
  res <- missr(companydata, model = TRUE)
  expect_s3_class(res$columns, "tbl_df")
  expect_named(res$columns, c("variable", "likely", "MCAR", "MAR", "MNAR", "reason"))
  expect_equal(res$columns$variable, c("product_rating", "employees"))
  sums <- res$columns$MCAR + res$columns$MAR + res$columns$MNAR
  expect_equal(sums, c(1, 1))
  expect_true(res$probability > 0 && res$probability <= 1)
})

test_that("missr(model = TRUE) says why, in terms of the data", {
  res <- missr(companydata, model = TRUE)
  reason <- stats::setNames(res$columns$reason, res$columns$variable)
  expect_match(reason[["product_rating"]], "look random")
  expect_match(reason[["employees"]], "low values seem to be the ones going missing")
  expect_true(grepl(reason[["employees"]], res$verdict, fixed = TRUE))
  res <- missr(healthcheck, model = TRUE)
  expect_match(res$verdict, "`rbc` is missing more often where `age` is lower")

  # A categorical driver: the level with the most gaps.
  set.seed(1)
  n <- 400
  df <- data.frame(age = rnorm(n, 50, 10), group = sample(c("a", "b"), n, TRUE))
  df$income <- 2 * df$age + rnorm(n)
  df$income[df$group == "b" & runif(n) < 0.5] <- NA
  expect_match(
    column_reason("income", "MAR", prepare_data(df)),
    "^`income` is missing more often when `group` is \"b\""
  )
})

test_that("formal tests override the learned model for their column", {
  # An instrument test that finds MNAR makes the column MNAR.
  res <- missr(companydata,
    instrument = c(employees = "employees_last_year"), model = TRUE
  )
  emp <- res$columns[res$columns$variable == "employees", ]
  expect_equal(c(emp$MCAR, emp$MAR, emp$MNAR), c(0, 0, 1))
  # Gaps that follow a recorded column can't be MCAR.
  expect_equal(res$columns$MCAR[res$columns$variable == "employees"], 0)
})

test_that("missr() says when the model has nothing to go on", {
  # Factors with more than two levels can't be classified.
  df <- data.frame(
    x = factor(rep(c("a", "b", "c"), 40)),
    y = rnorm(120)
  )
  df$x[1:10] <- NA
  res <- suppressWarnings(missr(df, model = TRUE))
  expect_equal(nrow(res$columns), 0)
  expect_false(res$confident)
  expect_true(is.na(res$probability))
})

test_that("missr() isn't confident when missingness bends", {
  set.seed(1)
  n <- 600
  x <- runif(n, 0, 20)
  y <- x + rnorm(n)
  z <- rnorm(n)
  y[x < 8 | runif(n) < 0.3] <- NA
  res <- missr(data.frame(x, z, y), model = TRUE)
  # Missing by design below x = 8, where x predicts y: the case most easily
  # mistaken for MNAR. The best guess may be wrong; it must not be
  # confident, and the score test must say why it is unclear.
  expect_false(res$confident)
  expect_match(res$mar$verdict, "curved way")
  expect_output(print(res, verbose = TRUE), "MNAR or MAR, unclear")
  expect_output(print(res), "missr's check found hints of this")
})

test_that("by default, missr() explains its answer in plain words", {
  res <- missr(companydata)
  out <- capture.output(print(res))
  expect_identical(out[1], "Values can go missing in three ways:")
  expect_true(any(grepl("^  MCAR  Missing completely at random", out)))
  expect_true(any(grepl("^Answer: not pure chance, so not MCAR", out)))
  expect_true(any(grepl("What this means for you:", out, fixed = TRUE)))
  expect_false(any(grepl("Little's test", out, fixed = TRUE)))
  expect_false(any(grepl("p = ", out, fixed = TRUE)))
})

test_that("the findings name the group the gaps follow and say what it means", {
  set.seed(1)
  n <- 300
  group <- factor(sample(c("a", "b"), n, replace = TRUE))
  z <- rnorm(n)
  y <- rnorm(n) + 3 * (group == "b")
  y[runif(n) < ifelse(group == "b", 0.5, 0.05)] <- NA
  res <- missr(data.frame(group, z, y))
  out <- gsub("\\s+", " ", paste(res$findings, collapse = " "))
  expect_match(out, "Whether `y` is missing depends strongly on `group`:")
  expect_match(out, "`group` is \"b\": [0-9]+ of [0-9]+ missing \\([0-9]+%\\)")
  expect_match(out, "So it isn't MCAR")
  expect_match(out, "It fits MAR: something about rows where `group` is \"b\"")
  expect_match(out, "`y` were probably high too")
  expect_match(out, "That fits MNAR as well")
  expect_match(out, "Which is right depends on why `y` is missing")
  expect_output(print(res), "What missr found:")
})

test_that("the findings call evenly spread gaps MCAR-like and keep MNAR open", {
  out <- gsub("\\s+", " ", paste(missr(pollutionlevels)$findings, collapse = " "))
  expect_match(out, "The gaps in `noise` are spread evenly")
  expect_match(out, "That fits MCAR")
  expect_match(out, "No sign of MAR: the gaps don't follow `light`, `visual` or `air`")
  expect_match(out, "missr can't rule out MNAR")
})

test_that("the findings say when two columns go missing together", {
  set.seed(2)
  n <- 200
  x <- rnorm(n)
  a <- rnorm(n)
  b <- rnorm(n)
  gone <- runif(n) < 0.2
  a[gone] <- NA
  b[gone | runif(n) < 0.1] <- NA
  out <- gsub("\\s+", " ", paste(missr(data.frame(x, a, b))$findings, collapse = " "))
  expect_match(out, "Where `a` is missing, `b` always is too.")
})

test_that("the findings are numbered, wrapped lines", {
  f <- missr(companydata)$findings
  expect_match(f[1], "^1\\. ")
  expect_true(all(nchar(f) < 77))
})
