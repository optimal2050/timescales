# Duration shares at a timeframe

The parts of the year the leaf timeslices stand for (`total`, that is
`share x width x weight`) summed to the members of a timeframe and
normalized — the time-side mirror of
[`geoscales::geoscale_share()`](https://optimal2050.github.io/geoscales/r/reference/geoscale_share.html).
One row per member (`m01_h00` at `HOUR`). Without `within`, shares sum
to 1 over the whole calendar; with `within` (a coarser timeframe), they
sum to 1 inside each parent member. A timeslice left out (weight 0) has
the share 0.

## Usage

``` r
calendar_share(x, timeframe, within = NULL)
```

## Arguments

- x:

  A
  [Calendar](https://optimal2050.github.io/timescales/r/reference/Calendar.md).

- timeframe:

  Timeframe to aggregate the shares at.

- within:

  Optional coarser timeframe to normalize within.

## Value

A `data.frame` with the `timeframe` column (and the `within` column when
given) plus `share`.

## Examples

``` r
calendar_share(calendar("m12"), "MONTH")
#>    MONTH      share
#> 1    m01 0.08493151
#> 2    m02 0.07671233
#> 3    m03 0.08493151
#> 4    m04 0.08219178
#> 5    m05 0.08493151
#> 6    m06 0.08219178
#> 7    m07 0.08493151
#> 8    m08 0.08493151
#> 9    m09 0.08219178
#> 10   m10 0.08493151
#> 11   m11 0.08219178
#> 12   m12 0.08493151
calendar_share(calendar("q4_h24"), "HOUR", within = "QUARTER")
#>    QUARTER   HOUR      share
#> 1       Q1 Q1_h00 0.04166667
#> 2       Q1 Q1_h01 0.04166667
#> 3       Q1 Q1_h02 0.04166667
#> 4       Q1 Q1_h03 0.04166667
#> 5       Q1 Q1_h04 0.04166667
#> 6       Q1 Q1_h05 0.04166667
#> 7       Q1 Q1_h06 0.04166667
#> 8       Q1 Q1_h07 0.04166667
#> 9       Q1 Q1_h08 0.04166667
#> 10      Q1 Q1_h09 0.04166667
#> 11      Q1 Q1_h10 0.04166667
#> 12      Q1 Q1_h11 0.04166667
#> 13      Q1 Q1_h12 0.04166667
#> 14      Q1 Q1_h13 0.04166667
#> 15      Q1 Q1_h14 0.04166667
#> 16      Q1 Q1_h15 0.04166667
#> 17      Q1 Q1_h16 0.04166667
#> 18      Q1 Q1_h17 0.04166667
#> 19      Q1 Q1_h18 0.04166667
#> 20      Q1 Q1_h19 0.04166667
#> 21      Q1 Q1_h20 0.04166667
#> 22      Q1 Q1_h21 0.04166667
#> 23      Q1 Q1_h22 0.04166667
#> 24      Q1 Q1_h23 0.04166667
#> 25      Q2 Q2_h00 0.04166667
#> 26      Q2 Q2_h01 0.04166667
#> 27      Q2 Q2_h02 0.04166667
#> 28      Q2 Q2_h03 0.04166667
#> 29      Q2 Q2_h04 0.04166667
#> 30      Q2 Q2_h05 0.04166667
#> 31      Q2 Q2_h06 0.04166667
#> 32      Q2 Q2_h07 0.04166667
#> 33      Q2 Q2_h08 0.04166667
#> 34      Q2 Q2_h09 0.04166667
#> 35      Q2 Q2_h10 0.04166667
#> 36      Q2 Q2_h11 0.04166667
#> 37      Q2 Q2_h12 0.04166667
#> 38      Q2 Q2_h13 0.04166667
#> 39      Q2 Q2_h14 0.04166667
#> 40      Q2 Q2_h15 0.04166667
#> 41      Q2 Q2_h16 0.04166667
#> 42      Q2 Q2_h17 0.04166667
#> 43      Q2 Q2_h18 0.04166667
#> 44      Q2 Q2_h19 0.04166667
#> 45      Q2 Q2_h20 0.04166667
#> 46      Q2 Q2_h21 0.04166667
#> 47      Q2 Q2_h22 0.04166667
#> 48      Q2 Q2_h23 0.04166667
#> 49      Q3 Q3_h00 0.04166667
#> 50      Q3 Q3_h01 0.04166667
#> 51      Q3 Q3_h02 0.04166667
#> 52      Q3 Q3_h03 0.04166667
#> 53      Q3 Q3_h04 0.04166667
#> 54      Q3 Q3_h05 0.04166667
#> 55      Q3 Q3_h06 0.04166667
#> 56      Q3 Q3_h07 0.04166667
#> 57      Q3 Q3_h08 0.04166667
#> 58      Q3 Q3_h09 0.04166667
#> 59      Q3 Q3_h10 0.04166667
#> 60      Q3 Q3_h11 0.04166667
#> 61      Q3 Q3_h12 0.04166667
#> 62      Q3 Q3_h13 0.04166667
#> 63      Q3 Q3_h14 0.04166667
#> 64      Q3 Q3_h15 0.04166667
#> 65      Q3 Q3_h16 0.04166667
#> 66      Q3 Q3_h17 0.04166667
#> 67      Q3 Q3_h18 0.04166667
#> 68      Q3 Q3_h19 0.04166667
#> 69      Q3 Q3_h20 0.04166667
#> 70      Q3 Q3_h21 0.04166667
#> 71      Q3 Q3_h22 0.04166667
#> 72      Q3 Q3_h23 0.04166667
#> 73      Q4 Q4_h00 0.04166667
#> 74      Q4 Q4_h01 0.04166667
#> 75      Q4 Q4_h02 0.04166667
#> 76      Q4 Q4_h03 0.04166667
#> 77      Q4 Q4_h04 0.04166667
#> 78      Q4 Q4_h05 0.04166667
#> 79      Q4 Q4_h06 0.04166667
#> 80      Q4 Q4_h07 0.04166667
#> 81      Q4 Q4_h08 0.04166667
#> 82      Q4 Q4_h09 0.04166667
#> 83      Q4 Q4_h10 0.04166667
#> 84      Q4 Q4_h11 0.04166667
#> 85      Q4 Q4_h12 0.04166667
#> 86      Q4 Q4_h13 0.04166667
#> 87      Q4 Q4_h14 0.04166667
#> 88      Q4 Q4_h15 0.04166667
#> 89      Q4 Q4_h16 0.04166667
#> 90      Q4 Q4_h17 0.04166667
#> 91      Q4 Q4_h18 0.04166667
#> 92      Q4 Q4_h19 0.04166667
#> 93      Q4 Q4_h20 0.04166667
#> 94      Q4 Q4_h21 0.04166667
#> 95      Q4 Q4_h22 0.04166667
#> 96      Q4 Q4_h23 0.04166667
```
