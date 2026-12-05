## Submission summary

This release (2.1.0) follows 1.0.1 on CRAN; 2.0.0 was never submitted.
`mar()` and `mnar()` have been rewritten to use published tests of MAR
against MNAR (Wang, Lu & Liu 2023; Breunig 2019), all functions now return
result objects with plain-English verdicts, and a new `missr()` function runs
the tests in one call. The changes are listed in NEWS.md.

## Test environments

* local macOS (aarch64), R 4.6.2
* GitHub Actions: macOS, Windows and Ubuntu (R release), Ubuntu (R devel and
  oldrel-1)

## R CMD check results

0 errors | 0 warnings | 0 notes

## revdepcheck results

missr has no reverse dependencies.

## Acronyms

MCAR: missing completely at random
MAR: missing at random
MNAR: missing not at random
