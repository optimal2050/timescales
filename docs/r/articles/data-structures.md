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
group them, and the `share` and `weight` of each timeslice. It holds no
data. Data stays in ordinary tables with a `timeslice` column and is
matched to a calendar by the timeslice labels.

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

A plain `data.frame` with two required columns plus one column per
timeframe:

| Column | Type | Required | Notes |
|----|----|----|----|
| *one per timeframe* | `character` | yes | The member of the row at that timeframe. |
| `share` | `numeric` | yes | `> 0`; sums to `meta$year_fraction`. |
| `weight` | `numeric` | yes | `>= 0`; default `share * 8760`. |

``` r

str(calendar_leaftable(cal))
#> 'data.frame':    96 obs. of  4 variables:
#>  $ QUARTER: chr  "Q1" "Q1" "Q1" "Q1" ...
#>  $ HOUR   : chr  "Q1_h00" "Q1_h01" "Q1_h02" "Q1_h03" ...
#>  $ share  : num  0.0103 0.0103 0.0103 0.0103 0.0103 ...
#>  $ weight : num  90 90 90 90 90 90 90 90 90 90 ...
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

Other entries in `@meta` are preserved untouched.

``` r

names(cal@meta)
#>  [1] "name"               "desc"               "year_start"        
#>  [4] "utc_offset_minutes" "year_fraction"      "tokens"            
#>  [7] "weights"            "default_weight"     "coverage_class"    
#> [10] "regularity"
cal@meta$year_start
#> $month
#> [1] 1
#> 
#> $day
#> [1] 1
```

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
#>   - HOUR (96) [token: h24]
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
- `share > 0` and `sum(share) == meta$year_fraction`,
- `weight >= 0`,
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
