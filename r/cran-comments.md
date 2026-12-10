## Submission summary

This is a follow-up to 2.3.0, published on 2026-12-07. Sorry for the short
interval. It changes only how `missr()` prints its result: by default it
now explains, in plain words, what the missing-data terms mean, what it
found in the data and what that means for the user. The previous technical
print-out is still available with `verbose = TRUE`. No test, verdict or
return value changes, apart from a new `findings` element in the result.

The changes are listed in NEWS.md.

## Test environments

* local macOS (aarch64), R 4.6.2
* GitHub Actions: macOS, Windows and Ubuntu (R release), Ubuntu (R devel and
  oldrel-1)

## R CMD check results

0 errors | 0 warnings | 1 note

* "Days since last update: 3". See the submission summary above.

## revdepcheck results

missr has no reverse dependencies.

## Acronyms

MCAR: missing completely at random
MAR: missing at random
MNAR: missing not at random
