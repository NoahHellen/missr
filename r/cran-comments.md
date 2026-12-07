## Submission summary

This is a follow-up to 2.2.0, published on 2026-12-07. Sorry for the short
interval. It does two things:

* Fixes a crash: `mcar()` and `missr()` failed with an error when one column
  is an exact linear combination of others (e.g. a total next to its parts),
  which is common in real data. Such columns are now left out of Little's
  test with a warning.
* Adds an opt-in, experimental argument `missr(model = TRUE)`, which gives
  a best guess with an estimated probability when the formal tests can't
  settle the mechanism. The default behaviour is unchanged.

The changes are listed in NEWS.md.

## Test environments

* local macOS (aarch64), R 4.6.2
* GitHub Actions: macOS, Windows and Ubuntu (R release), Ubuntu (R devel and
  oldrel-1)

## R CMD check results

0 errors | 0 warnings | 1 note

* "Days since last update: 0". See the submission summary above.

## revdepcheck results

missr has no reverse dependencies.

## Acronyms

MCAR: missing completely at random
MAR: missing at random
MNAR: missing not at random
