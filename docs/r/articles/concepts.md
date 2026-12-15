# Concepts

## Three layers

| layer | what it is | example |
|----|----|----|
| timeframe | a resolution at which a calendar carries labels | `MONTH`, `HOUR` |
| token | a named recipe for the labels of one timeframe | `m12` = `m01..m12`, `m12a` = `JAN..DEC` |
| calendar | a partition of the year into labelled timeslices, composed from tokens | `m12_h24` |

Most work touches calendars only.

## 1. Timeframes

The package has a fixed core set of timeframes.

``` r

CORE_TIMEFRAMES
#>  [1] "YEAR"    "QUARTER" "MONTH"   "MDAY"    "YDAY"    "HOUR"    "MINUTE" 
#>  [8] "SECOND"  "WDAY"    "WHOUR"   "MWEEK"   "WEEK"    "SEASON"  "DAYTYPE"
```

[`as_timeframe()`](https://optimal2050.github.io/timescales/r/reference/as_timeframe.md)
reads the value of a timeframe from a datetime; `format = "token"`
returns it in the label style of the built-in tokens.

``` r

t <- as.POSIXct("2025-04-15 13:45", tz = "UTC")
data.frame(timeframe = c("MONTH", "HOUR", "WDAY"),
           value = c(as_timeframe(t, "MONTH"), as_timeframe(t, "HOUR"),
                     as_timeframe(t, "WDAY")),
           token = c(as_timeframe(t, "MONTH", format = "token"),
                     as_timeframe(t, "HOUR", format = "token"),
                     as_timeframe(t, "WDAY", format = "token")))
```

| timeframe | value | token |
|:----------|------:|:------|
| MONTH     |     4 | m04   |
| HOUR      |    13 | h13   |
| WDAY      |     3 | TUE   |

## 2. Tokens

A token is a reusable recipe for the labels of one timeframe and the
share of the year of each label. Calendars built from the same token
share its vocabulary.

``` r

list_calendar_tokens()
#>  [1] "d360"  "d364"  "d365"  "d366"  "h168"  "h24"   "hp3"   "m12"   "m12a" 
#> [10] "min60" "q4"    "s4"    "w52"   "w53"   "wd7"   "wk2"
head(get_calendar_token("m12")$expand(), 3)
```

| label |   share |
|:------|--------:|
| m01   | 0.08493 |
| m02   | 0.07671 |
| m03   | 0.08493 |

| token | timeframe | labels | note |
|----|----|----|----|
| `d365` | YDAY | `d001..d365` | day of the year; alignment `drop_feb29` |
| `d360` | YDAY | `d001..d360` | stylised year; alignment `drop_last` |
| `m12` | MONTH | `m01..m12` | numeric month |
| `m12a` | MONTH | `JAN..DEC` | abbreviated month |
| `q4` | QUARTER | `Q1..Q4` | shares by days |
| `wd7` | WDAY | `MON..SUN` | ISO order |
| `h24` | HOUR | `h00..h23` | hour of the day, one hour long; the days it repeats on are its weight |
| `h168` | WHOUR | `h000..h167` | hour of the week, Monday 00:00 = `h000` |

[`register_calendar_token()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_token.md)
adds a token.

### Alignment: real years on stylised ones

A `d365` calendar has no label for 29 February, and a `d360` calendar
none for the last days of December. An alignment rule says what happens
to such instants.

| rule | effect |
|----|----|
| `drop_feb29` | 29 February is `NA`; later days shift, so 31 December stays `d365` |
| `drop_last` | the days past the last label are `NA` |
| `repeat_last` | they take the last label; week 53 folds into `w52` this way |
| `exact` | an error |

Built-in tokens carry a default, calendars record it in
`meta$alignment`, and
[`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md)
accepts another.

``` r

datetime_to_timeslice(as.Date(c("2020-02-29", "2020-12-31")),
                      calendar_build("d365"))
#> [1] NA     "d365"
```

## 3. Calendars

A calendar is the product of one or more tokens. The first two
constructors compose tokens, a later token nested in the earlier ones;
the third takes any table of timeslices, for irregular calendars.

``` r

calendar("q4_h24")
calendar_build("q4", "h24")
calendar_from_leaftable(leaves, timeframes = c("QUARTER", "HOUR"))
```

``` r

cal <- calendar("q4_h24")
head(calendar_leaftable(cal), 3)
```

| QUARTER | HOUR   |   share | width | weight |   total |
|:--------|:-------|--------:|------:|-------:|--------:|
| Q1      | Q1_h00 | 0.00011 |     1 |     90 | 0.01027 |
| Q1      | Q1_h01 | 0.00011 |     1 |     90 | 0.01027 |
| Q1      | Q1_h02 | 0.00011 |     1 |     90 | 0.01027 |

``` r

gg_calendar(cal)
```

![](concepts_files/figure-html/unnamed-chunk-6-1.png)

Each timeframe column holds the **member** of the row at that timeframe:
`Q1` at `QUARTER`, `Q1_h00` at `HOUR`. `HOUR` has 96 members, 24 under
each quarter, and the members of the finest timeframe are the
timeslices.

``` r

calendar_timeslices(cal, "QUARTER")
#> [1] "Q1" "Q2" "Q3" "Q4"
head(calendar_timeslices(cal, "HOUR"))
#> [1] "Q1_h00" "Q1_h01" "Q1_h02" "Q1_h03" "Q1_h04" "Q1_h05"
calendar_parents(cal, "HOUR", "Q3_h05")
#> [1] "Q3"
```

The name a token gives a member inside its parent (`h00`, the hour of
the day) is its **token label**. It is not stored; functions that select
members accept it through `token =`.

``` r

calendar_timeslices(filter_calendar(cal, "HOUR", token = "h00"))
#> [1] "Q1_h00" "Q2_h00" "Q3_h00" "Q4_h00"
```

### Coarse and sampled calendars

A calendar with fewer timeslices than the year has hours is reduced in
one of two ways.

|  | coarse | sampled |
|----|----|----|
| what it does | groups the year: every hour belongs to a timeslice | keeps real hours and leaves the rest of the year out |
| example | `m12_h24`: an average day per month | twelve days taken from `d365_h24` |
| a timeslice | one hour of the day, repeated on the days of the month (`weight`) | one dated hour, there once |
| totals | sum to 1 | sum to the part of the year kept |

``` r

coarse <- calendar("m12_h24")
days <- sprintf("d%03d", c(15, 46, 74, 105, 135, 166, 196, 227, 258, 288,
                           319, 349))
sampled <- filter_calendar(calendar("d365_h24"), "YDAY", days)
one <- function(cal, name) {
  lt <- calendar_leaftable(cal)
  data.frame(calendar = name, timeslices = nrow(lt),
             hours_per_timeslice = unique(round(lt$share * 8760, 6)),
             weight_min = min(lt$weight), weight_max = max(lt$weight),
             covered = sum(lt$total))
}
rbind(one(coarse, "coarse"), one(sampled, "sampled"))
```

| calendar | timeslices | hours_per_timeslice | weight_min | weight_max | covered |
|:---------|-----------:|--------------------:|-----------:|-----------:|--------:|
| coarse   |        288 |                   1 |         28 |         31 | 1.00000 |
| sampled  |        288 |                   1 |          1 |          1 | 0.03288 |

The figure of the sample is drawn against the calendar it was taken
from; the hours left out are empty.

``` r

gg_calendar(sampled, max_segments = 1000)
```

![](concepts_files/figure-html/unnamed-chunk-10-1.png)

The timeframe is `HOUR` in both, and the hour of the day is read the
same way.

``` r

tsl2hour("m04_h20", coarse)
#> [1] 20
tsl2hour("d105_h20", sampled)
#> [1] 20
```

A sampled calendar records its source:
[`filter_calendar()`](https://optimal2050.github.io/timescales/r/reference/filter_calendar.md)
and `[` store the name and identity of the calendar they subset, and
[`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md)
returns it. The coverage class of a subset is `sampled`.

``` r

calendar_source(sampled, record = TRUE)
#> $name
#> [1] "d365_h24"
#> 
#> $id
#> [1] "d365_h24@bdfea512"
calendar_coverage(sampled)
#>      total 
#> 0.03287671
```

## 4. Recasting between calendars

[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)
converts values between two calendars: up, down, or between irregular
ones.

``` r

cal_m <- calendar("m12")
cal_q <- calendar("q4")
monthly <- data.frame(
  timeslice = calendar_timeslices(cal_m),
  load  = c(120, 118, 105,  92,  85,  88,  95, 100,  98,  90, 105, 122)
)
recast_calendar(monthly, source = cal_m, target = cal_q, year = 2025,
                rule = "weighted_mean", by = "day")
```

| timeslice |      load |
|:----------|----------:|
| Q1        | 114.21111 |
| Q2        |  88.29670 |
| Q3        |  97.66304 |
| Q4        | 105.67391 |

### The base calendar and the route

Every conversion passes through the **base calendar**, the grid of real
time built by
[`base_calendar()`](https://optimal2050.github.io/timescales/r/reference/base_calendar.md):
one row per hour, day or quarter-hour. Source values go down to the grid
and are aggregated up to the target, so aggregation and disaggregation
are one operation. The route is collapsed into a small crosswalk,
`calendar_map_between(from, to, year)`, and a conversion is one join
against it; this is why the same code runs on a `data.frame`, a
`data.table` or an arrow dataset.

``` r

head(calendar_map_between(cal_m, cal_q, year = 2025), 4)
```

| year | m12 | q4  | n_from | n_overlap |       w |
|-----:|:----|:----|-------:|----------:|--------:|
| 2025 | m01 | Q1  |     31 |        31 | 0.08493 |
| 2025 | m02 | Q1  |     28 |        28 | 0.07671 |
| 2025 | m03 | Q1  |     31 |        31 | 0.08493 |
| 2025 | m04 | Q2  |     30 |        30 | 0.08219 |

The halves of the route are exported:
[`recast_to_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md)
takes timeslice data down to datetime rows, and
[`recast_from_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md)
brings datetime rows up into a calendar. A direct route between two
named calendars can replace the grid:
[`register_calendar_conversion()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_conversion.md)
takes a function,
[`register_calendar_map_between()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_map.md)
an exact crosswalk.

### Aggregation rules

| rule | down (timeslice to grid) | up (grid to timeslice) |
|----|----|----|
| `weighted_mean` | copy | mean weighted by the declared `share` |
| `sum` | split among the grid points | sum; totals are kept |
| `mean` | copy | plain mean over time |
| `copy` | copy | the common value; an error if not constant |
| `sd` | copy | spread of the fine values |

`weighted_mean` and `mean` differ where the declared shares of a
calendar differ from the real time it covers.
[`register_calendar_rule()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_rule.md)
sets a default per column. Grid points one of the calendars does not
cover follow `na_action`: `"drop"` (with a warning), `"error"`, or
`"keep"` (a row with an `NA` timeslice, so totals are kept).

### Joining calendars to data

[`join_calendar()`](https://optimal2050.github.io/timescales/r/reference/join_calendar.md)
adds a label column named after the calendar, from a `datetime` column
or an existing timeslice column. Several calendars can be joined to one
table, which is then a crosswalk between them.

``` r

xt <- data.frame(datetime = seq(as.POSIXct("2025-01-01", tz = "UTC"),
                                by = "hour", length.out = 48))
xt <- join_calendar(xt, calendar("m12_h24"))
xt <- join_calendar(xt, calendar("q4_h24"))
head(xt, 3)
```

| datetime            | m12_h24 | q4_h24 |
|:--------------------|:--------|:-------|
| 2025-01-01 00:00:00 | m01_h00 | Q1_h00 |
| 2025-01-01 01:00:00 | m01_h01 | Q1_h01 |
| 2025-01-01 02:00:00 | m01_h02 | Q1_h02 |

### Aggregation within a calendar

Every calendar has a root named `ANNUAL`.
[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)
accepts a timeframe of the source calendar as `target`, and
[`prune_calendar()`](https://optimal2050.github.io/timescales/r/reference/prune_calendar.md)
cuts a calendar at one of its timeframes.

``` r

x <- data.frame(timeslice = calendar_timeslices(cal), energy = 1)
recast_calendar(x, cal, target = "QUARTER", year = 2025, rule = "sum")
```

| timeslice | energy |
|:----------|-------:|
| Q1        |     24 |
| Q2        |     24 |
| Q3        |     24 |
| Q4        |     24 |

## The naming lattice of the scales packages

`timescales` (time) and `geoscales` (space) share one vocabulary; no
word changes meaning between the packages.

| term | definition | timescales | geoscales | energyRt |
|----|----|----|----|----|
| frame | a named axis of resolution; the ordered frames form the hierarchy, coarsest first, with an implicit root | `@timeframes` | `@geoframes` | `commodity@timeframe` / `@geoframe` |
| members | the nodes of the hierarchy at one frame, ordered and unique within it (`"d015"` at `YDAY`, `"d015_h00"` at `HOUR`); the members of the finest frame are the leaves | `@members[[tf]]` | `@members[[gf]]` | `@timeframes[[f]]` entries |
| member name | the identity of a member. Time composes it (token labels joined by `_`: `"d015_h00"`); space authors it (the member is the ID, in its geoframe) | `leaftable[[tf]]` | `leaftable[[gf]]` | `@timeframes[[f]]` entries |
| token label | the name a token gives a member inside its parent (`"h00"`); derived from the member name, selected with `token =` | derived | none | timetable columns |
| leaftable | one row per leaf: its member at every frame, and the weights; the finest frame column identifies the rows | `@leaftable` | `@leaftable` | `calendar@timetable` |
| nodes at frame f | the members of f, the leaves of the object pruned at f | `calendar_timeslices(x, f)` | derived | stored |
| share / width / weight | `share` is one unit of the timeframe as a fraction of the year, `width` the length in units, `weight` the repetitions; their product `total` sums to the coverage and aggregates by sum | `share`, `width`, `weight`, `total` | named weight columns, share derived | `timeslice_share` |
| tokens / providers | generators specific to the domain: grammar rules, data sources | token registry | provider registry | none |
| year-qualified calendar | the year as a timeframe (`y2020_m01_h00`); deferred, the year stays an external dimension | flag only | none | year = model dimension |

The halves of a route are named per domain:
[`recast_to_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md)
and
[`recast_from_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md)
pass through the base datetime grid, `recast_to_geoleaves()` and
`recast_from_geoleaves()` through the leaf layer. Both packages resolve
a rule in the same order: `rule=`, then the registry, then an error.

## Design boundaries

- **A calendar covers one year; the base grid spans many.** The grid of
  [`base_calendar()`](https://optimal2050.github.io/timescales/r/reference/base_calendar.md)
  runs over real time, which keeps leap years representable. Horizons of
  several years are a later layer.
- **Stable labels.** The timeslices of a calendar and their order are
  fixed at construction; conversions do not change them.
- **Explicit registries only.** The token, rule and conversion
  registries change behaviour only through registration.
