#' Simulated company data (MNAR)
#'
#' A toy dataset with typical company metrics across various firms.
#' `employees` is missing not at random (MNAR): firms with fewer employees
#' are more likely to leave it blank. `product_rating` is missing completely
#' at random (10 percent of rows). `employees_last_year` is fully recorded and linked to
#' `employees` without affecting whether it is missing, so it is a valid
#' instrument for `employees` in [mar()] and [mnar()]. See
#' `data-raw/companydata.R` in the package source.
#'
#' @format A 1000 x 6 data frame:
#' \describe{
#'   \item{sales}{Sales in the last fiscal year (USD, million)}
#'   \item{marketing_spend}{Marketing spend in last fiscal year (USD, million)}
#'   \item{product_rating}{Average rating across all products (MCAR gaps)}
#'   \item{employees}{Total employee count this fiscal year (MNAR gaps)}
#'   \item{employees_last_year}{Total employee count in the previous fiscal
#'   year (fully recorded)}
#'   \item{gross_profit}{Gross profit in last fiscal year (USD, million)}
#' }
"companydata"

#' Simulated health check data (MAR)
#'
#' A toy dataset with typical health check-up metrics for various individuals.
#'
#' @format A 200 x 5 data frame:
#' \describe{
#'   \item{bone_mass}{Bone mass of individual (kg)}
#'   \item{body_fat}{Body fat percentage of individual}
#'   \item{height}{Height of individual (cm)}
#'   \item{age}{Age of individual}
#'   \item{rbc}{Red blood cell count of individual (million/mm^3)}
#' }
"healthcheck"

#' Simulated pollution level data (MCAR)
#'
#' A toy dataset with typical pollution level metrics for various settlements.
#'
#' @format A 200 x 4 data frame:
#' \describe{
#'   \item{light}{Light pollution of settlement (mag/arcsec^2)}
#'   \item{visual}{Visual pollution of settlement (VPI)}
#'   \item{noise}{Noise pollution of settlement (dB)}
#'   \item{air}{Air pollution of settlement (AQI)}
#' }
"pollutionlevels"

#' Simulated animal health data (MCAR)
#'
#' A toy dataset with heart rate data for various animals.
#'
#' @format A 200 x 2 data frame:
#' \describe{
#'   \item{animal}{The animal of interest}
#'   \item{heart_rate}{The corresponding heart rate of the animal (bpm)}
#' }
"animalhealth"

#' Simulated test scores data
#'
#' A toy dataset with test scores of various students.
#'
#' @format A 200 x 2 data frame:
#' \describe{
#'   \item{id}{The ID of the student}
#'   \item{score}{The student's score in the test}
#' }
"testscores"

#' Benchmark datasets with a known missing data mechanism
#'
#' Sixty datasets, 20 each missing completely at random (MCAR), missing at
#' random (MAR) and missing not at random (MNAR). Each is a real, complete
#' dataset that ships with R, with values removed by a rule we chose, so the
#' true mechanism is known for certain. missr's own tests require [mar()] and
#' [mcar()] to classify them correctly. You can use them to see how the
#' functions behave, or to check other methods.
#'
#' Sources:
#' * `quakes`: 1000 earthquakes near Fiji, from the \pkg{datasets} package
#'   (Harvard PRIM-H project).
#' * `Boston`: housing values in 506 Boston suburbs, from the \pkg{MASS}
#'   package (Harrison & Rubinfeld 1978).
#' * `nlschools`: language test scores of 2287 Dutch pupils, from the
#'   \pkg{MASS} package (Snijders & Bosker 1999). The class identifier is
#'   dropped and `COMB` is stored as 0/1.
#'
#' Rules: under MCAR every row is equally likely to lose its value. Under MAR
#' the chance follows a logistic curve in a fully recorded column. Under MNAR
#' it follows a logistic curve in the value itself. The MAR and MNAR slopes
#' are 2 per standard deviation, so the MNAR datasets are clear-cut. The exact
#' rule and seed for each dataset are stored with it. See
#' `data-raw/missr_benchmarks.R` in the package source.
#'
#' Each dataset also names a valid instrument for its column(s) with gaps: a
#' fully recorded column linked to the gappy column that, by construction,
#' does not affect whether values go missing. With it, [mar()] catches every
#' MNAR dataset. Without it, [mar()] catches about half.
#'
#' @format A [tibble::tibble()] with 60 rows:
#' \describe{
#'   \item{id}{Identifier, e.g. `"mnar_quakes_01"`}
#'   \item{mechanism}{The true mechanism: `"MCAR"`, `"MAR"` or `"MNAR"`}
#'   \item{source}{The complete dataset the benchmark was built from}
#'   \item{gappy}{The column(s) given missing values}
#'   \item{rule}{How the values were removed}
#'   \item{seed}{The random seed used}
#'   \item{instrument}{A valid instrument, ready to pass to [mar()] (a list
#'   column of named character vectors)}
#'   \item{data}{The dataset itself (a list column of data frames)}
#' }
#'
#' @examples
#' table(missr_benchmarks$mechanism)
#' i <- which(missr_benchmarks$id == "mnar_quakes_01")
#' d <- missr_benchmarks$data[[i]]
#' mar(d)
#' mar(d, instrument = missr_benchmarks$instrument[[i]])
"missr_benchmarks"
