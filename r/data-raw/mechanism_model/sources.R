# The real, complete datasets the mechanism model is trained and tested on.
# 46 datasets from OpenML (https://www.openml.org) plus two that ship with R.
# Downloads are cached in `cache_dir`. Only numeric columns are kept; ID
# columns, constant columns and near-duplicate columns are dropped.

openml_ids <- c(
  8, 36, 37, 39, 54, 183, 223, 507, 509, 522, 531, 547, 549, 664, 666, 1467,
  1472, 1480, 1482, 1498, 1511, 1523, 4353, 23516, 40498, 40691, 40700,
  40976, 40982, 40983, 41187, 41514, 42363, 42364, 42367, 42369, 42370,
  43437, 43919, 44387, 44397, 44417, 46131, 46144, 46153, 46169
)

# Held out: never used to train the model, only to report how well it does.
test_sources <- c(
  "1482", "522", "1467", "46144", "42364", "549", "40498", "40982",
  "46131", "41514", "quakes", "23516", "1523", "223", "40691", "509"
)

# OpenML serves older datasets as CSV and newer ones only as ARFF.
download_openml <- function(id, cache_dir) {
  dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)
  csv <- file.path(cache_dir, paste0(id, ".csv"))
  arff <- file.path(cache_dir, paste0(id, ".arff"))
  if (!file.exists(csv) && !file.exists(arff)) {
    meta <- jsonlite::fromJSON(
      sprintf("https://www.openml.org/api/v1/json/data/%s", id)
    )
    file_id <- meta$data_set_description$file_id
    ok <- tryCatch(
      {
        utils::download.file(
          sprintf("https://www.openml.org/data/get_csv/%s/", file_id), csv,
          quiet = TRUE
        )
        !startsWith(readLines(csv, n = 1), "<")
      },
      error = function(e) FALSE,
      warning = function(w) FALSE
    )
    if (!ok) {
      if (file.exists(csv)) file.remove(csv)
      utils::download.file(
        sprintf("https://www.openml.org/data/v1/download/%s", file_id), arff,
        quiet = TRUE
      )
    }
  }
  if (file.exists(csv)) {
    utils::read.csv(csv, check.names = FALSE)
  } else {
    foreign::read.arff(arff)
  }
}

clean_source <- function(d) {
  d <- as.data.frame(d)
  d <- d[vapply(d, is.numeric, logical(1))]
  d <- d[stats::complete.cases(d), , drop = FALSE]
  d[] <- lapply(d, as.numeric)
  ok <- vapply(d, function(x) {
    u <- length(unique(x))
    is_id <- u == length(x) && all(diff(sort(x)) == 1)
    u >= 2 && !is_id && stats::sd(x) > 0
  }, logical(1))
  d <- d[ok]
  if (ncol(d) > 1) {
    r <- abs(stats::cor(d))
    r[upper.tri(r, diag = TRUE)] <- 0
    d <- d[, !apply(r > 0.995, 1, any), drop = FALSE]
  }
  names(d) <- make.names(names(d), unique = TRUE)
  d
}

load_sources <- function(cache_dir) {
  src <- lapply(openml_ids, function(id) clean_source(download_openml(id, cache_dir)))
  names(src) <- as.character(openml_ids)
  src$quakes <- datasets::quakes
  src$nlschools <- MASS::nlschools[, c("lang", "IQ", "GS", "SES")]
  src
}
