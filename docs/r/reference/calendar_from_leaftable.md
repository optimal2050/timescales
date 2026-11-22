# Build a Calendar from a flat table of leaf timeslices

This is the most general way to construct a
[`Calendar`](https://optimal2050.github.io/timescales/r/reference/Calendar.md):
provide the leaf timeslices directly as a `data.frame`, name the
timeframe columns, and optionally pin down the per-timeframe vocabulary
and model-level metadata.

## Usage

``` r
calendar_from_leaftable(
  leaftable,
  timeframes,
  members = NULL,
  name = "",
  desc = "",
  year_start = list(month = 1L, day = 1L),
  utc_offset_minutes = 0L,
  year_fraction = 1,
  row_order = c("nested", "given"),
  layout = c("auto", "nested", "bare"),
  ...
)
```

## Arguments

- leaftable:

  A `data.frame` with one row per leaf timeslice. Must contain:

  - one column per timeframe named in `timeframes`, in either form
    described below

  - `share` — numeric \> 0; sums to `year_fraction`

  - `weight` — numeric \>= 0; user-defined importance weight

  - (optional, bare labels only) `timeslice` — unique character ID of
    each leaf

- timeframes:

  Ordered character vector of timeframe names (coarsest first). Each
  must appear as a column in `leaftable`.

- members:

  Optional named list giving the full ordered set of values per
  timeframe column (members, or bare labels in that form); it fixes the
  member order. If `NULL`, derived from `unique(leaftable[[tf]])` in
  first-appearance order.

- name, desc:

  Calendar name and free-text description.

- year_start:

  `list(month = , day = )`; defaults to January 1.

- utc_offset_minutes:

  Integer minutes; model-local time = UTC + offset.

- year_fraction:

  Fraction of a year covered by `sum(leaftable$share)`. Defaults to `1`.

- row_order:

  `"nested"` (default) sorts the rows by timeframe, coarsest first, each
  in its member order (for a calendar, chronological order); `"given"`
  keeps the rows as supplied.

- layout:

  How the timeframe columns are read: `"auto"` (default), `"nested"` or
  `"bare"`; see the section below.

- ...:

  Additional named entries appended to `meta` (free-form).

## Value

A
[`Calendar`](https://optimal2050.github.io/timescales/r/reference/Calendar.md)
object.

## Two forms of the table

The timeframe columns are read in one of two forms.

- **Members** (`layout = "nested"`). Each timeframe column holds the
  member of its row at that timeframe: `MONTH` = `m01`, `HOUR` =
  `m01_h00`. The finest column identifies the rows. This is the layout a
  [`Calendar`](https://optimal2050.github.io/timescales/r/reference/Calendar.md)
  stores, and what
  [`calendar_leaftable()`](https://optimal2050.github.io/timescales/r/reference/calendar_leaftable.md)
  returns. A column whose codes cross-cut the others (a grouping added
  on top) is kept as given.

- **Bare labels** (`layout = "bare"`). Each timeframe column holds the
  label of its row inside the parent: `MONTH` = `m01`, `HOUR` = `h00`,
  repeated under every month. The members are composed from them as the
  `_`-joined path of the row (`m01_h00`). A `timeslice` column, when
  present, names the leaf timeslices instead; the labels of the finest
  timeframe are then kept in `meta$member_labels`, since they cannot be
  read off those names.

`layout = "auto"` (default) reads the table as bare labels when it has a
`timeslice` column or when the finest timeframe column does not identify
the rows, and as members otherwise. A table of bare labels whose finest
column happens to be unique (quarters and months, say) is therefore
taken as members unless `layout = "bare"` is given.

## Examples

``` r
# A trivial monthly calendar with weights = days in month (non-leap year)
df <- data.frame(
  MONTH  = sprintf("m%02d", 1:12),
  share  = c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31) / 365,
  weight = c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
)
cal <- calendar_from_leaftable(df, timeframes = "MONTH", name = "m12")
cal
#> Calendar: m12 
#> Timeframes (1):
#>   - MONTH (12)
#> Leaf timeslices: 12
#> year_fraction: 1
#> year_start: month=1, day=1
#> utc_offset_minutes: 0

# Bare labels: two seasons by day and night
bare <- data.frame(
  SEASON = rep(c("WIN", "SUM"), each = 2),
  PART   = rep(c("DAY", "NIGHT"), 2),
  share  = 0.25
)
sn <- calendar_from_leaftable(bare, c("SEASON", "PART"), name = "s2_p2")
calendar_timeslices(sn)
#> [1] "WIN_DAY"   "WIN_NIGHT" "SUM_DAY"   "SUM_NIGHT"

# The same calendar from its members
identical(
  calendar_timeslices(calendar_from_leaftable(
    calendar_leaftable(sn), c("SEASON", "PART"), name = "s2_p2")),
  calendar_timeslices(sn)
)
#> [1] TRUE
```
