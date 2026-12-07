# How well missr(model = TRUE) names the mechanism on the 1,800 held-out test datasets
# (16 real datasets never used to train the model). Run after build.R, from
# the package root, with the same cache directory:
#   Rscript data-raw/mechanism_model/evaluate.R [cache_dir]
# Writes data-raw/mechanism_model/results.csv (one row per dataset).

args <- commandArgs(trailingOnly = TRUE)
cache_dir <- if (length(args)) args[1] else file.path(tempdir(), "missr-openml")
suppressPackageStartupMessages(pkgload::load_all(quiet = TRUE))
corpus <- readRDS(file.path(cache_dir, "corpus.rds"))

rows <- parallel::mclapply(corpus$test, function(cs) {
  r <- tryCatch(suppressWarnings(missr(cs$data, model = TRUE)), error = function(e) NULL)
  data.frame(
    id = cs$id, source = cs$source, truth = cs$label,
    mixed = length(unique(cs$column_labels)) > 1,
    said = if (is.null(r)) "error" else r$mechanism %||% "none",
    probability = if (is.null(r)) NA_real_ else r$probability,
    confident = if (is.null(r)) NA else r$confident
  )
}, mc.cores = max(1, parallel::detectCores() - 2))
res <- do.call(rbind, rows)
res$said[is.na(res$said)] <- "none"
utils::write.csv(res, "data-raw/mechanism_model/results.csv", row.names = FALSE)

cat("Held-out test datasets, missr(model = TRUE) without an instrument:\n")
print(table(truth = res$truth, said = res$said))
cat(sprintf(
  "\nRight: %d of %d (%.1f%%)\n", sum(res$said == res$truth), nrow(res),
  100 * mean(res$said == res$truth)
))
cat("\nRight, by estimated probability:\n")
b <- cut(res$probability, c(0, 0.6, 0.8, 0.9, 1), include.lowest = TRUE)
print(data.frame(
  n = as.vector(table(b)),
  right = round(as.vector(tapply(res$said == res$truth, b, mean)), 3),
  row.names = levels(b)
))
