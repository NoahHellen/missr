# Helpers that knock values out of real, complete datasets under a missing
# data mechanism we choose, so the true mechanism is known for certain.
# Used by data-raw/missr_benchmarks.R (the shipped benchmarks) and by
# simulations/mar_size_power.R (the 500-repeat release check).
#
# Sources (all ship with R, no download needed):
#   datasets::quakes   1000 earthquakes off Fiji (Harvard PRIM-H project)
#   MASS::Boston        506 Boston suburbs (Harrison & Rubinfeld 1978)
#   MASS::nlschools    2287 Dutch pupils' language scores (Snijders & Bosker 1999)

benchmark_sources <- function() {
  list(
    quakes = datasets::quakes,
    Boston = MASS::Boston,
    nlschools = nlschools_plain()
  )
}

# nlschools without its 133-level class ID, and with COMB as 0/1.
nlschools_plain <- function() {
  d <- MASS::nlschools[, c("lang", "IQ", "GS", "SES", "COMB")]
  d$COMB <- as.integer(as.character(d$COMB))
  d
}

# The designs: which column(s) get gaps, which fully recorded column drives
# MAR missingness, which fully recorded column is a valid instrument, and what
# fraction goes missing. Each design is run under MCAR, MAR and MNAR.
#
# The instrument is linked to the target but never drives its missingness:
# under MCAR and MNAR nothing but chance or the target does, and under MAR
# the driver is always a different column.
benchmark_designs <- function() {
  list(
    list(source = "quakes", target = "mag", driver = "depth", instrument = "stations", frac = 0.3),
    list(source = "quakes", target = "mag", driver = "long", instrument = "stations", frac = 0.2),
    list(source = "quakes", target = "stations", driver = "depth", instrument = "mag", frac = 0.3),
    list(source = "quakes", target = "stations", driver = "lat", instrument = "mag", frac = 0.4),
    list(source = "Boston", target = "medv", driver = "crim", instrument = "rm", frac = 0.3),
    list(source = "Boston", target = "nox", driver = "tax", instrument = "dis", frac = 0.3),
    list(source = "Boston", target = "lstat", driver = "age", instrument = "medv", frac = 0.25),
    list(
      source = "Boston", target = c("medv", "nox"), driver = c("crim", "tax"),
      instrument = c("rm", "dis"), frac = 0.2
    ),
    list(source = "nlschools", target = "lang", driver = "SES", instrument = "IQ", frac = 0.3),
    list(source = "nlschools", target = "lang", driver = "GS", instrument = "IQ", frac = 0.2)
  )
}

# The instrument argument for mar(), e.g. c(mag = "stations").
design_instrument <- function(design) {
  stats::setNames(design$instrument, design$target)
}

std <- function(x) (x - mean(x)) / stats::sd(x)

# Intercept that makes the expected missing fraction equal `frac`.
calibrate_intercept <- function(lp, frac) {
  stats::uniroot(
    function(a) mean(stats::plogis(a + lp)) - frac,
    interval = c(-30, 30)
  )$root
}

# Remove values from `target` in `data`.
#   MCAR: every row has the same chance of losing its value.
#   MAR:  the chance depends only on the fully recorded column `driver`.
#   MNAR: the chance depends on the target's own value.
# `strength` is the logistic slope per standard deviation.
ampute_column <- function(data, target, mechanism, driver = NULL,
                          frac = 0.3, strength = 2) {
  n <- nrow(data)
  lp <- switch(mechanism,
    MCAR = rep(0, n),
    MAR = strength * std(data[[driver]]),
    MNAR = strength * std(data[[target]]),
    stop("Unknown mechanism: ", mechanism)
  )
  a <- calibrate_intercept(lp, frac)
  miss <- stats::runif(n) < stats::plogis(a + lp)
  data[[target]][miss] <- NA
  data
}

# Build one benchmark dataset from a design. The amputation probabilities are
# computed from the complete data, so a second target's rule never sees the
# first target's gaps.
make_benchmark <- function(design, mechanism, seed, strength = 2) {
  set.seed(seed)
  full <- benchmark_sources()[[design$source]]
  out <- full
  for (k in seq_along(design$target)) {
    amputed <- ampute_column(
      full, design$target[k], mechanism,
      driver = design$driver[k], frac = design$frac, strength = strength
    )
    out[[design$target[k]]] <- amputed[[design$target[k]]]
  }
  out
}

describe_rule <- function(design, mechanism, strength = 2) {
  what <- switch(mechanism,
    MCAR = "every row equally likely",
    MAR = paste0(
      "logistic in ", paste0("`", design$driver, "`", collapse = " / "),
      " (slope ", strength, " per SD)"
    ),
    MNAR = paste0("logistic in the value itself (slope ", strength, " per SD)")
  )
  paste0(
    paste0("`", design$target, "`", collapse = " and "), ": about ",
    round(100 * design$frac), "% missing, ", what
  )
}
