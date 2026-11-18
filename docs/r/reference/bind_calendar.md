# Bind a table to a Calendar

Records, on the timeslice column itself, which
[`Calendar`](https://optimal2050.github.io/timescales/r/reference/Calendar.md)
its labels belong to. The labels alone cannot say that: `d001_h00` is a
timeslice of every calendar built on days and hours, whether a full year
or a sample of it. A bound column still behaves as a character vector
and keeps the link through row subsetting,
[`mutate()`](https://dplyr.tidyverse.org/reference/mutate.html),
grouping, joins and row binding.
[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md),
[`recast_to_timebase()`](https://optimal2050.github.io/timescales/r/reference/recast_to_timebase.md),
[`join_calendar()`](https://optimal2050.github.io/timescales/r/reference/join_calendar.md)
and the `tsl2*()` conversions then stop when the data is bound to a
different calendar than the one they are given, and
[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)
binds its result to the target calendar. Data that was never bound is
handled as before.

## Usage

``` r
bind_calendar(data, calendar, cols = NULL)

calendar_link(data)

calendar_id(calendar)
```

## Arguments

- data:

  A `data.frame`, tibble or `data.table`.

- calendar:

  The
  [`Calendar`](https://optimal2050.github.io/timescales/r/reference/Calendar.md)
  the labels belong to.

- cols:

  Which columns to bind. `NULL` (default) binds the `timeslice` column
  and any column named after a timeframe. Otherwise a character vector
  of `"timeslice"` or timeframe names, named by column where the column
  is called something else: `c(slice = "timeslice")`.

## Value

`bind_calendar()` returns `data`; `calendar_link()` a `data.frame` with
one row per bound column (`column`, `scale`, `frame`, `id`);
`calendar_id()` a single string.

## Details

Every label is checked when binding; one that is not a timeslice of the
calendar is an error. `calendar_link()` reports what a table is bound
to, and `calendar_id()` gives the identity the link stores: the
calendar's name and a hash of its structure (timeframes and timeslices,
not shares or weights).
[`nestedscales::unbind_scale()`](https://optimal2050.github.io/nestedscales/r/reference/bind_scale.html)
returns the columns to plain character.

The link needs `nestedscales` 0.3.0 or later.

## Examples

``` r
cal <- calendar("m12_h24")
calendar_id(cal)
#> [1] "m12_h24@2b46fc7d"
d <- data.frame(timeslice = calendar_timeslices(cal)[1:3], load = 1:3)
b <- bind_calendar(d, cal)
calendar_link(b)
#>      column   scale     frame               id
#> 1 timeslice m12_h24 timeslice m12_h24@2b46fc7d
# the same labels, another calendar: refused
other <- filter_calendar(cal, "MONTH", "m01")
try(join_calendar(b, other, timeframes = "MONTH"))
#> Error : the `timeslice` column is bound to 'm12_h24' [2b46fc7d], not to 'm12_h24[MONTH:m01]' [835d2a1a]
```
