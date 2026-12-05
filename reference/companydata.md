# Simulated company data (MNAR)

A toy dataset with typical company metrics across various firms.
`employees` is missing not at random (MNAR): firms with fewer employees
are more likely to leave it blank. `product_rating` is missing
completely at random (10 percent of rows). `employees_last_year` is
fully recorded and linked to `employees` without affecting whether it is
missing, so it is a valid instrument for `employees` in
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) and
[`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md). See
`data-raw/companydata.R` in the package source.

## Usage

``` r
companydata
```

## Format

A 1000 x 6 data frame:

- sales:

  Sales in the last fiscal year (USD, million)

- marketing_spend:

  Marketing spend in last fiscal year (USD, million)

- product_rating:

  Average rating across all products (MCAR gaps)

- employees:

  Total employee count this fiscal year (MNAR gaps)

- employees_last_year:

  Total employee count in the previous fiscal year (fully recorded)

- gross_profit:

  Gross profit in last fiscal year (USD, million)
