# The likely story: a guess at why the gaps happen, in everyday words.

wage_data <- function(mech = "MAR", n = 1500, seed = 3) {
  set.seed(seed)
  d <- data.frame(
    hours = round(stats::rnorm(n, 40, 8)), age = round(stats::runif(n, 20, 65)),
    female = stats::rbinom(n, 1, 0.5)
  )
  d$wage <- round(1500 + 40 * d$hours + 20 * d$age + stats::rnorm(n, 0, 300))
  p <- if (mech == "MAR") {
    stats::plogis(-4 + 0.12 * (d$hours - 40))
  } else {
    stats::plogis(-3 + 0.01 * (d$wage - mean(d$wage)))
  }
  d$wage[stats::runif(n) < p] <- NA
  d
}

test_that("topics are recognised from names and labels", {
  d <- data.frame(language = 1, wage = 1, agegroup = 1, x = 1, foreign_born = 1)
  attr(d$x, "label") <- "Hours worked per week"
  expect_equal(story_topic(d, "language"), "migration")
  expect_equal(story_topic(d, "wage"), "income")
  expect_equal(story_topic(d, "agegroup"), "age")
  expect_equal(story_topic(d, "x"), "work")
  expect_equal(story_topic(d, "foreign_born"), "migration")
  expect_equal(story_topic(d, "x", labels = c(x = "Shoe size")), "other")
})

test_that("a MAR story names the group with more gaps and a reason", {
  d <- wage_data("MAR")
  attr(d$hours, "label") <- "Hours worked per week"
  s <- story_lines(d, "MAR", "wage")
  text <- paste(s, collapse = " ")
  expect_match(text, "A likely story (a guess", fixed = TRUE)
  expect_match(text, "more common among people with higher hours worked per week (`hours`)", fixed = TRUE)
  expect_match(text, "work long hours")
  expect_match(text, "MNAR. The data can't rule that out.")
  # Backed by tests: says so.
  s2 <- paste(story_lines(d, "MAR", "wage", confident = TRUE), collapse = " ")
  expect_match(s2, "missr's tests found it isn't that.")
})

test_that("an MNAR story also gives the MAR story when the gaps follow a column", {
  d <- wage_data("MAR")
  s <- paste(story_lines(d, "MNAR", "wage", labels = c(wage = "Monthly wage")), collapse = " ")
  expect_match(s, "People with high incomes often prefer not to say")
  expect_match(s, "But the gaps also follow `hours`")
  expect_match(s, "it is MAR instead")
})

test_that("an MCAR story is about chance, and none without an answer", {
  s <- paste(story_lines(pollutionlevels, "MCAR", "all"), collapse = " ")
  expect_match(s, "The gaps look like chance")
  expect_length(story_lines(pollutionlevels, NA_character_, "x"), 0)
})

test_that("value labels are used for the group", {
  set.seed(4)
  n <- 2000
  d <- data.frame(ft = stats::rbinom(n, 1, 0.5), z = stats::rnorm(n))
  d$y <- stats::rnorm(n)
  d$y[stats::runif(n) < ifelse(d$ft == 1, 0.15, 0.02)] <- NA
  attr(d$ft, "label") <- "Do you work full time?"
  attr(d$ft, "labels") <- c(No = 0, Yes = 1)
  s <- paste(story_lines(d, "MAR", "y"), collapse = " ")
  expect_match(s, "people who answered \"Yes\" to \"Do you work full time?\" (`ft`)", fixed = TRUE)
})

test_that("missr() returns the story and prints it", {
  d <- wage_data("MAR")
  res <- suppressWarnings(missr(d, model = TRUE, labels = c(wage = "Monthly wage")))
  expect_true(length(res$story) > 0)
  out <- capture.output(print(res))
  expect_true("A likely story (a guess from the patterns, not a finding):" %in% out)
  out_v <- capture.output(print(res, verbose = TRUE))
  expect_true("A likely story (a guess from the patterns, not a finding):" %in% out_v)
  expect_error(missr(d, labels = c(nope = "x")), "`labels` must be")
  expect_error(missr(d, labels = "Monthly wage"), "`labels` must be")
})

test_that("without labels, the story says how to add them", {
  d <- wage_data("MAR")
  text <- paste(story_lines(d, "MAR", "wage"), collapse = " ")
  expect_match(text, "Tip: this story would be clearer")
  expect_match(text, 'labels = c(hours = "...", wage = "...")', fixed = TRUE)
  expect_match(text, "haven::read_sav()", fixed = TRUE)
  # Labels for every column the story names: no tip.
  full <- story_lines(d, "MAR", "wage", labels = c(wage = "Monthly wage", hours = "Hours worked"))
  expect_false(any(grepl("Tip:", full)))
  # Names that aren't valid R names are quoted in the example.
  d2 <- d
  names(d2)[names(d2) == "hours"] <- "hours worked"
  text2 <- paste(story_lines(d2, "MAR", "wage"), collapse = " ")
  expect_match(text2, "`hours worked` = \"...\"", fixed = TRUE)
})
