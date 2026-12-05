# Print a missr result

Print a missr result

## Usage

``` r
# S3 method for class 'missr_result'
print(x, verbose = x$verbose, ...)

# S3 method for class 'missr_mar'
print(x, verbose = x$verbose, ...)

# S3 method for class 'missr_mcar'
print(x, verbose = x$verbose, ...)
```

## Arguments

- x:

  A result from
  [`missr()`](https://noahhellen.github.io/missr/reference/missr.md),
  [`mar()`](https://noahhellen.github.io/missr/reference/mar.md),
  [`mnar()`](https://noahhellen.github.io/missr/reference/mnar.md) or
  [`mcar()`](https://noahhellen.github.io/missr/reference/mcar.md).

- verbose:

  Show the statistics behind the verdict? Defaults to the `verbose`
  value used when the result was created.

- ...:

  Ignored.

## Value

`x`, invisibly.
