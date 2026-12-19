# Best guess for data larger than the learned model was trained on: split
# each column with gaps into small pieces and average the model's answers.
#
# For each column with gaps, missr takes `piece_size[["reps"]]` random
# pieces. Each piece has, from the rows where the question was asked:
# * up to 2,000 rows drawn at random (more when gaps are rare, so a piece
#   holds about 25 of them; at most 5,000);
# * the 3 fully recorded columns most linked to the column's gaps, always,
#   so the columns most likely to drive them are never left out (Collins,
#   Schafer & Kam 2001 warn that leaving out a cause of the gaps can make
#   MAR look like MNAR);
# * 6 other fully recorded columns drawn at random;
# * 2 other columns with gaps drawn at random, for the cross check.
# A model trained on such pieces of made-up questionnaires
# (data-raw/mechanism_model/build_large.R) gives each piece probabilities of
# MCAR, MAR and MNAR, and they are averaged. Averaging over random sets of
# columns follows the PKLM test (Spohn, Naef, Michel & Meinshausen 2025,
# Psychometrika), which does this to test MCAR in data with many columns.
# The pieces are drawn with a fixed seed, so the answer is the same every
# time, and the user's random number stream is left as it was.

piece_size <- c(
  rows = 2000, max_rows = 5000, gaps = 25, keep = 3, n_cov = 9, other = 2,
  reps = 5
)

# Run `code` with a fixed seed, leaving the global random stream as it was.
with_seed <- function(seed, code) {
  old <- if (exists(".Random.seed", globalenv(), inherits = FALSE)) {
    get(".Random.seed", globalenv(), inherits = FALSE)
  }
  on.exit(if (is.null(old)) {
    rm(".Random.seed", envir = globalenv())
  } else {
    assign(".Random.seed", old, envir = globalenv())
  })
  set.seed(seed)
  code
}

# The fully recorded columns ordered from most to least linked to `miss`
# (likelihood ratio test of missingness on each column alone).
linked_order <- function(miss, data, cols) {
  d <- as.numeric(miss)
  null <- logit_fit(matrix(1, length(d), 1), d)
  p <- vapply(cols, function(col) {
    X <- build_design(data, col, spline_df = 0)
    if (ncol(X) < 2) {
      return(NA_real_)
    }
    lr_test_p(null, logit_fit(X, d))
  }, numeric(1))
  cols[order(p, na.last = TRUE)]
}

# The pieces of column `g`: a list of small data frames, each with `g` (as
# numbers), its covariates and other columns with gaps. `prep` from
# prepare_data(); `rows`: where `g` was asked (NULL for all rows). NULL if
# `g` can't be classified (a factor with more than two levels, or fewer than
# 5 gaps).
column_pieces <- function(g, prep, rows = NULL, reps = piece_size[["reps"]]) {
  pg <- subset_prep(prep, rows)
  y <- pg$data[[g]]
  if (is.factor(y)) {
    if (nlevels(droplevels(y)) != 2) {
      return(NULL)
    }
    y <- as.numeric(droplevels(y)) - 1
  }
  miss <- is.na(y)
  if (!is.numeric(y) || sum(miss) < 5) {
    return(NULL)
  }
  n <- length(y)
  ordered <- linked_order(miss, pg$data, pg$complete)
  keep <- utils::head(ordered, piece_size[["keep"]])
  rest <- setdiff(pg$complete, keep)
  others <- setdiff(prep$gappy, g)
  others <- others[vapply(others, function(z) {
    x <- pg$data[[z]]
    (is.numeric(x) || nlevels(droplevels(x)) == 2) && anyNA(x) && !all(is.na(x))
  }, logical(1))]
  size <- min(n, piece_size[["max_rows"]], max(
    piece_size[["rows"]], ceiling(piece_size[["gaps"]] * n / sum(miss))
  ))
  pieces <- list()
  for (r in seq_len(reps)) {
    cols <- c(
      keep,
      rest[sample.int(length(rest), min(length(rest), piece_size[["n_cov"]] - length(keep)))],
      others[sample.int(length(others), min(length(others), piece_size[["other"]]))]
    )
    take <- if (size < n) sample.int(n, size) else seq_len(n)
    piece <- pg$data[take, cols, drop = FALSE]
    piece <- data.frame(.y = y[take], piece, check.names = FALSE)
    names(piece)[1] <- g
    if (sum(is.na(piece[[g]])) >= 5) pieces[[length(pieces) + 1]] <- piece
  }
  pieces
}

# Features of column `g` in one piece (one row), or NULL.
piece_features <- function(piece, g) {
  f <- tryCatch(suppressWarnings({
    prep <- prepare_data(piece)
    X_lin <- build_design(prep$data, prep$complete, spline_df = 0)
    X_spl <- build_design(prep$data, prep$complete, spline_df = 3)
    column_features(prep$data[[g]], g, prep, X_lin, X_spl)
  }), error = function(e) NULL)
  if (is.null(f)) {
    return(NULL)
  }
  matrix(f, nrow = 1, dimnames = list(g, names(f)))
}

# Averaged probabilities of MCAR, MAR and MNAR for every column with gaps
# that can be classified, from the pieces model. A matrix with a row per
# column and an attribute "spread": per column, the largest standard
# deviation across pieces of the three probabilities.
pieces_mechanism <- function(data, asked = list(), model = mechanism_model_pieces) {
  prep <- prepare_data(data)
  rows <- list()
  spread <- numeric(0)
  for (i in seq_along(prep$gappy)) {
    g <- prep$gappy[i]
    p <- with_seed(20240 + i, {
      pieces <- column_pieces(g, prep, asked[[g]])
      f <- do.call(rbind, lapply(pieces, piece_features, g = g))
      if (is.null(f) || !nrow(f)) NULL else predict_mechanism(f, model)
    })
    if (is.null(p)) next
    rows[[g]] <- colMeans(p)
    spread[[g]] <- if (nrow(p) > 1) max(apply(p, 2, stats::sd)) else NA_real_
  }
  if (!length(rows)) {
    return(NULL)
  }
  out <- do.call(rbind, rows)
  attr(out, "spread") <- spread
  out
}

# From pieces, a column is called MNAR only when its averaged probability is
# at least this. Tested on 1,179 columns of 200 made-up questionnaires and
# 240 of a real questionnaire with gaps added
# (data-raw/mechanism_model/evaluate_large.R): at 50% about 1 in 20 columns
# that were not MNAR were called MNAR, so in a questionnaire with 100
# columns some would be; at 80%, about 1 in 950 were, and 66 of the 67
# columns called MNAR were MNAR, but only 14% of MNAR columns were found.
pieces_mnar_bar <- 0.8

# What missr assumed when it guessed from pieces: `over`, how the data go
# beyond the main model's limits (outside_range()); `leaning`, columns whose
# MNAR probability was highest but below the bar.
pieces_lines <- function(over, leaning = character(0)) {
  wrap <- function(s) strwrap(s, width = 76, indent = 2, exdent = 4)
  c(
    wrap(paste0(
      "- Best guess from pieces: ", model_range_text, " Your data has ",
      and_list(over), ". So for each column with gaps missr took ",
      piece_size[["reps"]], " random pieces of about ",
      fmt_count(piece_size[["rows"]]), " rows, each with the ",
      piece_size[["keep"]], " fully recorded columns most linked to its ",
      "gaps, ", piece_size[["n_cov"]] - piece_size[["keep"]], " others at ",
      "random and ", piece_size[["other"]], " other columns with gaps, and ",
      "averaged the answers of a second model trained on such pieces of ",
      "made-up questionnaires (averaging over random sets of columns, as the ",
      "PKLM test of Spohn et al. 2025 does)."
    )),
    wrap(paste0(
      "- MNAR only when clear: a column is called MNAR only when its ",
      "averaged probability is at least ", fmt_pct(pieces_mnar_bar), ". ",
      "Tested on made-up questionnaires and a real one with gaps added, a ",
      "column called MNAR this way was MNAR 98% of the time, but only about ",
      "1 in 7 MNAR columns was found; the others came out as MAR or MCAR. ",
      "So MAR or MCAR here means no column is clearly MNAR, not that none is."
    )),
    if (length(leaning)) {
      wrap(paste0(
        "- Leaning MNAR, below ", fmt_pct(pieces_mnar_bar), ": ",
        backtick_some(leaning, max_listed), " (probabilities in `columns`)."
      ))
    }
  )
}
