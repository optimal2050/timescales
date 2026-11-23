# Data structures

## The `Calendar` class

`Calendar` is an [S7](https://rconsortium.github.io/S7/) class, a
subclass of `nestedscales`’ `NestedScale`. `S7::prop_names(cal)` lists
its properties, `cal@timeframes` or `S7::prop(cal, "timeframes")` reads
one, and `str(cal)` prints them with their size and purpose (with
`nestedscales` 0.3.0 or later). Four of them carry the calendar:

| Property | Type | Purpose |
|----|----|----|
| `@leaftable` | `data.frame` | One row per timeslice (the terminal cells). |
| `@timeframes` | `character` | Ordered timeframe names, coarsest first (the same value as `@frames`). |
| `@members` | `list` of `character` | Ordered members (nodes) per timeframe. |
| `@meta` | `list` | Free-form metadata (`name`, `desc`, …). |

The rest are inherited: `@leaf` (the name of the leaf column, always the
finest timeframe) and the optional member tables `@attributes`,
`@aliases` and `@labels`.

A calendar is a **definition**: the timeslices, the timeframes that
group them, and the `share`, `weight` and `width` of each timeslice. It
holds no data. Data stays in ordinary tables with a `timeslice` column
and is matched to a calendar by the timeslice labels.

``` r

cal <- calendar("q4_h24", desc = "Quarter × hour-of-day")
S7::S7_class(cal)
#> <timescales::Calendar> class
#> @ parent     : <nestedscales::NestedScale>
#> @ constructor: function(leaftable, timeframes, members, meta) {...}
#> @ validator  : function(self) {...}
#> @ properties :
#>  $ leaftable: S3<data.frame>
#>  $ frames: <character> = character(0)
#>  $ members: <list> = list()
#>  $ leaf: <character> = "leaf"
#>  $ meta: <list> = list()
#>  $ attributes: <ANY> = .empty_attributes()
#>  $ aliases: <ANY> = .empty_aliases()
#>  $ labels: <ANY> = .empty_labels()
#>  $ timeframes: <ANY>
```

### `@leaftable`

A plain `data.frame` with four numeric columns plus one column per
timeframe:

| Column | Type | Required | Notes |
|----|----|----|----|
| *one per timeframe* | `character` | yes | The member of the row at that timeframe. |
| `share` | `numeric` | yes | `> 0`; one unit of the timeframe, as a fraction of the year. |
| `width` | `numeric` | filled | `> 0`, in units; default 1. |
| `weight` | `numeric` | filled | `>= 0`, repetitions; default 1; 0 leaves the timeslice out. |
| `total` | `numeric` | derived | `share x width x weight`; sums to `meta$year_fraction`. |

``` r

str(calendar_leaftable(cal))
#> 'data.frame':    96 obs. of  6 variables:
#>  $ QUARTER: chr  "Q1" "Q1" "Q1" "Q1" ...
#>  $ HOUR   : chr  "Q1_h00" "Q1_h01" "Q1_h02" "Q1_h03" ...
#>  $ share  : num  0.000114 0.000114 0.000114 0.000114 0.000114 ...
#>  $ width  : num  1 1 1 1 1 1 1 1 1 1 ...
#>  $ weight : num  90 90 90 90 90 90 90 90 90 90 ...
#>  $ total  : num  0.0103 0.0103 0.0103 0.0103 0.0103 ...
```

Three numbers state the length of a leaf timeslice. `share` is one unit
of its timeframe, as a fraction of the year: one hour of the year for a
timeslice counted in hours, and the timeslice’s own length for a month,
a season, a day or a week. `width` is the length of the timeslice on the
time axis, in those units, within its cycle. `weight` is the number of
times the timeslice repeats: the days an hour of an average day stands
for, or the multiplicity of a sampled timeslice; a weight of 0 leaves
the timeslice out. The time a timeslice stands for is
`share x width x weight`, kept in the derived column `total`; over the
timeslices of positive weight it sums to the part of the year the
calendar covers.

An hour of `d365_h24` is one hour, once. `Q1_h00` of `q4_h24` is one
hour repeated on the 90 days of the quarter. The `DAY` block of winter
in `s4_hp3` is one hour as its unit, 11 hours wide, on 90 days. A month
of `m12` is its own unit, once: its share is its own length.
[`calendar_width()`](https://optimal2050.github.io/timescales/r/reference/calendar_width.md)
gives the same numbers with the unit in hours (`unit_hours` is `share`
times the hours of the calendar’s year: 8760, or 8784, 8736 and 8640 for
a year of 366, 364 and 360 dated days) and their product, the hours the
timeslice stands for.

A leaftable given without `width` and `weight` gets 1 for both, so a
table with `share` alone describes timeslices that are their own unit;
`total` is always computed. Any finite width above 0 is valid, and a
weight is finite and not negative. A timeslice of weight 0 is kept in
the calendar and left out of the sample: the calendar holds the whole
structure of the year and shows by itself where the gaps are, while
coverage, shares and recasts pass the timeslice by. A subset keeps the
three numbers of the rows it keeps, and a timeslice of a calendar pruned
to a coarser timeframe is its own unit, once.

The unit of a timeframe may be declared in `meta$units`, in hours by
timeframe name: `c(HOUR = 1)`, or 0.25 for a timeframe of quarter-hours.
The share of every timeslice of a finest timeframe with a declared unit
is that unit, and `width` counts it. A timeframe without one is its own
unit. The two forms of one timeslice stand for the same time and give
the same recasts and figures: a month as `share` = 744 hours and `width`
1, or as `share` = 1 hour and `width` 744 with `units = c(MONTH = 1)`. A
timeframe named `HOUR` has the unit of one hour in every calendar,
declared or not; its timeslices are single hours or, as the hour types
of `hp3`, blocks several hours wide.

``` r

head(calendar_width(cal), 3)
#>     HOUR unit_hours width weight hours
#> 1 Q1_h00          1     1     90    90
#> 2 Q1_h01          1     1     90    90
#> 3 Q1_h02          1     1     90    90
```

A member is a node of the hierarchy: `Q1` at `QUARTER`, `Q1_h00` at
`HOUR`. The finest timeframe column is unique and identifies the rows;
it is the leaf column, and its values are the leaf timeslices that data
tables carry in their `timeslice` column. Member names are composed from
the token labels of the path (`Q1` and `h00`), joined by `_`. They are
never parsed as text: a label is read through the calendar, which knows
the parent each member is nested in.

A timeframe added on top of the chain whose codes cross-cut it (a
day/night grouping of the hours, a cluster of days) keeps its own short
codes in its column. It may sit anywhere but in the finest position.

[`calendar_from_leaftable()`](https://optimal2050.github.io/timescales/r/reference/calendar_from_leaftable.md)
accepts this table, and also the hand-built form in which each timeframe
column holds the bare label of the row (`HOUR` = `h00`, repeated under
every quarter); it composes the members itself. A calendar saved by an
earlier version, which stored bare labels and a separate `timeslice`
column, is read by every function and converted once with
[`upgrade_calendar()`](https://optimal2050.github.io/timescales/r/reference/upgrade_calendar.md).

### `@timeframes`

The hierarchy, coarsest first. This sets the column order of
`@leaftable` and the join order during recasting.

``` r

cal@timeframes
#> [1] "QUARTER" "HOUR"
```

### `@members`

The members of each timeframe in the order the calendar uses. This fixes
deterministic ordering for downstream sorting and plotting.
`calendar_timeslices(cal, timeframe)` returns the same vector.

``` r

lengths(cal@members)
#> QUARTER    HOUR 
#>       4      96
head(cal@members$HOUR)
#> [1] "Q1_h00" "Q1_h01" "Q1_h02" "Q1_h03" "Q1_h04" "Q1_h05"
```

The token labels of a timeframe (`h00`..`h23`) are derived from the
member names. `join_calendar(tokens = TRUE)` attaches them to a table,
and
[`filter_calendar()`](https://optimal2050.github.io/timescales/r/reference/filter_calendar.md)
and the navigation functions take them through `token =`:

``` r

x <- data.frame(timeslice = calendar_timeslices(cal)[c(1, 2, 25)])
join_calendar(x, cal, timeframes = TRUE, tokens = TRUE)
#>   timeslice q4_h24 q4_h24.QUARTER q4_h24.HOUR q4_h24.token.QUARTER
#> 1    Q1_h00 Q1_h00             Q1      Q1_h00                   Q1
#> 2    Q1_h01 Q1_h01             Q1      Q1_h01                   Q1
#> 3    Q2_h00 Q2_h00             Q2      Q2_h00                   Q2
#>   q4_h24.token.HOUR
#> 1               h00
#> 2               h01
#> 3               h00
```

### `@meta`

A free-form named list. Recognised keys:

| Key | Type | Default | Used by |
|----|----|----|----|
| `name` | character | `""` | [`print()`](https://rdrr.io/r/base/print.html), [`register_calendar_conversion()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_conversion.md) lookup |
| `desc` | character | `""` | [`print()`](https://rdrr.io/r/base/print.html) |
| `year_start` | list | `list(month=1L, day=1L)` | [`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md) (YDAY/YEAR anchor), [`expand_calendar()`](https://optimal2050.github.io/timescales/r/reference/expand_calendar.md) (year window) |
| `utc_offset_minutes` | integer | `0L` | [`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md), [`expand_calendar()`](https://optimal2050.github.io/timescales/r/reference/expand_calendar.md) (local time = UTC + offset) |
| `year_fraction` | numeric | `1` | validator (`sum(share)`) |
| `year_qualified` | logical | `FALSE` | set by `calendar("y_...")` |
| `tokens` | named chr | — | provenance: token per timeframe (set by [`calendar_build()`](https://optimal2050.github.io/timescales/r/reference/calendar_build.md)) |
| `alignment` | named list | — | alignment rule per timeframe, seeded by tokens |
| `coverage_class` | character | — | `complete`, `truncated` or `averaged` for a catalog design; `sampled` for a subset |
| `coverage`, `parent_totals`, `parent_name` | — | — | bookkeeping of a subset, set by [`filter_calendar()`](https://optimal2050.github.io/timescales/r/reference/filter_calendar.md); read with [`calendar_coverage()`](https://optimal2050.github.io/timescales/r/reference/calendar_coverage.md) |
| `sampled_from` | list | — | record of the calendar a subset was taken from (`name`, `id`, and `calendar` when the catalog does not reproduce it), set by [`filter_calendar()`](https://optimal2050.github.io/timescales/r/reference/filter_calendar.md); read with [`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md) |

Other entries in `@meta` are preserved untouched.

``` r

names(cal@meta)
#>  [1] "name"               "desc"               "year_start"        
#>  [4] "utc_offset_minutes" "year_fraction"      "tokens"            
#>  [7] "units"              "weights"            "default_weight"    
#> [10] "coverage_class"     "regularity"
cal@meta$year_start
#> $month
#> [1] 1
#> 
#> $day
#> [1] 1
```

### Coarse and sampled calendars

Two kinds of calendar hold fewer timeslices than the year has hours, and
the weight of a timeslice tells them apart.

A coarse calendar groups the year: each timeslice stands for every hour
grouped into it, and the totals sum to 1. `q4_h24` is one: `Q1_h00` is
the first hour of the day, one hour long, and repeats on each of the 90
days of the quarter, which is its weight.

A sampled calendar keeps real hours and leaves most of the year out:
each timeslice is one dated hour, there once, and the totals sum to the
part of the year that is kept. The hourly timeframe is `HOUR` in both. A
timeslice of `HOUR` is one hour long in every calendar (1/8760 of a
365-day year); a calendar that gives it another share is not valid.

``` r

two_days <- filter_calendar(calendar("d365_h24"), "YDAY", c("d015", "d196"))
two_days@timeframes
#> [1] "YDAY" "HOUR"
range(two_days@leaftable$share) * 8760
#> [1] 1 1
cal@timeframes
#> [1] "QUARTER" "HOUR"
range(cal@leaftable$share) * 8760
#> [1] 1 1
```

A subset holds a record of its source, the calendar it was taken from,
in `@meta$sampled_from`: the name of the source and its identity
([`calendar_id()`](https://optimal2050.github.io/timescales/r/reference/calendar_id.md)).
A subset of a subset keeps the first record.
[`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md)
returns the source calendar, rebuilt with `calendar(name)` and checked
against the recorded identity; `record = TRUE` returns the record alone.
The record does not enter the identity of the subset, which is computed
from the leaftable alone.

``` r

two_days@meta$sampled_from
#> $name
#> [1] "d365_h24"
#> 
#> $id
#> [1] "d365_h24@bdfea512"
src <- calendar_source(two_days)
src@meta$name
#> [1] "d365_h24"
nrow(src@leaftable)
#> [1] 8760
two_days@meta$coverage_class
#> [1] "sampled"
is.null(calendar_source(cal))
#> [1] TRUE
```

A source is recorded by name and identity when the catalog reproduces
it: its name is a catalog id, and `calendar(name)` gives the same
leaftable, members and metadata (the description aside). Any other
source cannot be rebuilt from its name, so the record keeps the calendar
itself as a third entry, `calendar`: a hand-built calendar, or a catalog
design built with another `year_start`, `utc_offset_minutes` or
`year_fraction`.

``` r

shifted <- calendar("d365_h24", utc_offset_minutes = 330L)
one_day <- filter_calendar(shifted, "YDAY", "d015")
names(one_day@meta$sampled_from)
#> [1] "name"     "id"       "calendar"
identical(calendar_source(one_day), shifted)
#> [1] TRUE
```

A subset whose record is a name and an identity is written to a
definition file by
[`nestedscales::write_scale()`](https://optimal2050.github.io/nestedscales/r/reference/write_scale.html)
and read back with its source. One whose record holds the calendar is
written as well, but the calendar does not travel in the file: read
back, the subset keeps the name and the identity of its source and
[`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md)
returns `NULL` with a message. Such a subset is saved with
[`saveRDS()`](https://rdrr.io/r/base/readRDS.html) when its source must
be kept.

## The token registry

Tokens live in an internal environment, populated at load time with the
built-in set and extensible at run time with
[`register_calendar_token()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_token.md).

``` r

list_calendar_tokens()
#>  [1] "d360"  "d364"  "d365"  "d366"  "h168"  "h24"   "hp3"   "m12"   "m12a" 
#> [10] "min60" "q4"    "s4"    "w52"   "w53"   "wd7"   "wk2"
```

A token is a list with two required fields and one optional:

- `timeframe` — one of `CORE_TIMEFRAMES`,
- `expand` — a zero-argument function returning
  `data.frame(label, share)` with `share` summing to 1,
- `alignment` (optional) — one of `ALIGNMENT_RULES`, inherited by
  calendars built from the token.

``` r

m12 <- get_calendar_token("m12")
m12$timeframe
#> [1] "MONTH"
head(m12$expand())
#>   label      share
#> 1   m01 0.08493151
#> 2   m02 0.07671233
#> 3   m03 0.08493151
#> 4   m04 0.08219178
#> 5   m05 0.08493151
#> 6   m06 0.08219178
```

Custom tokens behave identically to built-ins:

``` r

register_calendar_token("d4q", "YDAY", function() {
  data.frame(label = c("Q1d", "Q2d", "Q3d", "Q4d"),
             share = c(90, 91, 92, 92) / 365)
})
calendar_build("d4q", "h24")
#> Calendar: d4q_h24 
#> Timeframes (2):
#>   - YDAY (4) [token: d4q]
#>   - HOUR (96) [token: h24, unit: 1 h]
#> Leaf timeslices: 96
#> year_fraction: 1
#> year_start: month=1, day=1
#> utc_offset_minutes: 0
```

## Construction validity

The validator on `Calendar` enforces:

- required columns present in `@leaftable`,
- the finest timeframe column unique and non-empty, and named by
  `@leaf`,
- `share > 0`, `width > 0` and `weight >= 0`, all finite,
- `total == share x width x weight`, and
  `sum(total) == meta$year_fraction` (less when timeslices are left out
  with weight 0),
- with a declared unit (`meta$units`, and always for `HOUR`), the share
  of every timeslice of the finest timeframe is that unit,
- `year_start` carries valid `month` (`1..12`) and `day` (`1..31`),
- `utc_offset_minutes` is an integer scalar,
- each `members[[tf]]` is set-equal to `unique(leaftable[[tf]])`.

Any violation throws at construction time, so every `Calendar` instance
is internally consistent.

## Conversion outputs

[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)
returns a `data.frame` with the same column layout as its input —
`timeslice` plus the value columns — but with the target calendar’s
timeslice IDs.

``` r

src <- data.frame(timeslice = sprintf("m%02d", 1:12),
                  load  = seq(100, 210, length.out = 12))
recast_calendar(src, source = calendar("m12"), target = calendar("q4"),
       year = 2025, rule = "weighted_mean", by = "day")
#>   timeslice     load
#> 1        Q1 110.0000
#> 2        Q2 140.0000
#> 3        Q3 169.8913
#> 4        Q4 200.0000
```

[`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md)
is the inverse direction (datetime → timeslice ID) and returns a
character vector of the same length as the input, with `NA` for instants
outside the calendar’s coverage.
