# A made-up questionnaire: skip logic, Likert scales, a category question
# and more columns with gaps than the learned model was trained on. All
# gaps are MAR (on bg1 and bg2) or questions not asked, so the right answer
# is "not MCAR", with no column called MNAR.

make_questionnaire_test <- function(n = 3000, seed = 11) {
  set.seed(seed)
  trait <- stats::rnorm(n)
  yes_no <- function(p, w = 0.6) {
    as.numeric(stats::runif(n) < stats::plogis(stats::qlogis(p) + w * trait))
  }
  d <- data.frame(bg1 = yes_no(0.5, 0), bg2 = yes_no(0.4, 0))
  for (j in 1:10) d[[paste0("c", j)]] <- yes_no(stats::runif(1, 0.2, 0.6))
  d$filter <- yes_no(0.55)
  gaps <- function(rate) {
    eta <- stats::qlogis(rate) + 1.5 * d$bg1 - 1.2 * d$bg2
    stats::runif(n) < stats::plogis(eta - mean(eta) + stats::qlogis(rate))
  }
  # Asked only when `filter` is 1.
  for (j in 1:4) {
    x <- yes_no(0.4)
    x[d$filter == 0] <- NA
    x[gaps(0.05) & d$filter == 1] <- NA
    d[[paste0("s", j)]] <- x
  }
  # Likert questions (ordered) and plain yes/no questions.
  for (j in 1:3) {
    x <- factor(cut(0.6 * trait + stats::rnorm(n), c(-Inf, -1, 0, 1, Inf),
      labels = c("never", "sometimes", "often", "always")
    ), ordered = TRUE)
    x[gaps(0.06)] <- NA
    d[[paste0("l", j)]] <- x
  }
  for (j in 1:2) {
    x <- yes_no(0.5)
    x[gaps(0.06)] <- NA
    d[[paste0("q", j)]] <- x
  }
  # A category question with no order.
  x <- factor(sample(c("work", "study", "other"), n, TRUE))
  x[gaps(0.05)] <- NA
  d$activity <- x
  d
}

test_that("a large questionnaire is tested and guessed from pieces", {
  skip_on_cran()
  d <- make_questionnaire_test()
  res <- suppressWarnings(missr(d, model = TRUE))

  # The skip rule is found, and every question with gaps is tested.
  skips <- res$mar$skips
  expect_setequal(skips$variable, paste0("s", 1:4))
  expect_equal(unique(skips$asked_when), "`filter` is 1")
  tests <- res$mar$tests
  expect_false(any(tests$conclusion == "Not testable"))
  expect_false(any(tests$conclusion %in% c("Evidence of MNAR", "MNAR or MAR")))

  # More columns with gaps than the main model handles: guessed from pieces,
  # leaning towards MAR, no column called MNAR.
  expect_false(res$confident)
  expect_equal(res$mechanism, "MAR")
  expect_match(res$verdict, "^Leaning towards MAR")
  expect_false(any(res$columns$likely == "MNAR"))
  text <- paste(res$assumptions, collapse = " ")
  expect_match(text, "Questions not asked")
  expect_match(text, "Best guess from pieces")
  expect_match(text, "MNAR only when clear")

  # A story naming what the gaps follow, and a tip to add labels.
  story <- paste(res$story, collapse = " ")
  expect_match(story, "`bg1`|`bg2`")
  expect_match(story, "Tip: this story would be clearer")

  out <- capture.output(print(res))
  expect_true("What missr assumed about your data:" %in% out)
  expect_lt(length(out), 150)
})

test_that("pieces give the same answer every time and leave the seed alone", {
  skip_on_cran()
  d <- make_questionnaire_test(n = 2500)
  d <- d[c("bg1", "bg2", paste0("c", 1:10), "q1", "l1")]
  set.seed(1)
  before <- stats::runif(1)
  set.seed(1)
  p1 <- pieces_mechanism(d)
  after <- stats::runif(1)
  expect_equal(before, after)
  expect_equal(pieces_mechanism(d), p1)
  expect_setequal(rownames(p1), c("q1", "l1"))
  expect_equal(unname(rowSums(p1)), rep(1, 2), tolerance = 1e-8)
  expect_length(attr(p1, "spread"), 2)
})
