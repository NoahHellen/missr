# Gate B: the 500-repeat release check. Not shipped (see .Rbuildignore).
#
# For each benchmark design and mechanism, build 500 fresh datasets with
# different random gaps, run mar() on each (with and without the design's
# instrument), and count how often it says "Evidence of MNAR".
#   * MCAR / MAR: PASS if the rate is at most 7.5%. A test at alpha = 0.05
#     should be near 5%; with an instrument the two tests are Holm-adjusted
#     together, so the rate can sit a little below 5%.
#   * Strong MNAR with the instrument: PASS if the rate is at least 95%.
#   * Strong MNAR without an instrument, and weak MNAR: reported only.
#
# Run from the package root:  Rscript simulations/mar_size_power.R [reps]

suppressPackageStartupMessages(pkgload::load_all(quiet = TRUE))
source("data-raw/benchmark_generators.R")

args <- commandArgs(trailingOnly = TRUE)
reps <- if (length(args)) as.integer(args[1]) else 500

designs <- benchmark_designs()
settings <- list(
  list(mechanism = "MCAR", strength = 2, rule = "size"),
  list(mechanism = "MAR", strength = 2, rule = "size"),
  list(mechanism = "MNAR", strength = 2, rule = "power"),
  list(mechanism = "MNAR", strength = 0.5, rule = "report")
)

flag_rates <- function(design, setting, seed0) {
  inst <- design_instrument(design)
  flags <- vapply(seq_len(reps), function(r) {
    d <- make_benchmark(design, setting$mechanism, seed0 + r, setting$strength)
    c(
      without = mar(d)$overall$result == "evidence_of_mnar",
      with = mar(d, instrument = inst)$overall$result == "evidence_of_mnar"
    )
  }, logical(2))
  rowMeans(flags)
}

rows <- list()
for (s in seq_along(settings)) {
  for (k in seq_along(designs)) {
    st <- settings[[s]]
    rates <- flag_rates(designs[[k]], st, seed0 = 1e6 * s + 1e4 * k)
    for (inst in c("without", "with")) {
      rule <- if (st$rule == "size") "size" else if (st$rule == "power" && inst == "with") "power" else "report"
      rate <- rates[[inst]]
      pass <- switch(rule,
        size = rate <= 0.075,
        power = rate >= 0.95,
        report = NA
      )
      rows[[length(rows) + 1]] <- data.frame(
        mechanism = st$mechanism, strength = st$strength, instrument = inst,
        design = describe_rule(designs[[k]], st$mechanism, st$strength),
        source = designs[[k]]$source, flag_rate = rate, pass = pass
      )
      message(sprintf(
        "%-5s s=%.1f %-7s %-9s %-55s %5.1f%%  %s",
        st$mechanism, st$strength, inst, designs[[k]]$source,
        substr(describe_rule(designs[[k]], st$mechanism, st$strength), 1, 55),
        100 * rate, if (is.na(pass)) "(report)" else if (pass) "PASS" else "FAIL"
      ))
    }
  }
}

# Two textbook checks from Wang, Lu & Liu (2023), Example 1 with c1 = 0
# (MAR, expected about 5%) and c1 = 0.5 (MNAR, the paper reports 92%).
# Z is the paper's instrument.
wang_example <- function(c1, n = 1000) {
  z <- stats::rnorm(n)
  u <- stats::rnorm(n, 1 - z)
  y <- stats::rnorm(n, 1 + u + 0.5 * z)
  c0 <- if (c1 == 0) 0.65 else -0.04 # Table 1 of the paper, c2 = 0.25
  d <- stats::runif(n) < stats::pnorm(c0 + c1 * y + 0.25 * u)
  y[!d] <- NA
  data.frame(y = y, u = u, z = z)
}
for (c1 in c(0, 0.5)) {
  set.seed(42 + 100 * c1)
  rate <- mean(replicate(reps, {
    mar(wang_example(c1), instrument = c(y = "z"))$overall$result == "evidence_of_mnar"
  }))
  pass <- if (c1 == 0) rate <= 0.075 else rate >= 0.85
  rows[[length(rows) + 1]] <- data.frame(
    mechanism = if (c1 == 0) "MAR" else "MNAR", strength = c1, instrument = "with",
    design = "Wang, Lu & Liu (2023) Example 1, w(y) = y, c2 = 0.25",
    source = "simulated", flag_rate = rate, pass = pass
  )
  message(sprintf(
    "Wang Example 1, c1 = %.1f: %5.1f%%  %s", c1, 100 * rate,
    if (pass) "PASS" else "FAIL"
  ))
}

results <- do.call(rbind, rows)
dir.create("simulations/results", showWarnings = FALSE)
utils::write.csv(
  results, sprintf("simulations/results/mar_size_power_%s.csv", Sys.Date()),
  row.names = FALSE
)

failed <- results[!is.na(results$pass) & !results$pass, ]
if (nrow(failed) > 0) {
  message("\nGATE B FAILED for ", nrow(failed), " setting(s).")
  quit(status = 1)
}
message("\nGATE B PASSED (", reps, " repeats per setting).")
