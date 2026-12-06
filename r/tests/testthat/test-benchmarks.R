# Gate A: the functions must get the shipped benchmark datasets right.
# Each benchmark is real data from R with values removed by a known rule,
# so the true mechanism is certain (see ?missr_benchmarks).
#
# A correct test at alpha = 0.05 still wrongly flags about 1 in 20 datasets
# where the null hypothesis is true, so the rules allow that much.

flagged_mnar <- function(d, instrument = NULL) {
  mar(d, instrument = instrument)$overall$result == "evidence_of_mnar"
}
mar_results <- function(b, with_instrument) {
  unlist(Map(function(d, inst) {
    mar(d, instrument = if (with_instrument) inst)$overall$result
  }, b$data, b$instrument))
}
# On MCAR/MAR data, "MNAR or MAR" counts against the check too: it should
# say "no evidence of MNAR".
flag_all <- function(b, with_instrument) {
  mar_results(b, with_instrument) %in% c("evidence_of_mnar", "mnar_or_mar")
}
flagged_not_mcar <- function(d) suppressWarnings(mcar(d))$p_value < 0.05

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

test_that("with instruments, mar() flags at most 2 of 40 MCAR/MAR benchmarks", {
  testthat::skip_on_cran()
  null <- missr_benchmarks[missr_benchmarks$mechanism != "MNAR", ]
  flagged <- flag_all(null, with_instrument = TRUE)
  expect_lte(sum(flagged), 2, label = paste(
    "MCAR/MAR benchmarks flagged as MNAR:",
    paste(null$id[flagged], collapse = ", ")
  ))
})

test_that("with instruments, mar() never calls an MNAR benchmark MAR", {
  # Two MNAR benchmarks are caught only by the score test, and their
  # missingness bends with the fully recorded columns, so the honest answer
  # there is "MNAR or MAR". Every other one must be flagged as MNAR.
  testthat::skip_on_cran()
  mnar_sets <- missr_benchmarks[missr_benchmarks$mechanism == "MNAR", ]
  got <- mar_results(mnar_sets, with_instrument = TRUE)
  missed <- !got %in% c("evidence_of_mnar", "mnar_or_mar")
  expect_false(any(missed), label = paste(
    "MNAR benchmarks missed:",
    paste(mnar_sets$id[missed], collapse = ", ")
  ))
  expect_gte(sum(got == "evidence_of_mnar"), 18)
})

test_that("without instruments, mar() raises MNAR on about half the MNAR", {
  # Clear evidence or "MNAR or MAR". Reported in the docs.
  testthat::skip_on_cran()
  mnar_sets <- missr_benchmarks[missr_benchmarks$mechanism == "MNAR", ]
  got <- mar_results(mnar_sets, with_instrument = FALSE)
  expect_gte(sum(got %in% c("evidence_of_mnar", "mnar_or_mar")), 10)
})

test_that("without instruments, mar() still flags at most 2 of 40 MCAR/MAR", {
  # Without an instrument the check misses some MNAR (about half in these
  # benchmarks), which is reported in the docs rather than gated. False
  # alarms must stay rare either way.
  testthat::skip_on_cran()
  null <- missr_benchmarks[missr_benchmarks$mechanism != "MNAR", ]
  flagged <- flag_all(null, with_instrument = FALSE)
  expect_lte(sum(flagged), 2, label = paste(
    "MCAR/MAR benchmarks flagged as MNAR:",
    paste(null$id[flagged], collapse = ", ")
  ))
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
  # MCAR examples
  expect_false(flagged_not_mcar(pollutionlevels))
  expect_false(flagged_mnar(pollutionlevels))
  expect_false(flagged_mnar(animalhealth))
  # MAR example
  expect_true(flagged_not_mcar(healthcheck))
  expect_false(flagged_mnar(healthcheck))
  # MNAR example
  expect_true(flagged_not_mcar(companydata))
  expect_true(flagged_mnar(
    companydata,
    instrument = c(employees = "employees_last_year")
  ))
})

# missr() combines mcar() and mar(), so a dataset can be misclassified by
# either test. With instruments, the tolerances above allow at most
# 1 (mcar) + 2 (mar) = 3 wrong answers on the 40 MCAR/MAR benchmarks.
missr_mechanisms <- function(b, with_instrument) {
  unlist(Map(function(d, inst) {
    suppressWarnings(missr(d, instrument = if (with_instrument) inst))$mechanism
  }, b$data, b$instrument))
}

test_that("with instruments, missr() gets at most 3 of 40 MCAR/MAR wrong", {
  testthat::skip_on_cran()
  null <- missr_benchmarks[missr_benchmarks$mechanism != "MNAR", ]
  got <- missr_mechanisms(null, with_instrument = TRUE)
  wrong <- is.na(got) | got != null$mechanism
  expect_lte(sum(wrong), 3, label = paste(
    "MCAR/MAR benchmarks misclassified by missr():",
    paste(null$id[wrong], collapse = ", ")
  ))
})

test_that("with instruments, missr() never labels an MNAR benchmark MCAR or MAR", {
  # NA means "MNAR or MAR, unclear" here (see the mar() gate above).
  testthat::skip_on_cran()
  mnar_sets <- missr_benchmarks[missr_benchmarks$mechanism == "MNAR", ]
  got <- missr_mechanisms(mnar_sets, with_instrument = TRUE)
  wrong <- got %in% c("MCAR", "MAR")
  expect_false(any(wrong), label = paste(
    "MNAR benchmarks labelled MCAR or MAR by missr():",
    paste(mnar_sets$id[wrong], collapse = ", ")
  ))
  expect_gte(sum(got %in% "MNAR"), 18)
})
