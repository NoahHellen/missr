# Plan: rewrite `mar()` and `mnar()` in missr

## Context

missr's current `mar()` does not test MAR. It runs one `lm()` per column on each missing-data flag, includes the column itself as a predictor, and keeps the smallest p-value with no correction. All it can show is "not MCAR". `mnar()` then labels data MNAR by elimination, which the papers rule out. The research (`reports/Formal tests for MAR missingness.md`) found that MAR vs MNAR can't be tested from the data alone (Molenberghs et al. 2008). It can be tested if you add one of two things:

- **A model assumption.** This is the score test of Wang, Lu & Liu (2023, *Biometrics*, doi:10.1111/biom.13666). The user brings nothing extra.
- **An instrument.** This is a complete column that is correlated with the gappy column and affects missingness only through it (Breunig 2019, *JBES*, doi:10.1080/07350015.2017.1302879). The user names it.

Decisions agreed in chat:
- `mar()` and `mnar()` run the **same tests**. They return the same numbers, worded from opposite sides.
- MAR and MNAR describe the **whole data frame**. Tests run per gappy column. If any column rejects (after Holm correction), the overall verdict is "evidence of MNAR".
- `mcar()` is unchanged. `mnar()` is kept, not deprecated, and no longer uses elimination.
- Return value: `list(overall = <1-row tibble>, tests = <tibble>)`.
- `companydata` is rebuilt so it really is MNAR.
- The package title and description are softened.

The package lives in `r/` (paths below are relative to it). R is **not installed** on this machine. It must be installed (`brew install r`) before anything can be run.

## Step 0: save this plan into the project
Copy this file to `../plans/mar_mnar_rewrite.md`, at the project root, outside the package.

## Step 1: shared test engine, new file `R/mar-tests.R` (internal, not exported)

- `check_input(data)`: the 3 existing checks, with the same error and warning messages as `R/mar.R`. They are copied so the existing tests still pass.
- `prepare_data(data)`: turn character columns into factors. Find gappy columns and complete columns. **Use `stats::model.matrix()` for predictors** instead of `data.matrix()`, so that factors become dummy variables, not integer codes.
- `score_test(y, X)`: the S2 test from Wang, Lu & Liu, Section 2.2 / Theorem 2.
  - d = 1 means observed. Fit the logistic model `glm(d ~ X, binomial)` to get π̂ᵢ. Fit the linear model `lm(y ~ X)` on observed rows to get μ̂ᵢ = xᵢᵀθ̂, so ∇μ = xᵢ.
  - S = Σ [ dᵢ(1−π̂ᵢ)yᵢ − (1−dᵢ)π̂ᵢμ̂ᵢ ].
  - Variance: σ̂² = Â₂ + B̂₄ − Â₁ᵀÂ⁻¹Â₁ + B̂₃ᵀĈ₁⁻¹Ĉ₂Ĉ₁⁻¹B̂₃ − 2B̂₃ᵀĈ₁⁻¹Ĉ₃. Use the paper's estimators: the arXiv version is at `../literature/Wang_2021_ScoreTestMARorNot.pdf`, p.8. **Check every term against the Biometrics version** (`../literature/Wang_2023_ScoreTestMARorNot_Biometrics.pdf`) before coding.
  - z = S / (√n σ̂). The two-sided p-value is `2 * pnorm(-abs(z))`.
  - Gappy column not numeric (a factor with more than 2 levels): return NA with the note "Not testable: score test needs a numeric column".
- `instrument_test(m, X, w)`: fit `glm(m ~ X)` and `glm(m ~ X + w)` (binomial) and compare them with `anova(..., test = "LRT")`. X = complete columns minus w.
  - Also report instrument strength: the correlation of w with y among observed rows.
  - If |r| < 0.3, add the note "Weak instrument: low power". The 0.3 cut-off is my choice, based on Breunig's Table 2, where ρ = 0.3 gave 9–15% power.
- `run_mar_tests(data, instrument, alpha)`:
  - Loop over gappy columns. Always run the score test. Run the instrument test when the column is named in `instrument`.
  - Apply `p.adjust(p, "holm")` across **all** tests in the call.
  - Return the raw tests tibble and the overall reject flag, plus which variables drove it.
  - If there are no complete columns, the score test gives NA with the note "Not testable: no complete columns". With no predictors the statistic is always zero (I checked this algebraically).
- Validate `instrument`: it must be a named character vector, e.g. `c(employees = "employees_last_year")`. Names must be gappy columns. Values must be complete numeric columns and must not be the gappy column itself. Give clear `stop()` messages.

## Step 2: `R/mar.R` and `R/mnar.R`

- Signature: `mar(data, instrument = NULL, alpha = 0.05, debug = FALSE)`, and the same for `mnar()`. Keep the `debug` + `options()` pattern from `R/mcar.R`.
- Both call `run_mar_tests()` and add wording from one shared lookup:

| Result | `mar()` | `mnar()` |
|---|---|---|
| reject | "MAR unlikely" | "Evidence of MNAR" |
| no reject | "No evidence against MAR" | "No evidence of MNAR (not ruled out)" |
| NA | "Not testable: …" | "Not testable: …" |

- `$tests` columns: `variable`, `test` ("score" or "instrument"), `instrument`, `statistic`, `p_value`, `p_adjusted`, `conclusion`, `note`.
- `$overall` columns: `verdict` and `driven_by` (a comma-separated list of the variables that rejected).
- Delete the old one-predictor `lm()` code.
- Roxygen docs should state:
  - the null hypothesis (MAR);
  - the assumption behind each test;
  - that "no evidence against" ≠ proof;
  - that the score test has no power if the complete columns don't predict the gappy column;
  - the per-column caveat: testing against complete columns only is slightly stricter than Rubin's MAR;
  - references to Wang, Lu & Liu 2023, Breunig 2019 and Molenberghs et al. 2008.

## Step 3: rebuild `companydata` (`data-raw/companydata.R`, `R/data.R`)

- Make `employees` depend on `sales` and `gross_profit`. The score test needs complete columns that predict the gappy column.
- Make `employees` **MNAR**: firms with fewer employees are more likely to leave it blank. Use a logistic model in `employees`.
- Add the complete instrument `employees_last_year`, strongly correlated with `employees` (r ≈ 0.8).
- Keep `product_rating` MCAR.
- Set n to about 1000 so both tests reject reliably. Keep `set.seed()`.
- Re-run the script with `usethis::use_data()`, then update the `@format` docs in `R/data.R` (they currently say MNAR without explaining why).

## Step 4: tests (`tests/testthat/test-mar.R`, `test-mnar.R`)

- Keep the existing input-check tests.
- New tests:
  - Bad `instrument` input gives the right errors.
  - Holm values equal `p.adjust()`.
  - `mar()` and `mnar()` give identical p-values with different `conclusion` text.
  - No complete columns gives NA with "Not testable".
  - A factor gappy column gives NA for the score test.
  - Weak instrument gives the weak-instrument note.
- Known-answer tests (`skip_on_cran()`), using simulated data inside the test with `set.seed()`:
  - strong MNAR with n = 2000 rejects;
  - MAR does not reject;
  - `mnar(companydata, instrument = c(employees = "employees_last_year"))$overall$verdict == "Evidence of MNAR"`.
- Remove the `mnar()` tests that check `mcar()` statistics on `companydata`. `mnar()` no longer calls `mcar()`, and the data changed. If `mcar()` needs a regression test on another dataset, add it to `test-mcar.R`.

## Step 5: docs and metadata

- `DESCRIPTION`: Title "Test Missing Data Mechanisms (MCAR, MAR, MNAR)". Rewrite the Description to say the MAR/MNAR tests rest on stated assumptions, and cite the dois for Little 1988, Wang et al. 2023 and Breunig 2019. Leave the version at 1.0.1.9000 for now and bump to 2.0.0 at release.
- `NEWS.md`: a "Breaking changes" entry covering the new `mar()` and `mnar()` output, the `companydata` rebuild, and the removal of the elimination rule.
- `vignettes/background.Rmd`: add a short section covering:
  - why MAR vs MNAR needs an assumption (the missing values aren't there to regress on);
  - the instrument idea, using the inc23/inc24 example;
  - the score test idea;
  - the whole-data verdict.
- `vignettes/introduction.Rmd`, `README.Rmd`: new examples, then re-knit `README.md`.
- Regenerate `man/` and `NAMESPACE` with `devtools::document()`.

## Step 6: simulation check (not shipped)

New `simulations/mar_size_power.R`, added to `.Rbuildignore`, with 1000 repeats at n = 500 and n = 1000:
- **MAR data:** the false-alarm rate of each test should be about 5%.
- **MNAR data:** report power.
- **Instrument test:** use Breunig's design with ρ = 0.3 and 0.7.
- **Two gappy columns:** check that the per-column score test keeps about 5% (the paper doesn't cover this case).
- **Several tests together:** check that the overall Holm verdict keeps about 5% under MAR.

Optional: if the user gets the authors' code from the Biometrics supporting information, compare our S2 numbers with theirs on the same data.

## Verification

1. Install R, then run `devtools::install_deps()` in `r/`.
2. `devtools::document()`, then `devtools::test()`: all tests pass.
3. `devtools::check()`: no errors or warnings. Watch for a note about `stats` not being listed in Imports, and add it if needed.
4. `Rscript simulations/mar_size_power.R`: false-alarm rates fall within about 3.5–6.5% at 1000 repeats.
5. Run by hand:
   - `mar(companydata, instrument = c(employees = "employees_last_year"))` should show "MAR unlikely", driven by `employees`.
   - `mar(healthcheck)` should run without error.

## Decisions from the 2026-12-05 grilling session (these override the steps above)

**Process**
- Work on branch `v2-mar-mnar`. The package move into `r/` was committed on its own first.
- Submit to CRAN as 2.0.0 only once every gate below passes, even if that slips past the target day.
- Noah submits (`devtools::submit_cran()`), because CRAN emails the maintainer a confirmation link.

**User experience**
- `mar()`, `mnar()` and `mcar()` all return a classed result (`missr_result`), a list that always holds every number. `verbose` (default `FALSE`) only changes what `print()` shows:
  - `FALSE`: one plain-English sentence.
  - `TRUE`: the same sentence plus a statistics table, the hypotheses and the assumptions.
- `mar()` and `mnar()` share one set of verdict sentences, phrased around MNAR:
  - "Evidence of MNAR in `x`."
  - "No evidence of MNAR: consistent with MAR (this does not prove MAR)."
  - "Could not test: <reason>."
- The old "MAR unlikely" wording is dropped. A test can only fail to find a problem with MAR, never prove MAR.
- `mcar()` gets the same treatment: "Evidence the data are not MCAR" / "No evidence against MCAR". Its numbers are unchanged.
- **Instruments are never chosen automatically.** Whether a column is a valid instrument can't be checked from the data, and a wrongly chosen one makes the test cry MNAR on MAR data. When `instrument = NULL`:
  - only the score test runs;
  - the output lists *candidate* instruments (complete numeric columns with |r| >= 0.3 against the gappy column);
  - it explains in one line what an instrument is: "a fully recorded column that's linked to the column with gaps but doesn't affect whether values go missing".
- Users name an instrument as `instrument = c(employees = "employees_last_year")`.

**Validation gates (all must pass before submitting)**
- The shipped dataset `missr_benchmarks` is a list of 60 datasets: 20 MCAR, 20 MAR and 20 clear-cut MNAR. Each is labelled with its true mechanism.
  - They are built from real, complete datasets that ship with R (`datasets::quakes`, `MASS::Boston`, `datasets::faithful`), with values removed by rules we choose, so the true mechanism is certain.
  - Each dataset's source and rule is recorded in `data-raw/missr_benchmarks.R` and `R/data.R`.
  - `mtcars` was rejected: 32 rows is too few for any test to detect anything.
  - No online "real MNAR" datasets: no real dataset has a provably known mechanism.
- Gate A (testthat, `skip_on_cran()`):
  - at most 2 of the 40 MCAR/MAR datasets may be flagged as MNAR (about 5%);
  - all 20 clear-cut MNAR datasets must be flagged;
  - `mcar()` follows the answer key, with the same 1-in-20 tolerance on MCAR data.
- Answer key:

  | True mechanism | `mcar()` | `mar()` / `mnar()` |
  |---|---|---|
  | MCAR | no reject | No evidence of MNAR |
  | MAR | reject | No evidence of MNAR |
  | MNAR | reject | Evidence of MNAR |

- Gate B: a private release script, `simulations/mar_size_power.R`, not shipped. It builds 500 fresh copies of each scenario:
  - false alarms on MCAR/MAR must fall within 3–7.5%;
  - the catch rate on strong MNAR must be ≥ 95%;
  - weak MNAR rates are reported only.
- The five existing example datasets must each come out as labelled. `companydata` is rebuilt as MNAR, and `healthcheck` is strengthened if `mcar()` can't detect it. `testscores` stays as the no-missing-data example.

**Update, later on 2026-12-05: MNAR needs an instrument (option A chosen)**
- Our score test matches all 8 published results in Wang, Lu & Liu (2023). Its power comes from recorded information that is left *out* of the missingness model (an instrument, or a curved term). With the same covariates in both models it has almost no power: 9% where the paper reports 93%.
- Final design:
  - missingness model: linear logistic, minus the instrument;
  - mean model: natural splines (df 3), including the instrument;
  - instrument test: likelihood ratio test, with spline covariates.
- Benchmarks no longer use `faithful`; `MASS::nlschools` replaces it. Each design names a valid instrument, stored in `missr_benchmarks$instrument`.
- Gate A, as now enforced:
  - with instruments: at most 2 of the 40 MCAR/MAR datasets flagged, and all 20 MNAR caught;
  - without instruments: at most 2 of 40 MCAR/MAR flagged, with the MNAR catch rate reported (about half), not gated.
- Measured: with instruments 1/40 and 20/20; without, 1/40 and 11/20. `mcar()` gets all 60 right.
- Gate B's lower bound (3%) was dropped. With an instrument, two correlated tests are Holm-adjusted together, so the false-alarm rate sits around 2–3%. That is conservative, not wrong.
- UX: when no MNAR is found and no instrument was given, the printout shows a short tip. It explains what an instrument is, suggests one from the data if any qualifies ("Try: mar(data, instrument = ...)"), and otherwise suggests adding one to the data.
- Auto-picking was tested and rejected: picking the most correlated column wrongly reported MNAR on 5 of 8 MAR datasets.

**Credits**: NEWS.md thanks Amr Mahmoud for suggesting categorical predictors and p-value adjustment.

## Notes for later
- **2.1.0 idea:** a single entry point, `missr(data)`, that runs `mcar()` then `mar()` and prints one verdict ("Consistent with MCAR" / "Not MCAR, consistent with MAR" / "Evidence of MNAR"). Deferred to keep 2.0.0 small.
- The GitHub Actions workflows still assume the package is at the repo root. They need `working-directory: r` after the move.

## Not in this change
- The `n/(n-1)` mismatch between the `mcar()` code and the vignette formula.
- The follow-up test (Noonan et al. 2022) and the two-gappy-column "free check" (Bojinov et al. 2020).
- Sensitivity-analysis helpers.
