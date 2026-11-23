# Coverage of a sampled Calendar

The part of the year the timeslices of a calendar stand for, as a
fraction of the calendar it was taken from: for a
[`filter_calendar()`](https://optimal2050.github.io/timescales/r/reference/filter_calendar.md)
sample, the fraction of the ROOT parent it retains — the time-side
mirror of
[`geoscales::geoscale_coverage()`](https://optimal2050.github.io/geoscales/r/reference/geoscale_coverage.html).
A calendar that was never sampled and leaves nothing out reports 1.

## Usage

``` r
calendar_coverage(x, weight = NULL)
```

## Arguments

- x:

  A
  [Calendar](https://optimal2050.github.io/timescales/r/reference/Calendar.md).

- weight:

  `NULL` (default) for the named value `c(total = )`, or `"total"` for
  the bare number. `"share"` and `"weight"`, the names of the two
  figures an earlier version reported, give the same number.

## Value

A single number: named `total` by default, unnamed with `weight=`.

## Details

The figure is computed from `total`, that is `share x width x weight`. A
timeslice of weight 0 is kept in the calendar and left out of the
sample: it stands for nothing and is not counted. In a calendar that was
never subset the coverage is then the part of `meta$year_fraction` the
other timeslices stand for. The number of timeslices left out is given
by
[`summary()`](https://optimal2050.github.io/timescales/r/reference/summary.Calendar.md).

## Examples

``` r
calendar_coverage(filter_calendar(calendar("s4_h24"), "SEASON", "WIN"))
#>     total 
#> 0.2465753 
```
