# Knock values out of complete real datasets under a known mechanism, so the
# true mechanism is certain. The schemes follow the simulation literature,
# and are deliberately varied so the model does not learn one simulator:
#   * logistic in a weighted sum of columns, with RIGHT / LEFT / TAIL / MID
#     shapes (Schouten, Lugtig & Vink 2018, the scheme behind mice::ampute);
#   * self-masking, logistic in the value itself (Muzellec et al. 2020);
#   * quantile censoring: values past a quantile go missing (MissMecha,
#     Zhou et al. 2025);
#   * MNAR through an unobserved cause: a column linked to the target drives
#     missingness and is then removed from the data;
#   * mixed MNAR: the value itself and a recorded column together;
#   * in a quarter of MAR columns, the driver is the recorded column that
#     best predicts the target (e.g. data missing by design below some age,
#     where age predicts the value): the case most easily mistaken for MNAR.
# MAR drivers are always fully recorded columns, so the labels are exact.

std <- function(x) {
  s <- stats::sd(x)
  if (!is.finite(s) || s == 0) {
    return(x * 0)
  }
  (x - mean(x)) / s
}

# Intercept that makes the expected missing fraction equal `frac`.
calibrate <- function(lp, frac) {
  stats::uniroot(function(a) mean(stats::plogis(a + lp)) - frac,
    interval = c(-60, 60)
  )$root
}

shape_score <- function(s, shape) {
  s <- std(s)
  switch(shape,
    right = s,
    left = -s,
    tail = abs(s) - mean(abs(s)),
    mid = -(abs(s) - mean(abs(s)))
  )
}

draw_missing <- function(score, frac, strength, kind) {
  n <- length(score)
  if (kind == "logistic") {
    lp <- strength * score
    p <- stats::plogis(calibrate(lp, frac) + lp)
  } else {
    # threshold: rows past a quantile of the score go missing
    q <- stats::quantile(score, 1 - min(0.95, frac / 0.85))
    p <- ifelse(score > q, 0.85, 0)
    p <- pmin(p * frac / max(mean(p), 1e-9), 1)
  }
  stats::runif(n) < p
}

# One dataset with gaps from a complete source. Rows (150 to 2000), columns
# (4 to 10), the number of columns with gaps (1 to 3), the share missing
# (10% to 50%), the strength and shape are all drawn at random.
#
# With two or more columns with gaps, 40% of datasets mix mechanisms: each
# column gets its own, drawn at random. Every column is labelled with its
# own mechanism; the dataset's label is the "worst" of them (MNAR, then MAR,
# then MCAR).
make_case <- function(src, mechanism, seed) {
  set.seed(seed)
  d <- src
  n_target <- sample(c(150, 300, 500, 1000, 2000), 1)
  if (nrow(d) > n_target) d <- d[sample(nrow(d), n_target), , drop = FALSE]
  d <- d[vapply(d, function(x) length(unique(x)) >= 2, logical(1))]
  many <- names(d)[vapply(d, function(x) length(unique(x)) >= 10, logical(1))]
  n_cols <- min(ncol(d), sample(4:10, 1))
  cols <- unique(c(sample(many, min(length(many), 3)), sample(names(d))))
  cols <- cols[seq_len(n_cols)]
  d <- d[cols]
  many <- intersect(many, cols)
  k <- min(sample(1:3, 1, prob = c(0.5, 0.3, 0.2)), length(many) - 1)
  gappy <- sample(many, k)
  complete <- setdiff(cols, gappy)
  frac <- stats::runif(1, 0.1, 0.5)
  strength <- stats::runif(1, 0.5, 3)
  shape <- sample(c("right", "left", "tail", "mid"), 1,
    prob = c(0.35, 0.35, 0.2, 0.1)
  )
  kind <- sample(c("logistic", "threshold"), 1, prob = c(0.75, 0.25))
  mechs <- rep(mechanism, k)
  if (k > 1 && stats::runif(1) < 0.4) {
    mechs <- sample(c("MCAR", "MAR", "MNAR"), k, replace = TRUE)
  }
  names(mechs) <- gappy
  schemes <- character(0)
  dropped <- NULL
  out <- d
  for (g in gappy) {
    mechanism <- mechs[[g]]
    scheme <- "MCAR"
    if (mechanism == "MCAR") {
      miss <- stats::runif(nrow(d)) < frac
    } else if (mechanism == "MAR") {
      nd <- min(length(complete), sample(1:3, 1, prob = c(0.5, 0.3, 0.2)))
      drivers <- sample(complete, nd)
      if (stats::runif(1) < 0.25) {
        # the hard case: the driver is the target's best predictor
        r <- suppressWarnings(abs(stats::cor(d[complete], d[[g]]))[, 1])
        if (any(!is.na(r))) drivers <- complete[which.max(r)]
      }
      nd <- length(drivers)
      w <- stats::runif(nd, 0.3, 1) * sample(c(-1, 1), nd, replace = TRUE)
      s <- as.matrix(as.data.frame(lapply(d[drivers], std))) %*% w
      miss <- draw_missing(shape_score(s, shape), frac, strength, kind)
      scheme <- paste("MAR", kind, shape, sep = "_")
    } else {
      sub <- sample(c("self", "self", "mixed", "latent"), 1)
      if (sub == "latent") {
        cand <- setdiff(complete, dropped)
        r <- if (length(cand)) abs(stats::cor(d[cand], d[[g]]))[, 1] else numeric(0)
        cand <- cand[!is.na(r) & r > 0.3]
        if (length(cand) && length(setdiff(complete, dropped)) > 1) {
          z <- sample(cand, 1)
          dropped <- union(dropped, z)
          s <- std(d[[z]])
        } else {
          sub <- "self"
        }
      }
      if (sub == "self") s <- std(d[[g]])
      if (sub == "mixed") {
        other <- sample(complete, 1)
        s <- std(d[[g]]) + stats::runif(1, 0.3, 1) * sample(c(-1, 1), 1) *
          std(d[[other]])
      }
      miss <- draw_missing(shape_score(s, shape), frac, strength, kind)
      scheme <- paste("MNAR", sub, kind, shape, sep = "_")
    }
    if (sum(miss) < 5) miss[sample(nrow(d), 5)] <- TRUE
    out[[g]][miss] <- NA
    schemes[[g]] <- scheme
  }
  if (length(dropped)) out <- out[setdiff(names(out), dropped)]
  label <- if (any(mechs == "MNAR")) "MNAR" else if (any(mechs == "MAR")) "MAR" else "MCAR"
  list(
    data = out, label = label, column_labels = mechs, schemes = schemes,
    gappy = gappy
  )
}
