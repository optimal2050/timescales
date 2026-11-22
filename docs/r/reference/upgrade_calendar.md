# Bring a Calendar to the current layout

A calendar saved by an earlier version of the package stores bare labels
in its timeframe columns (`HOUR` = `h00`) and identifies its rows by a
separate `timeslice` column. `upgrade_calendar()` returns the same
calendar in the current layout, where each timeframe column holds the
members of that timeframe (`HOUR` = `m01_h00`) and the finest timeframe
is the leaf column. The leaf ids are the former `timeslice` values, row
for row; shares, weights and metadata are unchanged. A calendar already
in the current layout is returned as is.

## Usage

``` r
upgrade_calendar(calendar)
```

## Arguments

- calendar:

  A
  [`Calendar`](https://optimal2050.github.io/timescales/r/reference/Calendar.md),
  in either layout.

## Value

A
[`Calendar`](https://optimal2050.github.io/timescales/r/reference/Calendar.md)
in the current layout.

## Details

The functions of the package apply the same conversion to their calendar
argument, so an old object keeps working without an explicit call;
`upgrade_calendar()` is for converting a stored object once and saving
it again.

Where the old `timeslice` values are not the `_`-joined labels of the
row, the labels of the finest timeframe cannot be read off the new
member names; they are kept in `meta$member_labels`.

## See also

[`calendar_from_leaftable()`](https://optimal2050.github.io/timescales/r/reference/calendar_from_leaftable.md),
which accepts a table of bare labels.

## Examples

``` r
cal <- calendar("m12_h24")
identical(upgrade_calendar(cal), cal)
#> [1] TRUE
```
