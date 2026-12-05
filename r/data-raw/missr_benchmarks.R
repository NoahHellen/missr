# Builds `missr_benchmarks`: 60 datasets with a known missing data mechanism
# (20 MCAR, 20 MAR, 20 MNAR). Each comes from a real, complete dataset that
# ships with R, with values removed by a rule we chose. See
# data-raw/benchmark_generators.R for the sources and rules.
#
# Requires MASS (a recommended package that ships with R).

source("data-raw/benchmark_generators.R")

designs <- benchmark_designs()
mechanisms <- c("MCAR", "MAR", "MNAR")
reps <- 2

rows <- list()
for (m in seq_along(mechanisms)) {
  for (d in seq_along(designs)) {
    for (r in seq_len(reps)) {
      design <- designs[[d]]
      mech <- mechanisms[m]
      seed <- 20261205 + 1000 * m + 10 * d + r
      rows[[length(rows) + 1]] <- tibble::tibble(
        id = sprintf("%s_%s_%02d", tolower(mech), design$source, (d - 1) * reps + r),
        mechanism = mech,
        source = design$source,
        gappy = paste(design$target, collapse = ", "),
        rule = describe_rule(design, mech),
        seed = seed,
        instrument = list(design_instrument(design)),
        data = list(make_benchmark(design, mech, seed))
      )
    }
  }
}
missr_benchmarks <- do.call(rbind, rows)

save(missr_benchmarks, file = "data/missr_benchmarks.rda", compress = "xz")
