# Concepts

## Three layers of abstraction

`timescales` is built around three concentric ideas. Working out from
the centre:

1.  **Timeframes** — the basic vocabulary (`YEAR`, `MONTH`, `HOUR`, …).
2.  **Tokens** — named recipes for the labels at one timeframe
    (e.g. `m12` = `m01..m12`, `m12a` = `JAN..DEC`).
3.  **Calendars** — the actual partition of a year into labelled leaves,
    formed by composing tokens.

Most users only ever touch layer 3.

## 1. Timeframes

A *timeframe* is a layer of time resolution at which a calendar can
carry labels. The package ships with a fixed core set:

``` r

CORE_TIMEFRAMES
#>  [1] "YEAR"    "QUARTER" "MONTH"   "MDAY"    "YDAY"    "HOUR"    "MINUTE" 
#>  [8] "SECOND"  "WDAY"    "WHOUR"   "MWEEK"   "WEEK"    "SEASON"  "DAYTYPE"
```

The function
[`as_timeframe()`](https://optimal2050.github.io/timescales/r/reference/as_timeframe.md)
extracts the value of a chosen timeframe from any datetime:

``` r

t <- as.POSIXct("2025-04-15 13:45", tz = "UTC")
as_timeframe(t, "MONTH")
#> [1] 4
as_timeframe(t, "MONTH", format = "token")
#> [1] "m04"
as_timeframe(t, "HOUR")
#> [1] 13
as_timeframe(t, "WDAY", format = "token")
#> [1] "TUE"
```

`format = "token"` returns the same label style that the built-in tokens
use, which is what the calendar machinery needs internally.

## 2. Tokens

A *token* is a named, reusable recipe for the labels of one timeframe,
plus each label’s within-year share. Tokens are how vocabularies are
shared across calendars.

``` r

list_calendar_tokens()
#>  [1] "d360"  "d364"  "d365"  "d366"  "h168"  "h24"   "hp3"   "m12"   "m12a" 
#> [10] "min60" "q4"    "s4"    "w52"   "w53"   "wd7"   "wk2"
get_calendar_token("m12")$expand() |> head(3)
#>   label      share
#> 1   m01 0.08493151
#> 2   m02 0.07671233
#> 3   m03 0.08493151
get_calendar_token("h24")$expand() |> head(3)
#>   label      share
#> 1   h00 0.04166667
#> 2   h01 0.04166667
#> 3   h02 0.04166667
```

A few built-ins:

| Token | Timeframe | Labels | Notes |
|----|----|----|----|
| `d365` | YDAY | `d001..d365` | day-of-year; aligns `drop_feb29` |
| `d360` | YDAY | `d001..d360` | stylised year; aligns `drop_last` |
| `m12` | MONTH | `m01..m12` | numeric month |
| `m12a` | MONTH | `JAN..DEC` | abbreviated month |
| `q4` | QUARTER | `Q1..Q4` | day-weighted shares |
| `wd7` | WDAY | `MON..SUN` | ISO weekday order |
| `h24` | HOUR | `h00..h23` | hour-of-day; one hour long, with the days it repeats on as its weight |
| `h168` | WHOUR | `h000..h167` | hour-of-week (Mon 00:00 = `h000`) |

Custom tokens are added with
[`register_calendar_token()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_token.md),
optionally declaring an *alignment* rule (see below).

### Alignment: mapping real years onto stylised ones

A `d365` calendar has no label for Feb 29; a `d360` calendar has none
for the last days of December. *Alignment rules* (`ALIGNMENT_RULES`)
declare what happens to such instants: `drop_feb29` (Feb 29 is `NA`,
later ydays shift down so Dec 31 is still `d365`), `drop_last`,
`repeat_last` (clamp to the last label — how week 53 folds into `w52`),
and `exact` (error). Built-in tokens carry sensible defaults; calendars
record them in `meta$alignment`, and
[`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md)
accepts an override.

``` r

d365 <- calendar_build("d365")
datetime_to_timeslice(as.Date(c("2020-02-29", "2020-12-31")), d365)
#> [1] NA     "d365"
```

## 3. Calendars

A **Calendar** is the actual product of one or more tokens. The leaves
of the resulting tree are the timeslices the rest of a model refers to.

Three constructors, in increasing flexibility:

``` r

calendar("m12_h24")                    # layer 1: by name
calendar_build("m12", "h24")           # layer 2: by token list
calendar_from_leaftable(leaves, ...)      # layer 3: by raw leaf table
```

The first two compose tokens with a Cartesian product; share is the
product of per-token shares scaled to `year_fraction`. The third is the
escape hatch for irregular calendars (e.g. representative weeks that
intentionally do not cover the full year).

### What the leaves table looks like

``` r

cal <- calendar("q4_h24")
head(calendar_leaftable(cal), 3)
#>   QUARTER   HOUR        share width weight      total
#> 1      Q1 Q1_h00 0.0001141553     1     90 0.01027397
#> 2      Q1 Q1_h01 0.0001141553     1     90 0.01027397
#> 3      Q1 Q1_h02 0.0001141553     1     90 0.01027397
cat(nrow(calendar_leaftable(cal)), "leaves, share sums to", sum(calendar_leaftable(cal)$share))
#> 96 leaves, share sums to 0.0109589
```

Each timeframe column holds the **member** of its row at that timeframe.
A member is a node of the hierarchy: `Q1` at `QUARTER`, `Q1_h00` at
`HOUR`. A later token is nested in the earlier ones, so `HOUR` has 96
members, 24 under each quarter, and the finest timeframe identifies the
rows: its members are the leaf timeslices.

``` r

calendar_timeslices(cal, "QUARTER")
#> [1] "Q1" "Q2" "Q3" "Q4"
head(calendar_timeslices(cal, "HOUR"))
#> [1] "Q1_h00" "Q1_h01" "Q1_h02" "Q1_h03" "Q1_h04" "Q1_h05"
calendar_parents(cal, "HOUR", "Q3_h05")
#> [1] "Q3"
```

The name a token gives a member inside its parent (`h00`, the hour of
the day) is its **token label**. It is not stored; it is read off the
member name where it is needed, and the functions that select members
accept it through `token =`:

``` r

calendar_timeslices(filter_calendar(cal, "HOUR", token = "h00"))
#> [1] "Q1_h00" "Q2_h00" "Q3_h00" "Q4_h00"
calendar_parents(cal, "HOUR", token = "h00")
#> [1] "Q1" "Q2" "Q3" "Q4"
```

### Two kinds of calendar: coarse and sampled

A calendar with fewer timeslices than the year has hours is reduced in
one of two ways, and the two are not the same object.

A **coarse** calendar groups the year. Every hour of the year belongs to
one of its timeslices, and a timeslice stands for all the hours grouped
into it. `q4_h24` has 96 timeslices: `Q1_h00` is the first hour of the
day on each of the 90 days of the first quarter: one hour (`share`)
repeated 90 times (`weight`), 90 hours out of 8760 in all (`total`). The
totals sum to 1, and nothing of the year is left out.

A **sampled** calendar keeps real hours and leaves most of the year out.
Twelve days taken from `d365_h24` hold 288 timeslices as well, but each
is one dated hour, 1/8760 of the year, there once, and the totals sum to
288/8760. The timeframe is `HOUR` in both: a timeslice of it is one hour
long in every calendar, and the weight tells an hour that repeats from
one that is dated.

``` r

coarse <- calendar("m12_h24")
days <- sprintf("d%03d", c(15, 46, 74, 105, 135, 166, 196, 227, 258, 288,
                           319, 349))
sampled <- filter_calendar(calendar("d365_h24"), "YDAY", days)

calendar_timeframes(coarse)
#> [1] "MONTH" "HOUR"
calendar_timeframes(sampled)
#> [1] "YDAY" "HOUR"
c(coarse = nrow(calendar_leaftable(coarse)),
  sampled = nrow(calendar_leaftable(sampled)))
#>  coarse sampled 
#>     288     288
range(calendar_leaftable(coarse)$share) * 8760    # one hour in both
#> [1] 1 1
range(calendar_leaftable(sampled)$share) * 8760
#> [1] 1 1
range(calendar_leaftable(coarse)$weight)          # the days an hour repeats
#> [1] 28 31
range(calendar_leaftable(sampled)$weight)
#> [1] 1 1
c(coarse = sum(calendar_leaftable(coarse)$total),
  sampled = sum(calendar_leaftable(sampled)$total))
#>     coarse    sampled 
#> 1.00000000 0.03287671
```

The token `h24` gives the timeframe `HOUR` in both: with weight 1 after
a token of dated days (`d360`, `d364`, `d365`, `d366`) and in the
`m12_md*` designs, which enumerate dated days by month and day, and with
the days the hour stands for as its weight after anything else. The hour
of the day is read the same way from either:

``` r

tsl2hour("m04_h20", coarse)
#> [1] 20
tsl2hour("d105_h20", sampled)
#> [1] 20
```

A sampled calendar records where it comes from.
[`filter_calendar()`](https://optimal2050.github.io/timescales/r/reference/filter_calendar.md)
and `[` record the name and the identity of the calendar they subset,
and
[`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md)
returns that calendar, rebuilt from the catalog; a subset of a subset
keeps the first record. A source the catalog does not reproduce (a
hand-built calendar, a catalog design built with another year start or
UTC offset) is kept in the record as an object. The source is what
places the sampled timeslices in the year. The coverage class of a
subset is `sampled`, whatever the class of its source.

``` r

calendar_source(sampled, record = TRUE)
#> $name
#> [1] "d365_h24"
#> 
#> $id
#> [1] "d365_h24@bdfea512"
src <- calendar_source(sampled)
S7::prop(src, "meta")$name
#> [1] "d365_h24"
calendar_coverage(sampled)
#>      total 
#> 0.03287671
summary(sampled)
#> <summary of Calendar 'd365_h24[YDAY:12~6495af7e]' >
#>   timeframes:     YDAY (12) / HOUR (288)
#>   tokens:         YDAY = d365, HOUR = h24
#>   timeslices:     288
#>   year_fraction:  0.0328767
#>   SAMPLED:        3.3% of the year of 'd365_h24'
#>   class:          sampled
#>   share range:    0.0001142 .. 0.0001142
#>   width range:    1 .. 1 (units of 1 h)
#>   weight range:   1 .. 1
#>   total range:    0.0001142 .. 0.0001142
#>   year_start:     month=1, day=1
#>   utc offset:     0 min
```

## 4. Recasting between calendars

Conversion is the central verb. The same
[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)
function handles upsampling, downsampling, and irregular-to-irregular
mappings, given that both calendars cover the same year fraction.

``` r

cal_m <- calendar("m12")     # source: monthly
cal_q <- calendar("q4")      # target: quarterly

monthly <- data.frame(
  timeslice = calendar_timeslices(cal_m),
  load  = c(120, 118, 105,  92,  85,  88,  95, 100,  98,  90, 105, 122)
)

recast_calendar(monthly, source = cal_m, target = cal_q, year = 2025,
       rule = "weighted_mean", by = "day")
#>   timeslice      load
#> 1        Q1 114.21111
#> 2        Q2  88.29670
#> 3        Q3  97.66304
#> 4        Q4 105.67391
```

### The base calendar and the route

Every conversion routes `A -> base -> B` through the **base calendar** —
the 1:1 datetime grid built by
[`base_calendar()`](https://optimal2050.github.io/timescales/r/reference/base_calendar.md)
(one row per hour, day, 15 minutes, … of real time; the data column is
always `datetime`). Source values are projected *down* to the grid, then
aggregated *up* to target timeslices, so aggregation and disaggregation
are one operation. The route is collapsed once into a small crosswalk
table — `calendar_map_between(from, to, year)` — and every conversion is
then a single join-and-aggregate pipeline over it, which is what lets
the converters run unchanged on a `data.frame`, tibble, `data.table`, or
an arrow dataset (lazy inputs return uncollected queries).

The two halves of the route are public: `recast_to_datetime(x, cal)`
takes timeslice-keyed data down to datetime rows,
`recast_from_datetime(x, cal)` brings datetime rows up into any
calendar, and

``` r

recast_calendar(x, from, to, year) ==
  recast_from_datetime(recast_to_datetime(x, from, year), to)
```

Direct routes between two named calendars can bypass the grid: register
a function with
[`register_calendar_conversion()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_conversion.md)
or an exact crosswalk table with
[`register_calendar_map_between()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_map.md).

### Aggregation rules

The rules (`CALENDAR_RULES`) define behaviour in both directions:

| Rule | Down (timeslice → grid) | Up (grid → timeslice) |
|----|----|----|
| `weighted_mean` | copy | mean weighted by declared `share` (default) |
| `sum` | split across grid points | sum — **totals are conserved** |
| `mean` | copy | plain (time-weighted) mean |
| `copy` | copy | the common value; error if not constant |
| `sd` | copy | spread of the fine signal |

`weighted_mean` and `mean` differ exactly when a calendar’s declared
shares differ from its real-time coverage. Per-parameter defaults can be
registered with
[`register_calendar_rule()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_rule.md).
Grid points not covered by one of the calendars are governed by
`na_action = "drop"` (warns), `"error"`, or `"keep"` (an explicit `NA`
row that conserves totals).

### Attaching calendars to data

`join_calendar(x, cal)` attaches a calendar to a dataset as a
timeslice-label column **named after the calendar** (`meta$name`), from
either a `datetime` column (labels computed on the base grid) or an
existing timeslice column. Because each calendar attaches under its own
name, several calendars coexist on one dataset — and a dataset carrying
two label columns is itself a direct crosswalk between those calendars:

``` r

xt <- data.frame(datetime = seq(as.POSIXct("2025-01-01", tz = "UTC"),
                                by = "hour", length.out = 48))
xt <- join_calendar(xt, calendar("m12_h24"))
xt <- join_calendar(xt, calendar("q4_h24"))
head(xt, 3)
#>              datetime m12_h24 q4_h24
#> 1 2025-01-01 00:00:00 m01_h00 Q1_h00
#> 2 2025-01-01 01:00:00 m01_h01 Q1_h01
#> 3 2025-01-01 02:00:00 m01_h02 Q1_h02
```

### Within-calendar aggregation and the ANNUAL root

Every calendar has an implicit whole-year root named `ANNUAL`.
[`prune_calendar()`](https://optimal2050.github.io/timescales/r/reference/prune_calendar.md)
truncates a calendar at one of its own timeframes, and
[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)
accepts a timeframe name for `target=`:

``` r

cal <- calendar("q4_h24")
x <- data.frame(timeslice = calendar_timeslices(cal), energy = 1)
recast_calendar(x, cal, target = "ANNUAL", year = 2025, rule = "sum")
#>   timeslice energy
#> 1    ANNUAL     96
```

## The \*scales naming lattice (glossary)

The sibling packages `timescales` (time) and `geoscales` (space) share
one vocabulary; no word changes meaning between the packages.

| term | definition | timescales | geoscales | energyRt |
|----|----|----|----|----|
| frame | a named axis of resolution; the ordered frames form the hierarchy, coarsest first, with an implicit root | `@timeframes` | `@geoframes` | `commodity@timeframe` / `@geoframe` |
| members | the items of a frame: the nodes of the hierarchy at that frame, ordered and unique within it (`"d015"` at `YDAY`, `"d015_h00"` at `HOUR`; region codes). The members of the finest frame are the leaves | `@members[[tf]]` | `@members[[gf]]` | `@timeframes[[f]]` entries |
| member name | identity of a member. The naming rule: time COMPOSES (token labels `_`-joined, coarsest to finest: `"d015_h00"`); space AUTHORS (the member is the ID, in its geoframe) | `leaftable[[tf]]` | `leaftable[[gf]]` | `@timeframes[[f]]` entries |
| token label | the name a token gives a member inside its parent (`"h00"`, the hour of the day). Derived from the member name, never stored; selected with `token =`, attached by `join_calendar(tokens = TRUE)` | derived | — | timetable columns |
| leaftable | the leaf enumeration: one row per leaf — its member at every frame, plus weights; the finest frame column is the leaf column | `@leaftable` | `@leaftable` | `calendar@timetable` (legacy name; holds token labels per frame) |
| nodes at frame f | the members of f, which are the leaves of the object pruned at f ([`prune_calendar()`](https://optimal2050.github.io/timescales/r/reference/prune_calendar.md) / `prune_geoscale()`) | `calendar_timeslices(x, f)` | derived | stored (cached view) |
| share / width / weight | time: `share` = one unit of the timeframe as a fraction of the year, `width` = the length in units, `weight` = the times the timeslice repeats; their product `total` is the part of the whole, sums to coverage and aggregates by SUM (universal). energyRt’s share-weighted-mean parent rule is the solver-facing one | `share`, `width`, `weight`, `total` columns | named weight columns, share derived | `timeslice_share` |
| tokens / providers | domain-specific generators (grammar rules / data sources); deliberately separate concepts | token registry | provider registry | — |
| year-qualified calendar | YEAR as an explicit timeframe (`y2020_m01_h00`). Deferred: year stays an external dimension — the pair `(year, timeslice)` — matching what the solver consumes; `meta$year_qualified` reserves the flag | flag only | — | year = model dimension |

The route halves are named per domain:
[`recast_to_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md)
/
[`recast_from_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md)
route through the base datetime grid; `recast_to_geoatoms()` /
`recast_from_geoatoms()` route through the leaf layer. Both compose into
their package’s fused `recast_*()` verb, and both packages resolve
aggregation rules the same way: explicit `rule=`, then the registry,
then an error — never a silent fallback.

## Design boundaries

- **Year-bounded calendars, multi-year base.** A calendar describes one
  model year (or a fraction of one); the base instant grid
  ([`base_calendar()`](https://optimal2050.github.io/timescales/r/reference/base_calendar.md))
  spans real multi-year time, which is how leap years stay
  representable. Multi-year horizons remain a future layer.
- **Label-stable.** A calendar’s timeslice IDs and ordering are fixed at
  construction time. Conversions never mutate them.
- **Explicit registries only.** Constructors return values; the token,
  rule, and conversion registries change behaviour only through explicit
  registration.
