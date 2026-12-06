## Submission summary

This is a quick follow-up to 2.1.0, which was published on 2026-12-05.
Sorry for the short interval. Testing 2.1.0 on real datasets right after
release showed two problems we did not want to leave on CRAN:

* `mcar()` and `missr()` crashed on common real data (a column with only one
  recorded value, or rows where every value is missing).
* `missr()` often stated a wrong answer as if it were reliable, e.g. calling
  data that are missing at random "MNAR". On 2,500 simulated datasets it
  gave a wrong answer 39% of the time with an instrument and 56% without.

2.2.0 fixes the crashes and only reports a mechanism when the tests support
it, saying otherwise that it can't tell and what would help. Wrong answers
on the same simulated datasets fell below 1%. The changes are listed in
NEWS.md.

## Test environments

* local macOS (aarch64), R 4.6.2
* GitHub Actions: macOS, Windows and Ubuntu (R release), Ubuntu (R devel and
  oldrel-1)

## R CMD check results

0 errors | 0 warnings | 1 note

* "Days since last update: 1". See the submission summary above.

## revdepcheck results

missr has no reverse dependencies.

## Acronyms

MCAR: missing completely at random
MAR: missing at random
MNAR: missing not at random
