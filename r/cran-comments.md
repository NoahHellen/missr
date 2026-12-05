## Submission summary

This is a major release (2.0.0). `mar()` and `mnar()` have been rewritten to
use published tests of MAR against MNAR (Wang, Lu & Liu 2023; Breunig 2019),
and all three functions now return result objects with plain-English
verdicts. The changes are listed in NEWS.md.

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
