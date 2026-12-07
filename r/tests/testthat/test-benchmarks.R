# Gate A: the functions must get the shipped benchmark datasets right.
# Each benchmark is real data from R with values removed by a known rule,
# so the true mechanism is certain (see ?missr_benchmarks).
#
# missr only names a mechanism when it is confident, so the rules are:
# confident answers must (almost) never be wrong, and with an instrument
# most benchmarks must get a confident answer. A correct test at
# alpha = 0.01 still wrongly rejects about 1 in 100 datasets where the null
# hypothesis is true, so the rules allow one wrong answer.

mar_results <- function(b, with_instrument) {
  unlist(Map(function(d, inst) {
    mar(d, instrument = if (with_instrument) inst)$overall$result
  }, b$data, b$instrument))
}
# The mechanism missr() names with confidence (NA when it only guesses).
missr_mechanisms <- function(b, with_instrument) {
  unlist(Map(function(d, inst) {
    res <- suppressWarnings(missr(d, instrument = if (with_instrument) inst))
    if (res$confident) res$mechanism else NA_character_
  }, b$data, b$instrument))
}
# missr()'s answer with the learned model, confident or a best guess.
missr_guesses <- function(b, with_instrument) {
  unlist(Map(function(d, inst) {
    suppressWarnings(missr(d,
      instrument = if (with_instrument) inst, model = TRUE
    ))$mechanism
  }, b$data, b$instrument))
}
flagged_not_mcar <- function(d) {
  res <- suppressWarnings(mcar(d))
  res$p_value < res$alpha
}
wrong_label <- function(b, wrong) {
  paste("Wrong confident answers:", paste(b$id[wrong], collapse = ", "))
}

test_that("missr_benchmarks has 20 datasets of each mechanism", {
  expect_equal(nrow(missr_benchmarks), 60)
  expect_equal(
    as.vector(table(missr_benchmarks$mechanism)[c("MCAR", "MAR", "MNAR")]),
    c(20, 20, 20)
  )
  expect_true(all(vapply(missr_benchmarks$data, anyNA, logical(1))))
})

test_that("each benchmark names a valid instrument", {
  ok <- unlist(Map(function(d, inst) {
    all(names(inst) %in% names(d)[colSums(is.na(d)) > 0]) &&
      all(inst %in% names(d)[colSums(is.na(d)) == 0])
  }, missr_benchmarks$data, missr_benchmarks$instrument))
  expect_true(all(ok))
})

test_that("with instruments, missr() is almost never confidently wrong", {
  testthat::skip_on_cran()
  b <- missr_benchmarks
  got <- missr_mechanisms(b, with_instrument = TRUE)
  wrong <- !is.na(got) & got != b$mechanism
  expect_lte(sum(wrong), 1, label = wrong_label(b, wrong))
})

test_that("with instruments, missr() gives most benchmarks a confident answer", {
  # Reported in the docs. The rest say they can't tell: their instrument
  # test has too little power to rule MNAR out.
  testthat::skip_on_cran()
  b <- missr_benchmarks
  got <- missr_mechanisms(b, with_instrument = TRUE)
  right <- !is.na(got) & got == b$mechanism
  expect_gte(sum(right[b$mechanism == "MNAR"]), 16)
  expect_gte(sum(right[b$mechanism == "MAR"]), 9)
  expect_gte(sum(right[b$mechanism == "MCAR"]), 9)
})

test_that("without instruments, missr() is never confident", {
  # Telling MAR from MNAR for certain, and confirming MCAR, needs an
  # instrument.
  testthat::skip_on_cran()
  got <- missr_mechanisms(missr_benchmarks, with_instrument = FALSE)
  expect_true(all(is.na(got)))
})

test_that("without instruments, missr(model = TRUE)'s best guess gets most benchmarks right", {
  # Reported in the docs and NEWS (59 of 60 when the model was trained).
  testthat::skip_on_cran()
  b <- missr_benchmarks
  got <- missr_guesses(b, with_instrument = FALSE)
  right <- got == b$mechanism
  for (m in c("MCAR", "MAR", "MNAR")) {
    expect_gte(sum(right[b$mechanism == m]), 17, label = paste(m, "right"))
  }
})

test_that("with instruments, mar() finds MNAR only where it is", {
  testthat::skip_on_cran()
  b <- missr_benchmarks
  got <- mar_results(b, with_instrument = TRUE)
  mnar_found <- got == "evidence_of_mnar"
  wrong <- mnar_found & b$mechanism != "MNAR"
  expect_lte(sum(wrong), 1, label = wrong_label(b, wrong))
  expect_gte(sum(mnar_found & b$mechanism == "MNAR"), 16)
  # Ruling MNAR out on an MNAR benchmark would be a wrong confident answer.
  wrong <- got == "mnar_ruled_out" & b$mechanism == "MNAR"
  expect_false(any(wrong), label = wrong_label(b, wrong))
})

test_that("without instruments, mar() never claims MNAR", {
  # The score test alone only raises "MNAR or MAR".
  testthat::skip_on_cran()
  got <- mar_results(missr_benchmarks, with_instrument = FALSE)
  expect_false(any(got %in% c("evidence_of_mnar", "mnar_ruled_out")))
})

test_that("mcar() flags at most 1 of the 20 MCAR benchmarks", {
  testthat::skip_on_cran()
  mcar_sets <- missr_benchmarks[missr_benchmarks$mechanism == "MCAR", ]
  flagged <- vapply(mcar_sets$data, flagged_not_mcar, logical(1))
  expect_lte(sum(flagged), 1, label = paste(
    "MCAR benchmarks flagged as not MCAR:",
    paste(mcar_sets$id[flagged], collapse = ", ")
  ))
})

test_that("mcar() flags every MAR and MNAR benchmark", {
  testthat::skip_on_cran()
  other <- missr_benchmarks[missr_benchmarks$mechanism != "MCAR", ]
  flagged <- vapply(other$data, flagged_not_mcar, logical(1))
  expect_true(all(flagged), label = paste(
    "MAR/MNAR benchmarks missed by mcar():",
    paste(other$id[!flagged], collapse = ", ")
  ))
})

test_that("the example datasets come out as labelled", {
  testthat::skip_on_cran()
  mnar_found <- function(d, instrument = NULL) {
    mar(d, instrument = instrument)$overall$result == "evidence_of_mnar"
  }
  # MCAR examples
  expect_false(flagged_not_mcar(pollutionlevels))
  expect_false(mnar_found(pollutionlevels))
  expect_false(mnar_found(animalhealth))
  # MAR example: Little's test alone misses it at alpha = 0.01, but its
  # gaps follow a recorded column, so missr() says it is not MCAR.
  res <- suppressWarnings(missr(healthcheck, model = TRUE))
  expect_true(res$mechanism %in% c("MAR", "MNAR"))
  expect_equal(res$columns$MCAR, 0)
  expect_false(mnar_found(healthcheck))
  # MNAR example
  expect_true(flagged_not_mcar(companydata))
  expect_true(mnar_found(
    companydata,
    instrument = c(employees = "employees_last_year")
  ))
})
