# A likely story behind the gaps, in everyday words: who skips, and a
# plausible reason why. Built from the patterns in the data (which recorded
# column the gaps follow most, and in which group they are more common) and,
# where missr can know it, what the columns mean: variable labels (as read
# from SPSS or Stata files by haven, attribute "label", with value labels in
# attribute "labels") or the `labels` argument of missr(). The reason is
# picked from common survey topics recognised in a column's name or label
# (age, sex, education, income, work, migration or language, health,
# region), otherwise a general one. It is always presented as a guess, with
# what would make it MNAR instead.

# What a column means: the user's label, the data's label, or none.
column_label <- function(data, v, labels = NULL) {
  if (!is.null(labels) && !is.na(labels[v])) {
    return(unname(labels[v]))
  }
  lab <- attr(data[[v]], "label", exact = TRUE)
  if (is.character(lab) && length(lab) == 1 && nzchar(lab)) lab else NULL
}

# The topic of a column, from its name and label, or "other".
story_topics <- c(
  income = "income|wage|salary|earn|inkomst|l\u00f6n\\b|pay\\b",
  work = "work|hours|(^|[^a-z])job|employed|employment|occupation|arbet|jobb|syssels",
  migration = "abroad|foreign|migra|immigr|native|language|country|utrikes|f\u00f6dd|spr\u00e5k",
  age = "(^|[^a-z])age|agegroup|\u00e5lder|alder|birth|born_year",
  sex = "(^|[^a-z])sex|gender|female|male|k\u00f6n",
  education = "educ|school|utbild|degree|qualif",
  health = "health|illness|disab|sick|h\u00e4lsa|halsa|sjuk",
  region = "region|area|urban|rural|city|county|kommun|district"
)
story_topic <- function(data, v, labels = NULL) {
  text <- tolower(paste(v, column_label(data, v, labels) %||% ""))
  for (t in names(story_topics)) {
    if (grepl(story_topics[[t]], text, perl = TRUE)) {
      return(t)
    }
  }
  "other"
}

# The recorded column the gaps in `g` follow most, and the group of rows in
# which they are more common. NULL if they follow none.
gap_driver <- function(g, prep) {
  miss <- is.na(prep$data[[g]])
  if (sum(miss) < 5) {
    return(NULL)
  }
  drv <- strongest_driver(miss, prep)
  if (is.null(drv)) {
    return(NULL)
  }
  x <- prep$data[[drv]]
  if (is.factor(x) || length(unique(x)) <= 10) {
    vals <- if (is.factor(x)) levels(droplevels(x)) else sort(unique(x))
    key <- if (is.factor(x)) as.character(x) else x
    rates <- vapply(vals, function(v) mean(miss[key == v]), numeric(1))
    top <- vals[which.max(rates)]
    in_group <- key == top
    list(
      driver = drv, kind = "value", value = top, rate_in = mean(miss[in_group]),
      rate_out = mean(miss[!in_group])
    )
  } else {
    m1 <- mean(x[miss])
    m0 <- mean(x[!miss])
    dir <- if (abs(m1 - m0) < 0.1 * stats::sd(x)) {
      "extreme"
    } else if (m1 > m0) {
      "higher"
    } else {
      "lower"
    }
    in_group <- switch(dir,
      higher = x > stats::median(x),
      lower = x <= stats::median(x),
      extreme = abs(x - stats::median(x)) > stats::IQR(x) / 2
    )
    list(
      driver = drv, kind = "level", value = dir, rate_in = mean(miss[in_group]),
      rate_out = mean(miss[!in_group])
    )
  }
}

# Topics about people: their groups are "people", others "rows".
person_topics <- c("age", "sex", "education", "income", "work", "migration", "health")

# Who is in the group with more gaps, in words. `people`: whether the rows
# are people (otherwise they are called rows).
group_text <- function(drv, kind, value, data, labels = NULL, people = TRUE) {
  lab <- column_label(data, drv, labels)
  topic <- story_topic(data, drv, labels)
  name <- paste0("`", drv, "`")
  who <- if (people) "people" else "rows"
  if (kind == "level") {
    # Mid-sentence: "people with higher hours worked (`hours`)".
    if (!is.null(lab)) lab <- paste0(tolower(substr(lab, 1, 1)), substring(lab, 2))
    if (value == "extreme") {
      return(paste0(
        who, " with the highest or lowest ", if (is.null(lab)) name else paste0(lab, " (", name, ")")
      ))
    }
    word <- c(higher = "older", lower = "younger")
    if (topic == "age") {
      return(paste0(word[[value]], " people"))
    }
    if (topic == "income") {
      return(paste0("people with ", value, " incomes"))
    }
    return(paste0(
      who, " with ", value, " ", if (is.null(lab)) name else paste0(lab, " (", name, ")")
    ))
  }
  # A value of a column with few values: its label if it has one.
  vlabs <- attr(data[[drv]], "labels", exact = TRUE)
  shown <- if (!is.null(vlabs) && value %in% vlabs) {
    names(vlabs)[match(value, vlabs)]
  } else {
    as.character(value)
  }
  if (is.null(lab)) {
    return(if (is.numeric(value)) {
      paste0(who, " with ", name, " = ", shown)
    } else {
      paste0(who, if (people) " whose " else " where ", name, " is \"", shown, "\"")
    })
  }
  if (!people) {
    return(paste0("rows where \"", lab, "\" (", name, ") is \"", shown, "\""))
  }
  paste0("people who answered \"", shown, "\" to \"", lab, "\" (", name, ")")
}

# A plausible reason why values are recorded less often for `who`, by
# topic. Worded to fit questionnaires and measurements alike.
mar_reason <- function(topic, who, them = who, people = TRUE) {
  if (!people && topic == "other") {
    return(paste0(
      "for ", them, " the value may have been harder or less important to ",
      "record, or may not have applied."
    ))
  }
  switch(topic,
    age = paste0(
      who, " may see it as less relevant to them, find it harder to give, ",
      "or drop out before it is recorded."
    ),
    sex = paste0(
      who, " may feel it applies less to them, or be less comfortable ",
      "giving it."
    ),
    education = paste0(
      who, " may find it harder to understand what is asked, and leave it ",
      "out."
    ),
    income = paste0(
      who, " may be more guarded about money or their private life."
    ),
    work = paste0(
      who, " may have less time, and rush or stop part way through, as ",
      "people who work long hours often do."
    ),
    migration = paste0(
      who, " may be answering in a second language and skip what they find ",
      "hard to follow, or feel it doesn't apply to them."
    ),
    health = paste0(
      who, " may tire more easily or miss appointments, so less gets ",
      "recorded."
    ),
    region = paste0(
      "data may have been collected differently in different places (other ",
      "staff, other methods), so less was recorded for ", them, "."
    ),
    paste0(
      "for ", them, " there may have been less time, interest or reason to ",
      "record it, or it may not have applied to them."
    )
  )
}

# A tip to add labels, when columns the story names have none: with an
# example using those columns, so the user can fill in what they mean.
labels_hint <- function(data, cols, labels = NULL) {
  cols <- unique(cols[!is.na(cols)])
  bare <- cols[vapply(cols, function(v) is.null(column_label(data, v, labels)), logical(1))]
  if (!length(bare)) {
    return(character(0))
  }
  bare <- utils::head(bare, 3)
  code <- ifelse(make.names(bare) == bare, bare, paste0("`", bare, "`"))
  example <- paste0(
    "missr(data, model = TRUE, labels = c(",
    paste0(code, " = \"...\"", collapse = ", "), "))"
  )
  c(
    "",
    strwrap(paste(
      "Tip: this story would be clearer if missr knew what your columns",
      "mean. Tell it what each one records, for example:"
    ), width = 76),
    paste0("  ", example),
    strwrap(paste(
      "with the question or measurement in place of each \"...\" (e.g.",
      "\"Works full time\"). If your data come from SPSS or Stata, read them",
      "with haven::read_sav() or haven::read_dta() instead: their labels come",
      "along and missr uses them."
    ), width = 76)
  )
}

# Join sentences, leaving out empty ones.
sentences <- function(...) paste(c(...), collapse = " ")

# The likely story, as lines of text (none if there is nothing to tell).
# `mechanism`: the answer missr gives; `cols`: the columns it is about;
# `confident`: whether formal tests back it.
story_lines <- function(data, mechanism, cols, asked = list(), labels = NULL,
                        confident = FALSE) {
  if (is.na(mechanism) || !length(cols)) {
    return(character(0))
  }
  wrap <- function(s) strwrap(s, width = 76)
  head <- "A likely story (a guess from the patterns, not a finding):"
  check <- "Check whether this fits how your data were collected."
  if (mechanism == "MCAR") {
    return(c("", head, wrap(sentences(
      "The gaps look like chance: a question or measurement skipped now and",
      "then, a page turned too quickly, a sample lost, or a slip when the",
      "data were entered, unrelated to what the values would have been.",
      check
    ))))
  }
  prep <- prepare_data(data)
  # Rows are people when the data look like a questionnaire (questions not
  # asked were found) or the column the gaps follow is about people.
  is_people <- function(drv) {
    length(asked) > 0 || story_topic(data, drv, labels) %in% person_topics
  }
  if (mechanism == "MAR") {
    found <- list()
    for (g in cols) {
      d <- tryCatch(
        suppressWarnings(gap_driver(g, subset_prep(prep, asked[[g]]))),
        error = function(e) NULL
      )
      if (!is.null(d)) found[[g]] <- d
    }
    if (!length(found)) {
      return(character(0))
    }
    key <- vapply(found, function(d) paste(d$driver, d$value, sep = "\r"), "")
    counts <- sort(table(key), decreasing = TRUE)
    top <- found[[match(names(counts)[1], key)]]
    same <- found[key == names(counts)[1]]
    people <- is_people(top$driver)
    who <- group_text(top$driver, top$kind, top$value, data, labels, people)
    rate_in <- mean(vapply(same, `[[`, 0, "rate_in"))
    rate_out <- mean(vapply(same, `[[`, 0, "rate_out"))
    first <- if (length(found) == 1) {
      paste0("The gaps in `", names(found), "` are")
    } else {
      paste0(
        "Of the ", length(found), " columns whose gaps follow a recorded ",
        "column, the gaps in ", counts[[1]], " are"
      )
    }
    others <- NULL
    if (length(counts) > 1) {
      rest <- utils::head(counts[-1], 2)
      drv <- vapply(found[match(names(rest), key)], `[[`, "", "driver")
      others <- paste0(
        "Others follow ", and_list(paste0(
          "`", drv, "` (", rest, " column", ifelse(rest == 1, "", "s"), ")"
        )), "."
      )
    }
    mnar_note <- if (confident) {
      "missr's tests found it isn't that."
    } else {
      "The data can't rule that out."
    }
    return(c("", head, wrap(sentences(
      paste0(
        first, " more common among ", who, " (about ", fmt_pct(rate_in),
        " missing, against ", fmt_pct(rate_out), " for the rest)."
      ),
      others,
      paste0("For example, ", mar_reason(
        story_topic(data, top$driver, labels),
        if (people) "these people" else "these rows",
        if (people) "these people" else "these rows", people
      )),
      "That would make the gaps depend on something you recorded, whatever",
      "the values would have been: MAR. If instead the values themselves",
      "decided (say, the highest ones going unrecorded), it would be MNAR.",
      mnar_note, check
    )), labels_hint(data, c(
      top$driver, names(same)[1],
      if (length(counts) > 1) vapply(found[match(names(utils::head(counts[-1], 2)), key)], `[[`, "", "driver")
    ), labels)))
  }
  # MNAR: whether high or low values seem to be the ones going missing.
  g <- cols[1]
  pg <- subset_prep(prep, asked[[g]])
  why <- tryCatch(
    suppressWarnings(column_reason(g, "MNAR", pg)),
    error = function(e) ""
  )
  dir <- if (grepl("high values seem", why)) {
    "high"
  } else if (grepl("low values seem", why)) {
    "low"
  } else if (grepl("highest and lowest", why)) {
    "extreme"
  } else {
    "unknown"
  }
  lab <- column_label(data, g, labels)
  what <- if (is.null(lab)) paste0("`", g, "`") else paste0("\"", lab, "\" (`", g, "`)")
  topic <- story_topic(data, g, labels)
  reason <- if (topic == "income" && dir == "high") {
    "People with high incomes often prefer not to say how much they earn."
  } else {
    switch(dir,
      high = paste0(
        "where ", what, " would be high, it may not have been given ",
        "(because it is sensitive or embarrassing), or the measurement may ",
        "not reach values that high."
      ),
      low = paste0(
        "where ", what, " would be low, it may not have been given (it can ",
        "feel like an admission), or the measurement may not detect values ",
        "that low."
      ),
      extreme = paste0(
        "the most extreme values of ", what, ", high or low, may be the ",
        "ones left out."
      ),
      paste0(
        "something about the values of ", what, " themselves seems to ",
        "decide whether they are recorded."
      )
    )
  }
  # The other story: the gaps also follow a recorded column, which would
  # make them MAR if that column is what decides.
  alt <- NULL
  if (!confident) {
    d <- tryCatch(suppressWarnings(gap_driver(g, pg)), error = function(e) NULL)
    if (!is.null(d) && d$rate_in >= 1.5 * d$rate_out) {
      people <- is_people(d$driver)
      who <- group_text(d$driver, d$kind, d$value, data, labels, people)
      alt <- paste0(
        "But the gaps also follow `", d$driver, "`: they are more common ",
        "among ", who, " (about ", fmt_pct(d$rate_in), " missing, against ",
        fmt_pct(d$rate_out), "). If that is what decides, not the values ",
        "themselves, it is MAR instead: for example, ",
        mar_reason(story_topic(data, d$driver, labels), "they", "them", people)
      )
    }
  }
  c("", head, wrap(sentences(
    if (startsWith(reason, "People")) reason else paste0("For example, ", reason),
    "That would be MNAR: the gaps depend on the missing values themselves.",
    "A column you didn't record that drives the gaps would look the same.",
    alt, check
  )), labels_hint(data, c(g, if (!is.null(alt)) d$driver), labels))
}
