# Data structures

## The `Calendar` class

`Calendar` is an [S7](https://rconsortium.github.io/S7/) class, a
subclass of the `NestedScale` of `nestedscales`. `S7::prop_names(cal)`
lists its properties, `cal@timeframes` reads one, and `str(cal)` prints
them with their size and purpose.

| property | type | holds |
|----|----|----|
| `@leaftable` | `data.frame` | one row per timeslice |
| `@timeframes` | `character` | the timeframes, coarsest first (the same value as `@frames`) |
| `@members` | `list` of `character` | the ordered members of each timeframe |
| `@meta` | `list` | metadata: `name`, `desc`, … |
| `@leaf` | `character` | the name of the leaf column, always the finest timeframe |
| `@attributes`, `@aliases`, `@labels` | `data.frame` | optional member tables, inherited |

A calendar is a **definition**: the timeslices, the timeframes that
group them, and the `share`, `width` and `weight` of each timeslice. It
holds no data. Data stays in ordinary tables with a `timeslice` column
and is matched to a calendar by the labels.

``` r

cal <- calendar("q4_h24", desc = "Quarter x hour of the day")
cal
#> Calendar: q4_h24 
#> Description: Quarter x hour of the day 
#> Timeframes (2):
#>   - QUARTER (4) [token: q4]
#>   - HOUR (96) [token: h24, unit: 1 h]
#> Leaf timeslices: 96
#> year_fraction: 1
#> year_start: month=1, day=1
#> utc_offset_minutes: 0
```

``` r

gg_calendar(cal)
```

![](data-structures_files/figure-html/unnamed-chunk-2-1.png)

## `@leaftable`

| column | type | rule |
|----|----|----|
| one per timeframe | `character` | the member of the row at that timeframe |
| `share` | `numeric` | above 0; one unit of the timeframe, as a fraction of the year |
| `width` | `numeric` | above 0, in units; 1 when not given |
| `weight` | `numeric` | 0 or more, repetitions; 1 when not given; 0 leaves the timeslice out |
| `total` | `numeric` | derived: `share x width x weight`; sums to `meta$year_fraction` |

``` r

head(calendar_leaftable(cal), 3)
```

| QUARTER | HOUR   |   share | width | weight |   total |
|:--------|:-------|--------:|------:|-------:|--------:|
| Q1      | Q1_h00 | 0.00011 |     1 |     90 | 0.01027 |
| Q1      | Q1_h01 | 0.00011 |     1 |     90 | 0.01027 |
| Q1      | Q1_h02 | 0.00011 |     1 |     90 | 0.01027 |

### Share, width and weight

Three numbers state the length of a timeslice, and their product `total`
is the time it stands for.

| number | meaning | example |
|----|----|----|
| `share` | one unit of the timeframe, as a fraction of the year | one hour of the year for a timeslice counted in hours; the month itself for a month |
| `width` | the length on the time axis, in those units | 11 for the `DAY` block of `s4_hp3` |
| `weight` | the number of times the timeslice repeats | 90 for an hour of an average winter day; 0 leaves the timeslice out |

[`calendar_width()`](https://optimal2050.github.io/timescales/r/reference/calendar_width.md)
gives the same numbers with the unit in hours, and their product.

``` r

one <- function(id, timeslice) {
  w <- calendar_width(calendars[[id]])
  cbind(calendar = id, timeslice = timeslice,
        w[match(timeslice, w[[1]]), -1])
}
rbind(one("d365_h24", "d015_h12"), one("q4_h24", "Q1_h00"),
      one("s4_hp3", "WIN_DAY"), one("m12", "m01"))
```

| calendar | timeslice | unit_hours | width | weight | hours |
|:---------|:----------|-----------:|------:|-------:|------:|
| d365_h24 | d015_h12  |          1 |     1 |      1 |     1 |
| q4_h24   | Q1_h00    |          1 |     1 |     90 |    90 |
| s4_hp3   | WIN_DAY   |          1 |    11 |     90 |   990 |
| m12      | m01       |        744 |     1 |      1 |   744 |

- An hour of `d365_h24` is one hour, once.
- `Q1_h00` of `q4_h24` is one hour repeated on the 90 days of the
  quarter.
- The `DAY` block of winter in `s4_hp3` is 11 hours wide, on 90 days.
- A month of `m12` is its own unit, once.

A timeslice of weight 0 stays in the calendar and is left out of the
sample: the calendar keeps the whole structure of the year and shows
where the gaps are, while coverage, shares and recasts pass the
timeslice by. A subset keeps the three numbers of its rows, and a
timeslice of a calendar pruned to a coarser timeframe is its own unit,
once.

A timeframe may declare its unit in hours in `meta$units`, for example
`c(HOUR = 1)` or 0.25 for quarter-hours; the share of its timeslices is
then that unit and `width` counts it. A timeframe without a declared
unit is its own unit. `HOUR` has the unit of one hour in every calendar.

### Members and leaf column

A member is a node of the hierarchy: `Q1` at `QUARTER`, `Q1_h00` at
`HOUR`. The finest timeframe column is unique and identifies the rows;
its values are the timeslices that data tables carry. Member names are
composed from the token labels of the path, joined by `_`; they are read
through the calendar, never parsed as text.

A timeframe whose codes cross-cut the chain (a day and night grouping of
the hours, a cluster of days) keeps its own short codes, and may sit
anywhere but in the finest position.

[`calendar_from_leaftable()`](https://optimal2050.github.io/timescales/r/reference/calendar_from_leaftable.md)
accepts this table, and also one in which each timeframe column holds
the bare label (`h00` repeated under every quarter); it composes the
members. A calendar saved by an earlier version is read by every
function and converted once with
[`upgrade_calendar()`](https://optimal2050.github.io/timescales/r/reference/upgrade_calendar.md).

## `@timeframes` and `@members`

``` r

cal@timeframes
#> [1] "QUARTER" "HOUR"
lengths(cal@members)
#> QUARTER    HOUR 
#>       4      96
head(cal@members$HOUR)
#> [1] "Q1_h00" "Q1_h01" "Q1_h02" "Q1_h03" "Q1_h04" "Q1_h05"
```

`calendar_timeslices(cal, timeframe)` returns the same vector. The token
labels of a timeframe (`h00..h23`) are derived from the member names;
`join_calendar(tokens = TRUE)` adds them to a table.

``` r

x <- data.frame(timeslice = calendar_timeslices(cal)[c(1, 2, 25)])
join_calendar(x, cal, timeframes = TRUE, tokens = TRUE)
```

| timeslice | q4_h24 | q4_h24.QUARTER | q4_h24.HOUR | q4_h24.token.QUARTER | q4_h24.token.HOUR |
|:---|:---|:---|:---|:---|:---|
| Q1_h00 | Q1_h00 | Q1 | Q1_h00 | Q1 | h00 |
| Q1_h01 | Q1_h01 | Q1 | Q1_h01 | Q1 | h01 |
| Q2_h00 | Q2_h00 | Q2 | Q2_h00 | Q2 | h00 |

## `@meta`

| key | type | default | used by |
|----|----|----|----|
| `name` | character | `""` | [`print()`](https://energyRt.org/reference/print.html), the lookup of [`register_calendar_conversion()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_conversion.md) |
| `desc` | character | `""` | [`print()`](https://energyRt.org/reference/print.html) |
| `year_start` | list | `list(month = 1L, day = 1L)` | [`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md), [`expand_calendar()`](https://optimal2050.github.io/timescales/r/reference/expand_calendar.md) |
| `utc_offset_minutes` | integer | `0L` | [`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md), [`expand_calendar()`](https://optimal2050.github.io/timescales/r/reference/expand_calendar.md): local time = UTC + offset |
| `year_fraction` | numeric | `1` | the validator |
| `year_qualified` | logical | `FALSE` | set by `calendar("y_...")` |
| `tokens` | named character |  | the token of each timeframe, set by [`calendar_build()`](https://optimal2050.github.io/timescales/r/reference/calendar_build.md) |
| `alignment` | named list |  | the alignment rule of each timeframe |
| `coverage_class` | character |  | `complete`, `truncated` or `averaged` for a catalog design; `sampled` for a subset |
| `coverage`, `parent_totals`, `parent_name` |  |  | set by [`filter_calendar()`](https://optimal2050.github.io/timescales/r/reference/filter_calendar.md); read with [`calendar_coverage()`](https://optimal2050.github.io/timescales/r/reference/calendar_coverage.md) |
| `sampled_from` | list |  | the source of a subset; read with [`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md) |

Other entries are kept as they are.

``` r

names(cal@meta)
#>  [1] "name"               "desc"               "year_start"        
#>  [4] "utc_offset_minutes" "year_fraction"      "tokens"            
#>  [7] "units"              "weights"            "default_weight"    
#> [10] "coverage_class"     "regularity"
```

## Coarse and sampled calendars

Two kinds of calendar hold fewer timeslices than the year has hours, and
the weight tells them apart. A coarse calendar groups the year: `Q1_h00`
is one hour that repeats on the 90 days of the quarter, and the totals
sum to 1. A sampled calendar keeps real hours and leaves the rest out:
each timeslice is one dated hour, there once.

``` r

two_days <- filter_calendar(calendar("d365_h24"), "YDAY", c("d015", "d196"))
one <- function(cal, name) {
  lt <- calendar_leaftable(cal)
  data.frame(calendar = name, timeslices = nrow(lt),
             weight = paste(range(lt$weight), collapse = " to "),
             covered = sum(lt$total))
}
rbind(one(cal, "q4_h24"), one(two_days, "two days of d365_h24"))
```

| calendar             | timeslices | weight   | covered |
|:---------------------|-----------:|:---------|--------:|
| q4_h24               |         96 | 90 to 92 | 1.00000 |
| two days of d365_h24 |         48 | 1 to 1   | 0.00548 |

``` r

gg_calendar(two_days, max_segments = 1000)
```

![](data-structures_files/figure-html/unnamed-chunk-9-1.png)

### The source of a subset

A subset records the calendar it was taken from in `@meta$sampled_from`:
its name and identity
([`calendar_id()`](https://optimal2050.github.io/timescales/r/reference/calendar_id.md)).
[`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md)
returns that calendar, rebuilt from the catalog and checked against the
identity; `record = TRUE` returns the record. A subset of a subset keeps
the first record, and the record does not enter the identity of the
subset.

``` r

two_days@meta$sampled_from
#> $name
#> [1] "d365_h24"
#> 
#> $id
#> [1] "d365_h24@bdfea512"
calendar_source(two_days)@meta$name
#> [1] "d365_h24"
is.null(calendar_source(cal))
#> [1] TRUE
```

A source the catalog does not reproduce (a hand-built calendar, or a
design built with another `year_start`, `utc_offset_minutes` or
`year_fraction`) is kept in the record as the calendar itself.

``` r

shifted <- calendar("d365_h24", utc_offset_minutes = 330L)
one_day <- filter_calendar(shifted, "YDAY", "d015")
names(one_day@meta$sampled_from)
#> [1] "name"     "id"       "calendar"
identical(calendar_source(one_day), shifted)
#> [1] TRUE
```

[`nestedscales::write_scale()`](https://optimal2050.github.io/nestedscales/r/reference/write_scale.html)
writes a subset with the name and identity of its source, but not the
source calendar itself. Read back, a subset whose source is not in the
catalog returns `NULL` from
[`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md),
with a message; [`saveRDS()`](https://rdrr.io/r/base/readRDS.html) keeps
such a source.

## The token registry

Tokens live in a registry filled at load time with the built-in set;
[`register_calendar_token()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_token.md)
adds to it.

``` r

list_calendar_tokens()
#>  [1] "d360"  "d364"  "d365"  "d366"  "h168"  "h24"   "hp3"   "m12"   "m12a" 
#> [10] "min60" "q4"    "s4"    "w52"   "w53"   "wd7"   "wk2"
```

| field | holds |
|----|----|
| `timeframe` | one of `CORE_TIMEFRAMES` |
| `expand` | a function without arguments that returns `data.frame(label, share)`, the shares summing to 1 |
| `alignment` | optional: one of `ALIGNMENT_RULES`, inherited by calendars built from the token |

``` r

m12 <- get_calendar_token("m12")
m12$timeframe
#> [1] "MONTH"
head(m12$expand(), 3)
```

| label |   share |
|:------|--------:|
| m01   | 0.08493 |
| m02   | 0.07671 |
| m03   | 0.08493 |

A token of one’s own behaves as the built-in ones.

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

## What the validator guarantees

| part | rule |
|----|----|
| leaftable | the required columns are present |
| leaf column | the finest timeframe column, unique, not empty, named by `@leaf` |
| numbers | `share > 0`, `width > 0`, `weight >= 0`, all finite |
| totals | `total` equals `share x width x weight`; its sum equals `meta$year_fraction`, or less when timeslices have weight 0 |
| units | with a declared unit, and always for `HOUR`, the share of every timeslice of the finest timeframe is that unit |
| year | `year_start` has a valid `month` and `day`; `utc_offset_minutes` is one integer |
| members | each `members[[tf]]` holds the values of `leaftable[[tf]]` |

A violation is an error at construction, so every `Calendar` is
consistent.

## What the conversions return

[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)
returns a table with the columns of its input, the timeslices being
those of the target calendar.

``` r

src <- data.frame(timeslice = sprintf("m%02d", 1:12),
                  load  = seq(100, 210, length.out = 12))
recast_calendar(src, source = calendar("m12"), target = calendar("q4"),
                year = 2025, rule = "weighted_mean", by = "day")
```

| timeslice |     load |
|:----------|---------:|
| Q1        | 110.0000 |
| Q2        | 140.0000 |
| Q3        | 169.8913 |
| Q4        | 200.0000 |

[`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md)
returns a character vector as long as its input, with `NA` for instants
the calendar does not cover.
