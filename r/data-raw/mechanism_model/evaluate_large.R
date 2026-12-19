# How well the pieces model (R/pieces.R) names each column's mechanism on
# data it was not trained on. Run after build_large.R, from the package
# root, with the same cache directory:
#   Rscript data-raw/mechanism_model/evaluate_large.R [cache_dir]
# Two tests, column by column, each column's pieces averaged as missr()
# does:
#   1. 200 held-out made-up questionnaires (questionnaires.R, other seeds).
#   2. A real questionnaire: the open Big Five data (Open-Source
#      Psychometrics Project, about 19,700 respondents, 50 items on a
#      5-point scale, downloaded once), with gaps added under known
#      mechanisms to its Agreeableness, Conscientiousness and Openness items.
# Optionally, MISSR_EXTRA_TEST names an R file defining extra_test(), which
# returns more test data frames with their true mechanisms (attribute
# "truth"), run through missr's own route (skip detection, then pieces).
# Writes data-raw/mechanism_model/results_large.csv.

args <- commandArgs(trailingOnly = TRUE)
cache_dir <- if (length(args)) args[1] else file.path(tempdir(), "missr-pieces")
suppressPackageStartupMessages(pkgload::load_all(quiet = TRUE))
# With MISSR_PIECES set (see build_large.R), test the model fitted in
# cache_dir with those piece sizes instead of the package's.
tune <- Sys.getenv("MISSR_PIECES")
if (nzchar(tune)) {
  ps <- piece_size
  for (kv in strsplit(strsplit(tune, ",")[[1]], "=")) ps[[kv[1]]] <- as.numeric(kv[2])
  utils::assignInNamespace("piece_size", ps, "missr")
  utils::assignInNamespace("mechanism_model_pieces", readRDS(file.path(cache_dir, "model.rds")), "missr")
  mechanism_model_pieces <- readRDS(file.path(cache_dir, "model.rds"))
}
cores <- max(1, parallel::detectCores() - 2)

score <- function(truth, P, test) {
  said <- colnames(P)[max.col(P, ties.method = "first")]
  data.frame(test = test, truth = unname(truth), said = said, P, row.names = rownames(P))
}

# 1. Held-out questionnaires.
test <- readRDS(file.path(cache_dir, "test.rds"))
P <- predict_mechanism(test[mechanism_feature_names], mechanism_model_pieces)
key <- paste(test$id, test$variable)
avg <- rowsum(P, key) / drop(rowsum(rep(1, nrow(P)), key))
truth <- test$label[match(rownames(avg), key)]
res1 <- score(truth, avg, "held-out questionnaires")

# 2. Big Five.
big5_path <- file.path(cache_dir, "BIG5", "data.csv")
if (!file.exists(big5_path)) {
  zip <- file.path(cache_dir, "BIG5.zip")
  utils::download.file("https://openpsychometrics.org/_rawdata/BIG5.zip", zip, quiet = TRUE)
  utils::unzip(zip, exdir = cache_dir)
}
b5 <- utils::read.delim(big5_path)
b5 <- b5[rowSums(b5[, 8:57] == 0) == 0 & b5$age >= 13 & b5$age <= 90 & b5$gender %in% 1:2, ]
b5 <- data.frame(
  female = as.numeric(b5$gender == 2), age = b5$age,
  english = as.numeric(b5$engnat == 1), b5[, 8:57]
)
big5_gaps <- function(mech, seed) {
  set.seed(seed)
  d <- b5
  n <- nrow(d)
  gappy <- grep("^(A|C|O)", names(d), value = TRUE)
  complete <- setdiff(names(d), gappy)
  labels <- character(0)
  for (v in gappy) {
    m <- if (mech == "mixed") sample(c("MCAR", "MAR", "MNAR"), 1) else mech
    frac <- exp(stats::runif(1, log(0.01), log(0.1)))
    sc <- switch(m,
      MCAR = stats::rnorm(n) * 0,
      MAR = {
        dr <- sample(complete, sample(1:4, 1))
        drop(scale(as.matrix(d[dr])) %*% stats::runif(length(dr), -1, 1))
      },
      MNAR = drop(scale(d[[v]])) * sample(c(-1, 1), 1)
    )
    eta <- stats::qlogis(frac) + stats::runif(1, 0.5, 2) * sc
    eta <- eta - mean(eta) + stats::qlogis(frac)
    d[[v]][stats::runif(n) < stats::plogis(eta)] <- NA
    labels[[v]] <- m
  }
  list(data = d, labels = labels)
}
res2 <- do.call(rbind, parallel::mclapply(seq_len(8), function(i) {
  mech <- c("MCAR", "MAR", "MNAR", "mixed")[(i - 1) %% 4 + 1]
  g <- big5_gaps(mech, 700 + i)
  P <- pieces_mechanism(g$data)
  score(g$labels[rownames(P)], P, paste("Big Five", mech))
}, mc.cores = min(cores, 8)))

# Extra test data, if given, through missr's own route.
res3 <- NULL
extra <- Sys.getenv("MISSR_EXTRA_TEST")
if (nzchar(extra)) {
  source(extra)
  sets <- extra_test()
  res3 <- do.call(rbind, parallel::mclapply(names(sets), function(nm) {
    d <- sets[[nm]]
    truth <- attr(d, "truth")
    P <- pieces_mechanism(d, find_skips(prepare_data(d))$asked)
    score(truth[rownames(P)], P, nm)
  }, mc.cores = 4))
}

res <- rbind(res1, res2, res3)
res$group <- sub(" (MCAR|MAR|MNAR|mixed)$", "", res$test)
utils::write.csv(res, if (nzchar(tune)) file.path(cache_dir, "results_large.csv") else "data-raw/mechanism_model/results_large.csv")

cat("Columns named right, by test and true mechanism:\n")
print(round(tapply(res$said == res$truth, list(res$test, res$truth), mean), 2))
cat("\nAll tests together:\n")
print(table(truth = res$truth, said = res$said))
for (grp in unique(res$group)) {
  r <- res[res$group == grp, ]
  cat(sprintf("\n%s: %d columns, %.0f%% right\n", grp, nrow(r), 100 * mean(r$said == r$truth)))
}
cat("\nRight, by the averaged probability of the answer given:\n")
top <- apply(res[c("MCAR", "MAR", "MNAR")], 1, max)
b <- cut(top, c(0, 0.5, 0.6, 0.8, 0.9, 1), include.lowest = TRUE)
print(data.frame(n = as.vector(table(b)), right = round(as.vector(tapply(res$said == res$truth, b, mean)), 2), row.names = levels(b)))
