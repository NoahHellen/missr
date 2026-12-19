## Submission summary

This is a feature release following 2.3.1 (published 2026-12-10). In
large questionnaires (skip logic, many category questions), most columns
could not be tested; this release makes such data testable. Before testing, missr now recognises questions that were not
asked (skip logic), tests ordered and unordered categories, and handles
columns with few gaps; it states every such assumption in the print-out.
`missr(model = TRUE)` gives its best guess for data beyond its model's
training range by averaging over small pieces of the data, and `missr()`
adds a plainly marked "likely story" behind the gaps, with a new `labels`
argument. Results on data without that structure are unchanged; the
details are in NEWS.md.

## Test environments

* local macOS (aarch64), R 4.6.2
* GitHub Actions: macOS, Windows and Ubuntu (R release), Ubuntu (R devel and
  oldrel-1)

## R CMD check results

0 errors | 0 warnings | 0 notes

The PDF manual could not be built locally (no LaTeX installed); the Rd
files contain only ASCII characters.

## revdepcheck results

missr has no reverse dependencies.

## Acronyms

MCAR: missing completely at random
MAR: missing at random
MNAR: missing not at random
