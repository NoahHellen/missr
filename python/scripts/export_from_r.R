# Export missr's datasets from the R package for the Python port, and record
# the R package's results on them as reference values for the Python tests.
#
# Needs the R packages norm, tibble and jsonlite. Run from the repo root:
#   Rscript python/scripts/export_from_r.R r python/src/missr/data python/scripts/out
# then rebuild python/tests/r_reference.json from out/reference.json with
#   python python/scripts/compact_reference.py python/scripts/out/reference.json python/tests/r_reference.json
args <- commandArgs(TRUE); rdir <- args[1]; out <- args[2]; refdir <- args[3]
for (f in list.files(file.path(rdir, "data"), full.names = TRUE)) load(f)
fmt <- function(d) { d[] <- lapply(d, function(x) if (is.double(x)) ifelse(is.na(x), NA, sprintf("%.17g", x)) else x); d }
for (f in c("animalhealth","companydata","healthcheck","pollutionlevels","testscores")) {
  write.csv(fmt(get(f)), file.path(out, paste0(f, ".csv")), row.names = FALSE, na = "")
}
b <- missr_benchmarks
# different sources have different columns: write one file per source
dir.create(refdir, showWarnings = FALSE, recursive = TRUE)
for (src in unique(b$source)) {
  ids <- b$id[b$source == src]
  parts <- lapply(which(b$source == src), function(i) data.frame(id = b$id[i], fmt(b$data[[i]]), check.names = FALSE))
  write.csv(do.call(rbind, parts), gzfile(file.path(out, paste0("benchmarks_", src, ".csv.gz"))), row.names = FALSE, na = "")
}
meta <- lapply(seq_len(nrow(b)), function(i) list(id = b$id[i], mechanism = b$mechanism[i], source = b$source[i],
  gappy = b$gappy[i], rule = b$rule[i], seed = b$seed[i], instrument = as.list(b$instrument[[i]]),
  columns = names(b$data[[i]])))
writeLines(jsonlite::toJSON(meta, auto_unbox = TRUE, pretty = TRUE, digits = NA), file.path(out, "benchmarks.json"))

# Reference results from the R implementation
for (f in list.files(file.path(rdir, "R"), full.names = TRUE)) source(f)
ref_one <- function(d, inst) {
  m <- suppressWarnings(mcar(d)); a <- mar(d, instrument = inst)
  r <- suppressWarnings(missr(d, instrument = inst, model = TRUE))
  list(mcar = list(statistic = m$statistic, df = m$degrees_freedom, p = m$p_value, power = m$power, patterns = m$missing_patterns),
       mar = list(result = a$overall$result, verdict = a$verdict, tests = as.data.frame(a$tests), link = as.data.frame(a$link), candidates = as.data.frame(a$candidates)),
       mar_assumptions = as.list(a$assumptions), skips = as.data.frame(a$skips), mcar_left_out = as.list(m$left_out),
       missr = list(mechanism = r$mechanism, verdict = r$verdict, next_steps = as.list(r$next_steps),
         story = as.list(r$story), assumptions = as.list(r$assumptions), findings = as.list(r$findings),
         probability = r$probability, confident = r$confident, columns = as.data.frame(r$columns),
         features = {f <- suppressWarnings(mechanism_features(d)); lapply(seq_len(nrow(f)), function(i) c(list(variable = rownames(f)[i]), as.list(f[i, ])))}))
}
ex <- list(
  pollutionlevels = ref_one(pollutionlevels, NULL), healthcheck = ref_one(healthcheck, NULL),
  animalhealth = ref_one(animalhealth, NULL), companydata = ref_one(companydata, NULL),
  companydata_inst = ref_one(companydata, c(employees = "employees_last_year")))
# A made-up questionnaire from the R tests: skip logic, ordered and unordered
# categories, and more columns with gaps than the main model handles (so the
# best guess comes from pieces).
qexpr <- parse(file.path(rdir, "tests", "testthat", "test-questionnaire.R"))
eval(qexpr[[which(vapply(qexpr, function(e) identical(e[[2]], as.name("make_questionnaire_test")), logical(1)))]])
questionnaire <- make_questionnaire_test()
write.csv(fmt(questionnaire), gzfile(file.path(refdir, "questionnaire.csv.gz")), row.names = FALSE, na = "")
ex$questionnaire <- ref_one(questionnaire, NULL)
bench <- lapply(seq_len(nrow(b)), function(i) list(id = b$id[i],
  plain = ref_one(b$data[[i]], NULL), inst = ref_one(b$data[[i]], b$instrument[[i]])))
writeLines(jsonlite::toJSON(list(examples = ex, benchmarks = bench), auto_unbox = TRUE, digits = NA, na = "null"), file.path(refdir, "reference.json"))
# printed outputs for formatting comparison
sink(file.path(refdir, "printed.txt"))
print(missr(healthcheck, model = TRUE)); cat("=====\n"); print(missr(companydata, instrument = c(employees = "employees_last_year")), verbose = TRUE)
cat("=====\n"); print(mar(companydata)); cat("=====\n"); print(mcar(pollutionlevels, verbose = TRUE)); cat("=====\n"); print(missr(pollutionlevels))
cat("=====\n"); print(suppressWarnings(missr(questionnaire, model = TRUE)))
cat("=====\n"); print(suppressWarnings(missr(healthcheck, model = TRUE, labels = c(age = "Age in years"))))
sink()
