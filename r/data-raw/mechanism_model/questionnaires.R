# Made-up questionnaires with gaps under known mechanisms, to train the
# pieces model (build_large.R) used for data larger than the main model was
# trained on (R/pieces.R).
#
# A questionnaire: 3,000 to 20,000 respondents; 1 to 6 correlated hidden
# traits; background columns (sex, age, age group, region, education); 20 to
# 80 questions, each driven by one trait and partly by background, answered
# yes/no, on a 3- to 7-point scale (stored as numbers or as ordered
# categories) or as a number. 30% to 70% of the questions have gaps, in
# sections of 3 to 15 questions. Each section gets a mechanism: in a quarter
# of questionnaires one for all, otherwise ("mixed") drawn per section.
#   * MCAR: at random; sometimes a whole section left blank at random.
#   * MAR: on 1 to 6 fully recorded columns, often the same few for the
#     whole questionnaire (as in surveys, where e.g. age and education drive
#     many gaps); in a quarter, the recorded column that best predicts the
#     answer; sometimes a section left blank depending on them.
#   * MNAR: on the answer itself (self-masking, either direction, with
#     several shapes), on the hidden trait behind it (not in the data), or
#     on the answer and a recorded column together; sometimes a section left
#     blank depending on the trait.
# 0.5% to 15% of answers missing per question, with effects from weak to
# strong. Every column is labelled with its own mechanism.

source("data-raw/mechanism_model/generators.R") # std(), shape_score(), draw_missing()

make_questionnaire <- function(seed) {
  set.seed(seed)
  n <- sample(c(3000, 5000, 8000, 12000, 15000, 20000), 1)
  k <- sample(1:6, 1)
  rho <- stats::runif(1, 0, 0.5)
  R <- matrix(rho, k, k)
  diag(R) <- 1
  # Background.
  bg <- data.frame(
    sex = as.numeric(stats::runif(n) < 0.5),
    age = round(stats::runif(n, 16, 85))
  )
  bg$agegroup <- factor(cut(bg$age, c(0, 29, 49, 64, Inf),
    labels = c("16-29", "30-49", "50-64", "65+")
  ))
  n_reg <- sample(3:6, 1)
  bg$region <- factor(sample(paste0("r", seq_len(n_reg)), n, TRUE,
    prob = stats::runif(n_reg, 0.5, 1.5)
  ))
  bg$education <- factor(sample(1:4, n, TRUE), ordered = TRUE)
  B <- matrix(stats::rnorm(3 * k, 0, 0.25), 3, k)
  Z <- cbind(bg$sex, std(bg$age), std(as.numeric(bg$education)))
  traits <- matrix(stats::rnorm(n * k), n) %*% chol(R) + Z %*% B

  p <- sample(20:80, 1)
  trait_of <- sample(seq_len(k), p, TRUE)
  type <- sample(c("binary", "scale", "number"), p, TRUE, prob = c(0.45, 0.45, 0.1))
  true <- list()
  d <- bg
  for (j in seq_len(p)) {
    l <- stats::runif(1, 0.3, 0.9)
    x <- l * traits[, trait_of[j]] + sqrt(1 - l^2) * stats::rnorm(n) +
      drop(Z %*% stats::rnorm(3, 0, 0.15))
    v <- paste0("q", j)
    if (type[j] == "binary") {
      a <- as.numeric(x > stats::quantile(x, stats::runif(1, 0.1, 0.9)))
    } else if (type[j] == "scale") {
      m <- sample(3:7, 1)
      cuts <- sort(stats::quantile(x, sort(stats::runif(m - 1, 0.05, 0.95))))
      a <- findInterval(x, cuts) + 1
      if (stats::runif(1) < 0.4) {
        a <- factor(a, levels = seq_len(m), ordered = stats::runif(1) < 0.5)
      }
    } else {
      a <- round(exp(0.5 * x + stats::runif(1, 0, 2)), 1)
    }
    d[[v]] <- a
  }
  list(data = d, traits = traits, trait_of = trait_of, background = names(bg))
}

# Add gaps to a questionnaire. `mechanism`: "MCAR", "MAR", "MNAR" or
# "mixed". Returns the data with gaps and a label per column with gaps.
add_gaps <- function(q, mechanism, seed) {
  set.seed(seed)
  d <- q$data
  items <- setdiff(names(d), q$background)
  n <- nrow(d)
  n_gappy <- max(3, round(length(items) * stats::runif(1, 0.3, 0.7)))
  gappy <- sort(sample(items, n_gappy))
  complete <- setdiff(names(d), gappy)
  # Numbers for the recorded columns, to drive gaps.
  num <- function(x) if (is.factor(x)) as.numeric(x) else x
  # Drivers common to the whole questionnaire.
  common <- sample(complete, min(length(complete), sample(1:5, 1)))
  sizes <- c()
  while (sum(sizes) < n_gappy) sizes <- c(sizes, sample(3:15, 1))
  section <- rep(seq_along(sizes), sizes)[seq_len(n_gappy)]
  sec_mech <- if (mechanism == "mixed") {
    sample(c("MCAR", "MAR", "MNAR"), max(section), TRUE)
  } else {
    rep(mechanism, max(section))
  }
  labels <- character(0)
  out <- d
  for (s in unique(section)) {
    cols <- gappy[section == s]
    mech <- sec_mech[s]
    # A section sometimes left blank as a whole.
    blank <- rep(FALSE, n)
    if (stats::runif(1) < 0.4) {
      share <- exp(stats::runif(1, log(0.002), log(0.05)))
      score <- switch(mech,
        MCAR = stats::rnorm(n),
        MAR = {
          dr <- sample(c(common, complete), sample(1:3, 1))
          as.matrix(as.data.frame(lapply(d[dr], function(x) std(num(x))))) %*%
            stats::runif(length(dr), 0.3, 1)
        },
        MNAR = q$traits[, q$trait_of[match(cols[1], items)]] *
          sample(c(-1, 1), 1)
      )
      strength <- if (mech == "MCAR") 0 else stats::runif(1, 0.5, 2.5)
      blank <- draw_missing(std(drop(score)), share, strength, "logistic")
    }
    for (v in cols) {
      frac <- exp(stats::runif(1, log(0.005), log(0.15)))
      strength <- stats::runif(1, 0.3, 2.5)
      shape <- sample(c("right", "left", "tail", "mid"), 1, prob = c(0.35, 0.35, 0.2, 0.1))
      kind <- sample(c("logistic", "threshold"), 1, prob = c(0.8, 0.2))
      x <- num(d[[v]])
      miss <- if (mech == "MCAR") {
        stats::runif(n) < frac
      } else if (mech == "MAR") {
        nd <- sample(1:6, 1, prob = c(0.3, 0.25, 0.15, 0.1, 0.1, 0.1))
        pool <- if (stats::runif(1) < 0.6) c(common, complete) else complete
        dr <- unique(sample(pool, min(nd, length(pool))))
        if (stats::runif(1) < 0.25) {
          r <- vapply(complete, function(z) {
            abs(suppressWarnings(stats::cor(num(d[[z]]), x)))
          }, numeric(1))
          if (any(!is.na(r))) dr <- complete[which.max(r)]
        }
        w <- stats::runif(length(dr), 0.3, 1) * sample(c(-1, 1), length(dr), TRUE)
        sc <- as.matrix(as.data.frame(lapply(d[dr], function(z) std(num(z))))) %*% w
        draw_missing(shape_score(drop(sc), shape), frac, strength, kind)
      } else {
        sub <- sample(c("self", "self", "trait", "mixed"), 1)
        sc <- switch(sub,
          self = std(x),
          trait = std(q$traits[, q$trait_of[match(v, items)]]),
          mixed = std(x) + stats::runif(1, 0.3, 1) * sample(c(-1, 1), 1) *
            std(num(d[[sample(complete, 1)]]))
        )
        draw_missing(shape_score(sc, shape), frac, strength, kind)
      }
      miss <- miss | blank
      if (sum(miss) < 5) miss[sample(n, 5)] <- TRUE
      out[[v]][miss] <- NA
      labels[[v]] <- mech
    }
  }
  list(data = out, labels = labels)
}
