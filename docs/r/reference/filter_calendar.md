# Filter a Calendar to selected members

Keep only the leaf timeslices under the selected members of `timeframe`
— the time-side mirror of
[`geoscales::filter_geoscale()`](https://optimal2050.github.io/geoscales/r/reference/filter_geoscale.html).
Members are selected by name (`timeslice = "m01_h00"`) or by token label
(`token = "h00"`, hour 0 of every month). The kept rows keep their
`share`, `width` and `weight`, nothing is renormalized: the result is a
partial-year calendar whose `meta$year_fraction` is the part of the year
the kept timeslices stand for (use
[`calendar_share()`](https://optimal2050.github.io/timescales/r/reference/calendar_share.md)
when normalized shares are needed). The members of every timeframe are
subset to the surviving ones.

## Usage

``` r
filter_calendar(x, timeframe, timeslice = NULL, token = NULL)

# S3 method for class 'Calendar'
x[i, j, ...]

# S3 method for class '`timescales::Calendar`'
x[i, j, ...]
```

## Arguments

- x:

  A
  [Calendar](https://optimal2050.github.io/timescales/r/reference/Calendar.md)
  (the `[` method's object).

- timeframe:

  Timeframe the selected members live at.

- timeslice:

  Members of `timeframe` to keep, by name.

- token:

  Token labels of `timeframe` to keep (`"h00"`): every member carrying
  one of them is kept. Give `timeslice` or `token`, not both; `token` on
  a timeframe without a token is an error.

- i, j:

  `x[i, j]` is `filter_calendar(x, timeframe = i, timeslice = j)`.

- ...:

  Ignored (S3 signature compatibility).

## Value

A
[Calendar](https://optimal2050.github.io/timescales/r/reference/Calendar.md)
covering the selected part of the year.

## Details

A real sample (fewer leaves than the parent) is book-kept exactly like a
geoscales sample: the result is renamed
`"base[timeframe:selection-or-hash]"` (so two different samples of one
parent never collide in registries or joins), the root parent's name and
totals are recorded in `meta$parent_name`/`meta$parent_totals`, and
`meta$coverage` holds the surviving fraction of the parent's part of the
year (read it with
[`calendar_coverage()`](https://optimal2050.github.io/timescales/r/reference/calendar_coverage.md)).
Filter-of-filter composes against the root parent. A filter that keeps
everything is a true no-op: the calendar is returned unchanged.

The subset also records the calendar it was taken from in
`meta$sampled_from`: its name and identity, and the calendar itself only
when the catalog does not reproduce it (read the source with
[`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md));
a subset of a subset keeps the first record. Its `meta$coverage_class`
is `"sampled"`: the catalog classes (`complete`, `truncated`,
`averaged`) describe a design, and a subset is none of them. The
timeframes keep their names, so a subset of `d365_h24` holds `HOUR` and
one of `m12_h24` holds `HOUR` alike, with the weights of its rows.

There is no `drop_empty_timeframes=` twin of the geoscales argument: a
calendar leaftable is total (no `NA` memberships), so no timeframe can
empty out under filtering.

`cal[timeframe, timeslice]` is subsetting sugar for the selection by
name.

## Examples

``` r
win <- filter_calendar(calendar("s4_h24"), "SEASON", "WIN")
win <- calendar("s4_h24")["SEASON", "WIN"]   # same
calendar_coverage(win)
#>     total 
#> 0.2465753 

# by token label: the first hour of every season
h00 <- filter_calendar(calendar("s4_h24"), "HOUR", token = "h00")
calendar_timeslices(h00)
#> [1] "WIN_h00" "SPR_h00" "SUM_h00" "FAL_h00"

# a subset of dated hours keeps HOUR and records its source
days <- filter_calendar(calendar("d365_h24"), "YDAY", c("d015", "d196"))
calendar_timeframes(days)
#> [1] "YDAY" "HOUR"
calendar_source(days, record = TRUE)
#> $name
#> [1] "d365_h24"
#> 
#> $id
#> [1] "d365_h24@bdfea512"
#> 
```
