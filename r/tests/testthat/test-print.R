# The plain print-out (explain.R), its findings (findings.R) and the
# verbose print-out of missr().

flat <- function(x) gsub("\\s+", " ", paste(x, collapse = " "))

test_that("the plain answer covers every case", {
  x <- list(mar = list(overall = tibble::tibble(driven_by = "y")))
  expect_match(plain_answer("MCAR", x), "^Answer: MCAR")
  expect_match(plain_answer("MAR", x), "^Answer: MAR")
  expect_match(plain_answer("MNAR", x), "^Answer: MNAR in `y`")
  expect_match(plain_answer("not_mcar", x), "^Answer: not pure chance")
  expect_match(plain_answer("looks_mcar", x), "^Answer: probably pure chance")
  expect_match(plain_answer("low_power", x), "^Answer: can't tell yet")
  expect_match(plain_answer("no_little", x), "^Answer: can't tell\\.")
})

test_that("the plain advice covers every case", {
  expect_match(plain_advice("MCAR"), "^Dropping the rows")
  expect_identical(plain_advice("looks_mcar"), plain_advice("MCAR"))
  expect_match(plain_advice("MAR"), "multiple imputation")
  expect_match(plain_advice("MNAR"), "sensitivity analysis")
  expect_match(plain_advice("not_mcar"), "In case it is MNAR")
  expect_match(plain_advice("low_power"), "^Think about why")
  expect_identical(plain_advice("no_little"), plain_advice("low_power"))
})

test_that("the plain notes translate every reason a check can't run", {
  expect_match(plain_note(NA), "could not be run")
  expect_match(
    plain_note("no fully recorded columns to compare against"),
    "every column has gaps"
  )
  expect_match(
    plain_note(paste(
      "the fully recorded columns separate missing from recorded rows",
      "(almost) perfectly"
    )),
    "predict almost exactly"
  )
  expect_match(
    plain_note(paste(
      "the score test has no information here (it needs fully recorded",
      "numeric columns that predict this column)"
    )),
    "don't predict these values"
  )
  expect_match(plain_note("fewer than 5 missing values"), "fewer than 5")
  expect_match(plain_note("too few recorded values"), "too few recorded")
  expect_match(plain_note("the recorded values are all the same"), "all the same")
  expect_match(plain_note("the score test needs a numeric column"), "only works on numbers")
  expect_identical(plain_note("something else"), "something else.")
})

fake_columns <- function(likely, MCAR, MAR, MNAR) {
  tibble::tibble(
    variable = paste0("v", seq_along(likely)), likely = likely,
    MCAR = MCAR, MAR = MAR, MNAR = MNAR, reason = NA_character_
  )
}

test_that("the per-column lines list a few columns and summarise many", {
  one <- fake_columns("MCAR", 0.9, 0.05, 0.05)
  expect_null(plain_per_column(one))

  two <- fake_columns(c("MCAR", "MNAR"), c(0.9, 0.1), c(0.05, 0.3), c(0.05, 0.6))
  out <- plain_per_column(two)
  expect_identical(out[2], "Per column:")
  expect_identical(out[3], "  `v1`: MCAR 90%, MAR 5%, MNAR 5%")
  expect_identical(out[4], "  `v2`: MNAR 60%, MAR 30%, MCAR 10%")

  many <- fake_columns(
    c("MAR", rep("MCAR", 7)),
    c(0.1, seq(0.7, 0.9, length.out = 7)), c(0.8, rep(0.1, 7)), 0.1
  )
  out <- plain_per_column(many)
  expect_length(out, 4)
  expect_match(out[3], "^  `v1`: MAR 80%")
  expect_identical(out[4], "  The other 7 columns: most likely MCAR (70% to 90%)")

  calm <- fake_columns(rep("MCAR", 7), seq(0.7, 0.9, length.out = 7), 0.1, 0.1)
  expect_identical(
    plain_per_column(calm)[3],
    "  All 7 columns: most likely MCAR (70% to 90%)"
  )
})

test_that("the best guess says how sure it is and names a close runner-up", {
  wrap <- function(s, indent = 0) strwrap(s, width = 76, indent = indent)
  guess <- function(mechanism, prob, cols) {
    flat(plain_guess(list(
      confident = FALSE, mechanism = mechanism, probability = prob,
      columns = cols
    ), wrap))
  }
  cols <- fake_columns(c("MCAR", "MAR"), c(0.9, 0.05), c(0.05, 0.85), c(0.05, 0.1))
  expect_match(guess("MAR", 0.85, cols), "Best guess: most likely MAR \\(85% likely\\)")
  expect_match(guess("MAR", 0.85, cols), "the gaps in `v2` seem to depend on other")
  expect_no_match(guess("MAR", 0.85, cols), "also possible")

  cols <- fake_columns("MCAR", 0.7, 0.2, 0.1)
  expect_match(guess("MCAR", 0.7, cols), "probably MCAR \\(70% likely\\): the gaps look like pure chance")

  cols <- fake_columns("MNAR", 0.1, 0.4, 0.5)
  out <- guess("MNAR", 0.5, cols)
  expect_match(out, "leaning towards MNAR \\(50% likely\\)")
  expect_match(out, "whether a value of `v1` is missing seems to depend on the value itself")
  expect_match(out, "MAR is also possible \\(40%\\)")

  expect_null(plain_guess(list(confident = TRUE), wrap))
})

test_that("the plain print-out says when there is nothing to describe", {
  res <- missr(pollutionlevels)
  res$findings <- character(0)
  expect_output(print(res), "Nothing to describe.")
})

test_that("the verbose step summaries cover every case", {
  expect_identical(step_summary_mcar(list(p_value = NA_real_)), "could not test")
  expect_match(
    step_summary_mcar(list(p_value = 0.5, power = 0.3, alpha = 0.01)),
    "^no difference found, too little data \\(p = 0.5, power 30%\\)"
  )
  expect_identical(
    step_summary_mcar(list(p_value = 0.5, power = 0.9, alpha = 0.01)),
    "no difference found (p = 0.5, power 90%)"
  )
  expect_identical(
    step_summary_link(list(link = tibble::tibble(p_adjusted = NA_real_))),
    "could not test"
  )
  expect_match(
    step_summary_link(list(link = tibble::tibble(p_adjusted = 0.5), alpha = 0.01)),
    "^none found"
  )
  summary_mar <- function(result) {
    step_summary_mar(list(
      overall = tibble::tibble(result = result),
      tests = tibble::tibble(p_adjusted = 0.2)
    ))
  }
  expect_match(summary_mar("evidence_of_mnar"), "^evidence of MNAR")
  expect_match(summary_mar("no_evidence_of_mnar"), "^no evidence of MNAR, not ruled out")
  expect_match(summary_mar("mnar_ruled_out"), "^MNAR ruled out")
  expect_match(summary_mar("mnar_or_mar"), "^MNAR or MAR, unclear")
  expect_identical(summary_mar("not_testable"), "could not test")
})

test_that("the verbose print-out suggests model = TRUE when not confident", {
  out <- capture.output(print(missr(companydata), verbose = TRUE))
  expect_true(any(out == model_hint_text))
})

test_that("missr() finds nothing to describe in data without gaps", {
  expect_identical(findings_lines(testscores, NULL, NULL, 0.01), character(0))
})

test_that("the findings follow a numeric column, up or down", {
  set.seed(3)
  n <- 400
  x <- rnorm(n)
  z <- rnorm(n)
  y <- -2 * x + rnorm(n)
  y[runif(n) < plogis(-1 + 2 * x)] <- NA
  out <- flat(missr(data.frame(x, z, y))$findings)
  expect_match(out, "`y` is missing more often where `x` is higher")
  expect_match(out, "So it isn't MCAR: pure chance wouldn't make the gaps follow `x`")
  expect_match(out, "where `x` is higher, `y` tends to be lower")
  expect_match(out, "missing values of `y` were probably low")
  expect_match(out, "because of higher `x` \\(MAR\\), or because the values were low")
})

test_that("the findings note when the gaps follow a column that can't say how", {
  set.seed(4)
  n <- 400
  x <- rnorm(n)
  y <- rnorm(n)
  y[runif(n) < plogis(-1 + 2 * x)] <- NA
  out <- flat(missr(data.frame(x, y))$findings)
  expect_match(out, "`y` is missing more often where `x` is higher")
  expect_match(out, "It could still be MNAR, if the values of `y` themselves decide")
})

test_that("the findings handle gaps tied to one level or to another column's gaps", {
  set.seed(5)
  n <- 300
  g <- sample(c("a", "b", "c"), n, replace = TRUE)
  z <- rnorm(n)
  y <- rnorm(n)
  y[g == "c" & runif(n) < 0.6] <- NA
  out <- flat(suppressWarnings(missr(data.frame(g, z, y)))$findings)
  expect_match(out, "`y` is missing only where `g` is \"c\" \\([0-9]+ of [0-9]+ rows\\), and never otherwise")
  expect_match(out, "pure chance would spread the gaps over all rows")

  # A categorical column whose own gaps decide the other's.
  set.seed(6)
  g <- sample(c("a", "b"), n, replace = TRUE)
  g[runif(n) < 0.3] <- NA
  w <- rnorm(n)
  y <- rnorm(n)
  y[is.na(g) & runif(n) < 0.5] <- NA
  out <- flat(findings_lines(
    data.frame(g, w, y), list(p_value = 0.5, power = 0.9),
    list(tests = tibble::tibble(
      variable = character(), conclusion = character(), note = character()
    )),
    0.01
  ))
  expect_match(out, "`y` is missing only where `g` is also missing")
  expect_match(out, "whatever stops `g` being recorded may stop `y` too")
})

test_that("the findings say when two columns are always missing together", {
  set.seed(7)
  n <- 200
  x <- rnorm(n)
  a <- rnorm(n)
  b <- rnorm(n)
  gone <- runif(n) < 0.2
  a[gone] <- NA
  b[gone] <- NA
  out <- flat(missr(data.frame(x, a, b))$findings)
  expect_match(out, "`b` and `a` are always missing together.")
})

test_that("the findings summarise columns beyond the first few that follow others", {
  set.seed(8)
  n <- 400
  d <- data.frame(x = rnorm(n))
  for (v in paste0("y", 1:5)) {
    d[[v]] <- rnorm(n)
    d[[v]][runif(n) < plogis(-1 + 3 * d$x)] <- NA
  }
  out <- flat(missr(d)$findings)
  expect_match(out, "The gaps in `y4` and `y5` also follow other columns.")
})

test_that("the findings describe several evenly spread columns together", {
  set.seed(9)
  n <- 500
  d <- data.frame(a = rnorm(n), b = rnorm(n), c = rnorm(n))
  for (v in names(d)) d[[v]][sample(n, 50)] <- NA
  out <- flat(missr(d)$findings)
  expect_match(out, "The gaps are spread evenly. About 10% of each column is missing")
  expect_match(out, "No sign of MAR: the gaps don't follow any of the other columns")
  expect_match(out, "missr can't rule out MNAR\\.")
  expect_match(out, "missr can't check for MNAR: every column has gaps")
})

test_that("the findings flag rows with gaps that differ without one clear cause", {
  set.seed(10)
  n <- 600
  x1 <- rnorm(n)
  x2 <- rnorm(n)
  y <- rnorm(n)
  y[runif(n) < plogis(-2 + 1.2 * x1 + 1.2 * x2)] <- NA
  mcar_res <- list(p_value = 0.5, power = 0.9)
  mar_res <- list(tests = tibble::tibble(
    variable = "y", conclusion = "MNAR ruled out"
  ))
  items <- even_items("y", data.frame(x1, x2, y), mcar_res, mar_res, 0.01)
  out <- flat(format_items(items))
  expect_match(out, "don't clearly follow any one column")
  expect_match(out, "But missr's instrument check ruled MNAR out.")
})

test_that("mnar_status() covers every conclusion", {
  status <- function(conclusion, note = NA_character_, what = "this") {
    mnar_status("y", list(tests = tibble::tibble(
      variable = "y", conclusion = conclusion, note = note
    )), what)
  }
  expect_match(status("Evidence of MNAR"), "confirms MNAR")
  expect_match(status("MNAR ruled out"), "ruled MNAR out")
  expect_match(status("MNAR or MAR"), "found hints of this")
  expect_match(status("No evidence of MNAR", what = "MNAR"), "found no sign of MNAR")
  expect_match(
    status("Not testable", "fewer than 5 missing values"),
    "^missr can't check which: there are fewer than 5"
  )
  expect_match(status("Not testable", what = "MNAR"), "^missr can't check for MNAR:")
})

test_that("small helpers format lists and averages", {
  expect_identical(and_list(c("a", "b", "c")), "a, b and c")
  expect_identical(or_list("a"), "a")
  expect_identical(backtick_some(letters[1:6]), "`a`, `b`, `c` and 3 more columns")
  expect_identical(fmt_avg(1234.56), "1,234.6")
  expect_identical(fmt_avg(0.01234), "0.012")
  expect_identical(fmt_group("g", NA), "`g` is missing")
  expect_identical(fmt_group("g", "a"), "`g` is \"a\"")
})
