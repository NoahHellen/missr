# Simulated company data where `employees` is MNAR: firms with fewer
# employees are more likely to leave the question blank. `product_rating` is
# MCAR. `employees_last_year` is fully recorded and linked to `employees` but
# does not itself affect whether `employees` is missing, so it is a valid
# instrument for `employees`.
set.seed(19)

n <- 1000

employees_last_year <- round(pmax(10, stats::rnorm(n, mean = 250, sd = 90)))
sales <- round(pmax(1, 0.08 * employees_last_year + stats::rnorm(n, 0, 4)), 2)
marketing_spend <- round(stats::rexp(n, rate = 0.2), 2)
gross_profit <- round(0.3 * sales + stats::rnorm(n, 0, 2), 2)
employees <- round(pmax(
  5, 0.9 * employees_last_year + 0.8 * sales + stats::rnorm(n, 0, 45)
))
product_rating <- round(stats::runif(n, min = 0, max = 10), 1)

companydata <- data.frame(
  sales = sales,
  marketing_spend = marketing_spend,
  product_rating = product_rating,
  employees = employees,
  employees_last_year = employees_last_year,
  gross_profit = gross_profit
)

# MNAR: the chance `employees` is missing depends on `employees` itself.
z <- (employees - mean(employees)) / stats::sd(employees)
miss_employees <- stats::runif(n) < stats::plogis(-1 - 1.5 * z)
companydata$employees[miss_employees] <- NA

# MCAR: 10% of `product_rating` missing at random.
companydata$product_rating[sample(seq_len(n), size = 0.1 * n)] <- NA

save(companydata, file = "data/companydata.rda", compress = "xz")
