# Background

## Assumptions about missingness

There are three assumptions about the process by which data become
missing \[1\].

1.  *Missing completely at random* (MCAR)
2.  *Missing at random* (MAR)
3.  *Missing not at random* (MNAR)

## Probabilistic interpretation

The process by which data become missing is *random*, and so missing
data can be formalised from a probabilistic perspective.

## Mathematical formalism

The following unifies the formalisms in \[1\], \[2\], and \[3\].

- $`D`$ : $`n \times p`$ data matrix
  - $`D = (D_{obs}, D_{mis})`$
- $`D_{obs}`$ : observed values of $`D`$
- $`D_{mis}`$ : unobserved values of $`D`$
- $`M`$ : $`n \times p`$ missingness indicator matrix, where
  $`M_{ij} = 1`$ if $`D_{ij}`$ is observed and $`0`$ otherwise
- $`j`$ : distinct missing data pattern in $`M`$
- $`J`$ : total $`j`$
- $`S_j`$ : set of cases with missing data pattern $`j`$
- $`m_j`$ : number of cases in $`S_j`$
- $`p_j`$ : number of observed variables in $`S_j`$
- $`\boldsymbol{\mu}`$ : population mean vector
- $`\Sigma`$ : population covariance matrix
- $`\hat{\boldsymbol{\mu}}`$ : ML estimate of $`\boldsymbol{\mu}`$
- $`\hat{\Sigma}`$ : ML estimate of $`\Sigma`$
- $`Q_j`$ : $`p \times p_j`$ matrix indicating which variables are
  observed for pattern $`j`$
- $`\hat{\boldsymbol{\mu}}_{obs,j}`$ : subset of
  $`\hat{\boldsymbol{\mu}}`$ given by
  $`\hat{\boldsymbol{\mu}}_{obs,j} \equiv \hat{\boldsymbol{\mu}}Q_j`$
- $`\bar{D}_{obs, j}`$ : vector of sample means of observed variables in
  pattern $`j`$.
- $`\hat{\Sigma}_{obs,j}`$ : subset of $`\hat{\Sigma}`$ given by
  $`\hat{\Sigma}_{obs,j} \equiv Q_j^{\top}\hat{\Sigma} Q_j`$
- $`\tilde{\Sigma}_{obs, j}`$ : accounts for degrees of freedom in
  $`\hat{\Sigma}_{obs,j}`$ given by
  $`\tilde{\Sigma}_{obs, j} = \frac{n}{n-1}\hat{\Sigma}_{obs,j}`$
- $`d^2`$ : statistic used to test MCAR where
  $`d^2 = \sum_{j=1}^J m_j (\bar{D}_{obs, j} - \hat{\boldsymbol{\mu}}_{obs, j}) \tilde{\Sigma}_{obs, j}^{-1}
  (\bar{D}_{obs, j} - \hat{\boldsymbol{\mu}}_{obs, j})^{\top}`$ =

The definitions of MCAR, MAR, and MNAR are based on the probability
distribution of $`M`$.

- **MCAR**
  - $`P(M|D) = P(M)`$
- **MAR**
  - $`P(M|D) = P(M|D_{obs})`$
- **MNAR**
  - $`P(M|D) = P(M|D)`$

The above is summarised informally below \[1\].

| Assumption | You can predict $`M`$ with: |
|------------|-----------------------------|
| MCAR       | \-                          |
| MAR        | $`D_{obs}`$                 |
| MNAR       | $`D_{obs}`$ and $`D_{mis}`$ |

## Telling MAR from MNAR

### Why it needs an assumption

To tell MAR from MNAR you would need to know whether missingness depends
on $`D_{mis}`$, but $`D_{mis}`$ is exactly what you cannot see.
Molenberghs et al. \[5\] proved that every MNAR model has an MAR “twin”
that fits the observed data exactly as well. So no test can tell MAR
from MNAR using the data alone. Every test of MAR adds an assumption,
and [`mar()`](https://noahhellen.github.io/missr/reference/mar.md) says
which one it uses.

### The score test

Wang, Lu and Liu \[6\] assume that the chance a value $`y`$ is recorded
follows a logistic model,
$`P(M = 1 \mid x, y) = \text{logit}^{-1}(x^\top\beta + \gamma y)`$,
where $`x`$ are the fully recorded columns. MAR means $`\gamma = 0`$.
The score test checks whether $`\gamma = 0`$ using only estimates made
under MAR, so it never has to fit the hard-to-identify MNAR model.

The test gets its power from recorded information that predicts $`y`$
but is assumed not to drive missingness. When you name an instrument, it
is left out of $`x`$ in the missingness model, and the test becomes much
more powerful. Without one, only the straight-line shape of the
missingness model separates MAR from MNAR. On data from outside the
package, the score test alone then said MNAR about as often on MAR data
as on MNAR data, and a rejection can also mean that the working models
are wrong. So missr treats a score-test rejection on its own as a sign
to follow up with an instrument, never as an answer.

### The instrument test

An *instrument* is a fully recorded column that is linked to the column
with gaps but does not itself affect whether values go missing. For
example, suppose this year’s income has gaps and last year’s income is
fully recorded. Last year’s income predicts this year’s, but it is
reasonable to assume that it is this year’s income, not last year’s,
that makes people skip the question.

Under MAR, once the other recorded columns are known, the instrument
should not help predict which values are missing. Under MNAR it does,
because it carries information about the missing values.
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) checks
this with a likelihood ratio test of two logistic models, after Breunig
\[7\]. The instrument enters as a straight line and a square, so the
test also catches values going missing at both extremes.

Finding nothing only rules MNAR out if the test had enough data to find
it. missr works out the test’s power: its chance of detecting MNAR where
the odds of a value going missing double for each standard deviation of
the value. MNAR is ruled out only when the test finds nothing and the
power is at least 80%. Otherwise missr says it can’t tell, and that more
rows or a more closely linked instrument would help.

Whether a column is a valid instrument cannot be checked from the data.
The column most linked to the column with gaps is often the one that
drives its missingness, and using it would cause false alarms. So
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) never
picks one for you: it only suggests candidates. If your data has none,
consider adding one, such as the same measurement from an earlier time.

### One verdict for the whole data frame

MAR and MNAR describe the whole data frame.
[`mar()`](https://noahhellen.github.io/missr/reference/mar.md) runs its
tests once per column with gaps and adjusts all the p-values together
(Holm). It reports MNAR if any instrument test rejects, and rules MNAR
out only if it is ruled out for every column with gaps. The default
level is `alpha = 0.01`.

## When missr is confident

[`missr()`](https://noahhellen.github.io/missr/reference/missr.md)
combines the tests and only names a mechanism when it is confident:

- **Not MCAR**: Little’s test finds a difference, or the gaps follow a
  fully recorded column. The second check fits a logistic model of
  whether a value is missing on each recorded column (a spline for
  numeric columns), so it also catches gaps at both extremes of a
  recorded column, which Little’s test misses.
- **MNAR**: an instrument test finds it.
- **MAR**: not MCAR, and instrument tests rule MNAR out.
- **MCAR**: neither check finds a link, Little’s test had at least 80%
  power to find a difference of half a standard deviation, and
  instrument tests rule MNAR out.

In every other case it says it can’t tell, and what would help.

## References

\[1\] King G, Honaker J, Joseph A, Scheve K. Analyzing Incomplete
Political Science Data: An Alternative Algorithm for Multiple
Imputation. American Political Science Review. 2001 March.

\[2\] Little RJA. A Test of Missing Completely at Random for
Multivariate Data with Missing Values. Journal of the American
Statistical Association. 1988;83(404):1198-202.

\[3\] Rubin DB. Inference and Missing Data. Biometrika.
1976;63(3):581-92.

\[4\] Joseph G Ibrahim HZ, Tang N. Model Selection Criteria for
Missing-Data Problems Using the EM Algorithm. Journal of the American
Statistical Asso- ciation. 2008;103(484):1648-58. PMID: 19693282.

\[5\] Molenberghs G, Beunckens C, Sotto C, Kenward MG. Every missingness
not at random model has a missingness at random counterpart with equal
fit. Journal of the Royal Statistical Society: Series B.
2008;70(2):371-88.

\[6\] Wang H, Lu Z, Liu Y. Score test for missing at random or not under
logistic missingness models. Biometrics. 2023.

\[7\] Breunig C. Testing missing at random using instrumental variables.
Journal of Business & Economic Statistics. 2019.
