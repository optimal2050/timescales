# Immediate parent-child pairs of a Calendar hierarchy

One row per (parent member, child member) pair between each consecutive
timeframe pair — the time-side mirror of
[`geoscales::geoscale_family()`](https://optimal2050.github.io/geoscales/r/reference/geoscale_family.html).
Members are nodes of the hierarchy, so every child has exactly one
parent: the parent of `m01_h00` at `MONTH` is `m01`.

## Usage

``` r
calendar_family(x, parent = NULL, child = NULL)
```

## Arguments

- x:

  A
  [Calendar](https://optimal2050.github.io/timescales/r/reference/Calendar.md).

- parent, child:

  Optional timeframe names restricting the output to one hierarchy step.

## Value

`data.frame(parent_timeframe, parent, child_timeframe, child)`.

## Examples

``` r
calendar_family(calendar("q4_h24"))
#>    parent_timeframe parent child_timeframe  child
#> 1           QUARTER     Q1            HOUR Q1_h00
#> 2           QUARTER     Q1            HOUR Q1_h01
#> 3           QUARTER     Q1            HOUR Q1_h02
#> 4           QUARTER     Q1            HOUR Q1_h03
#> 5           QUARTER     Q1            HOUR Q1_h04
#> 6           QUARTER     Q1            HOUR Q1_h05
#> 7           QUARTER     Q1            HOUR Q1_h06
#> 8           QUARTER     Q1            HOUR Q1_h07
#> 9           QUARTER     Q1            HOUR Q1_h08
#> 10          QUARTER     Q1            HOUR Q1_h09
#> 11          QUARTER     Q1            HOUR Q1_h10
#> 12          QUARTER     Q1            HOUR Q1_h11
#> 13          QUARTER     Q1            HOUR Q1_h12
#> 14          QUARTER     Q1            HOUR Q1_h13
#> 15          QUARTER     Q1            HOUR Q1_h14
#> 16          QUARTER     Q1            HOUR Q1_h15
#> 17          QUARTER     Q1            HOUR Q1_h16
#> 18          QUARTER     Q1            HOUR Q1_h17
#> 19          QUARTER     Q1            HOUR Q1_h18
#> 20          QUARTER     Q1            HOUR Q1_h19
#> 21          QUARTER     Q1            HOUR Q1_h20
#> 22          QUARTER     Q1            HOUR Q1_h21
#> 23          QUARTER     Q1            HOUR Q1_h22
#> 24          QUARTER     Q1            HOUR Q1_h23
#> 25          QUARTER     Q2            HOUR Q2_h00
#> 26          QUARTER     Q2            HOUR Q2_h01
#> 27          QUARTER     Q2            HOUR Q2_h02
#> 28          QUARTER     Q2            HOUR Q2_h03
#> 29          QUARTER     Q2            HOUR Q2_h04
#> 30          QUARTER     Q2            HOUR Q2_h05
#> 31          QUARTER     Q2            HOUR Q2_h06
#> 32          QUARTER     Q2            HOUR Q2_h07
#> 33          QUARTER     Q2            HOUR Q2_h08
#> 34          QUARTER     Q2            HOUR Q2_h09
#> 35          QUARTER     Q2            HOUR Q2_h10
#> 36          QUARTER     Q2            HOUR Q2_h11
#> 37          QUARTER     Q2            HOUR Q2_h12
#> 38          QUARTER     Q2            HOUR Q2_h13
#> 39          QUARTER     Q2            HOUR Q2_h14
#> 40          QUARTER     Q2            HOUR Q2_h15
#> 41          QUARTER     Q2            HOUR Q2_h16
#> 42          QUARTER     Q2            HOUR Q2_h17
#> 43          QUARTER     Q2            HOUR Q2_h18
#> 44          QUARTER     Q2            HOUR Q2_h19
#> 45          QUARTER     Q2            HOUR Q2_h20
#> 46          QUARTER     Q2            HOUR Q2_h21
#> 47          QUARTER     Q2            HOUR Q2_h22
#> 48          QUARTER     Q2            HOUR Q2_h23
#> 49          QUARTER     Q3            HOUR Q3_h00
#> 50          QUARTER     Q3            HOUR Q3_h01
#> 51          QUARTER     Q3            HOUR Q3_h02
#> 52          QUARTER     Q3            HOUR Q3_h03
#> 53          QUARTER     Q3            HOUR Q3_h04
#> 54          QUARTER     Q3            HOUR Q3_h05
#> 55          QUARTER     Q3            HOUR Q3_h06
#> 56          QUARTER     Q3            HOUR Q3_h07
#> 57          QUARTER     Q3            HOUR Q3_h08
#> 58          QUARTER     Q3            HOUR Q3_h09
#> 59          QUARTER     Q3            HOUR Q3_h10
#> 60          QUARTER     Q3            HOUR Q3_h11
#> 61          QUARTER     Q3            HOUR Q3_h12
#> 62          QUARTER     Q3            HOUR Q3_h13
#> 63          QUARTER     Q3            HOUR Q3_h14
#> 64          QUARTER     Q3            HOUR Q3_h15
#> 65          QUARTER     Q3            HOUR Q3_h16
#> 66          QUARTER     Q3            HOUR Q3_h17
#> 67          QUARTER     Q3            HOUR Q3_h18
#> 68          QUARTER     Q3            HOUR Q3_h19
#> 69          QUARTER     Q3            HOUR Q3_h20
#> 70          QUARTER     Q3            HOUR Q3_h21
#> 71          QUARTER     Q3            HOUR Q3_h22
#> 72          QUARTER     Q3            HOUR Q3_h23
#> 73          QUARTER     Q4            HOUR Q4_h00
#> 74          QUARTER     Q4            HOUR Q4_h01
#> 75          QUARTER     Q4            HOUR Q4_h02
#> 76          QUARTER     Q4            HOUR Q4_h03
#> 77          QUARTER     Q4            HOUR Q4_h04
#> 78          QUARTER     Q4            HOUR Q4_h05
#> 79          QUARTER     Q4            HOUR Q4_h06
#> 80          QUARTER     Q4            HOUR Q4_h07
#> 81          QUARTER     Q4            HOUR Q4_h08
#> 82          QUARTER     Q4            HOUR Q4_h09
#> 83          QUARTER     Q4            HOUR Q4_h10
#> 84          QUARTER     Q4            HOUR Q4_h11
#> 85          QUARTER     Q4            HOUR Q4_h12
#> 86          QUARTER     Q4            HOUR Q4_h13
#> 87          QUARTER     Q4            HOUR Q4_h14
#> 88          QUARTER     Q4            HOUR Q4_h15
#> 89          QUARTER     Q4            HOUR Q4_h16
#> 90          QUARTER     Q4            HOUR Q4_h17
#> 91          QUARTER     Q4            HOUR Q4_h18
#> 92          QUARTER     Q4            HOUR Q4_h19
#> 93          QUARTER     Q4            HOUR Q4_h20
#> 94          QUARTER     Q4            HOUR Q4_h21
#> 95          QUARTER     Q4            HOUR Q4_h22
#> 96          QUARTER     Q4            HOUR Q4_h23
```
