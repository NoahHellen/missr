# missr: Test Missing Data Mechanisms (MCAR, MAR, MNAR)

Test whether missing data are missing completely at random (MCAR),
missing at random (MAR), or missing not at random (MNAR), with
plain-English verdicts. MCAR is tested with Little's test (Little 1988)
[doi:10.1080/01621459.1988.10478722](https://doi.org/10.1080/01621459.1988.10478722)
. MAR and MNAR cannot be told apart from the data alone, so the MAR
tests rest on stated assumptions: a logistic missingness model for the
score test of Wang, Lu and Liu (2023)
[doi:10.1111/biom.13666](https://doi.org/10.1111/biom.13666) , and
optionally a user-named instrumental variable after Breunig (2019)
[doi:10.1080/07350015.2017.1302879](https://doi.org/10.1080/07350015.2017.1302879)
. A single function runs both checks and reports which mechanism the
data are most consistent with. Includes benchmark datasets with known
missing data mechanisms.

## See also

Useful links:

- <https://github.com/NoahHellen/missr>

- <https://noahhellen.github.io/missr/>

- Report bugs at <https://github.com/NoahHellen/missr/issues>

## Author

**Maintainer**: Noah William Trelawny Hellen <noahhellen@gmail.com>
\[copyright holder\]

Authors:

- Noah William Trelawny Hellen <noahhellen@gmail.com> \[copyright
  holder\]
