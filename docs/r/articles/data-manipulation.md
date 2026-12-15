# Data manipulation with calendars

## The verbs

| verb | direction | what it does |
|----|----|----|
| [`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md) | datetimes to labels | the timeslice of each instant |
| [`expand_calendar()`](https://optimal2050.github.io/timescales/r/reference/expand_calendar.md) | calendar to grid | the datetime grid of a model year |
| [`join_calendar()`](https://optimal2050.github.io/timescales/r/reference/join_calendar.md) | calendar to columns | adds labels, timeframe columns, share and weight to a table; no aggregation |
| [`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md) | calendar A to calendar B | converts values between resolutions, one rule per column |
| [`recast_to_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md), [`recast_from_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md) | the halves of the route | down to the base grid, up from it |
| [`calendar_map_between()`](https://optimal2050.github.io/timescales/r/reference/calendar_map_between.md) | crosswalk A to B | the conversion as a small table |
| [`register_calendar_rule()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_rule.md), [`register_calendar_map_between()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_map.md), [`register_calendar_conversion()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_conversion.md) | registries | rules per column, exact crosswalks, functions that replace a conversion |

The examples use the `merra2_cities` sample shipped with the package:
twelve cities, the 8,760 hours of 2019. Every verb accepts a
`data.frame`, tibble, `data.table`, dtplyr or arrow input (see
[Backends](#backends)).

## From datetimes to timeslices

[`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md)
applies the alignment rules of the calendar and returns the timeslice
each instant falls in, or `NA` where the calendar does not cover it.

``` r

cal <- calendars$m12_h24
merra2_cities |>
  mutate(timeslice = datetime_to_timeslice(datetime, cal)) |>
  select(city, datetime, timeslice, T10M) |>
  head(3)
```

| city    | datetime            | timeslice | T10M |
|:--------|:--------------------|:----------|-----:|
| Beijing | 2019-01-01 00:30:00 | m01_h00   |  -10 |
| Beijing | 2019-01-01 01:30:00 | m01_h01   |   -9 |
| Beijing | 2019-01-01 02:30:00 | m01_h02   |   -6 |

[`expand_calendar()`](https://optimal2050.github.io/timescales/r/reference/expand_calendar.md)
goes the other way: one row per point of the base grid of a model year,
with its timeslice. Every conversion passes through this grid.

``` r

expand_calendar(calendars$m12, year = 2020, by = "day") |> head(3)
```

| datetime   | year | timeslice |
|:-----------|-----:|:----------|
| 2020-01-01 | 2020 | m01       |
| 2020-01-02 | 2020 | m01       |
| 2020-01-03 | 2020 | m01       |

## Joining a calendar to a table

A panel of means by city and timeslice serves the rest of the article.

``` r

panel <- merra2_cities |>
  mutate(timeslice = datetime_to_timeslice(datetime, cal)) |>
  summarise(across(c(T10M, SWGDN), mean), .by = c(city, timeslice))
head(panel, 3)
```

| city    | timeslice |     T10M |    SWGDN |
|:--------|:----------|---------:|---------:|
| Beijing | m01_h00   | -6.06452 | 115.1290 |
| Beijing | m01_h01   | -4.19355 | 253.3226 |
| Beijing | m01_h02   | -1.77419 | 364.8064 |

``` r

gg_calendar(cal, data = filter(panel, city == "Helsinki"), z = "T10M",
            type = "heatmap", palette = "H")
```

![](data-manipulation_files/figure-html/unnamed-chunk-4-1.png)

[`join_calendar()`](https://optimal2050.github.io/timescales/r/reference/join_calendar.md)
adds columns and converts nothing: a label column named after the
calendar and, on request, the timeframe columns and the share and
weight, all prefixed with the name. The key is found by name: a column
named like the calendar, else `timeslice`, else a `datetime` column.

``` r

panel |>
  join_calendar(cal, timeframes = TRUE, meta = TRUE) |>
  head(3)
```

| city | timeslice | T10M | SWGDN | m12_h24 | m12_h24.MONTH | m12_h24.HOUR | m12_h24.share | m12_h24.width | m12_h24.weight | m12_h24.total |
|:---|:---|---:|---:|:---|:---|:---|---:|---:|---:|---:|
| Beijing | m01_h00 | -6.06452 | 115.1290 | m01_h00 | m01 | m01_h00 | 0.00011 | 1 | 31 | 0.00354 |
| Beijing | m01_h01 | -4.19355 | 253.3226 | m01_h01 | m01 | m01_h01 | 0.00011 | 1 | 31 | 0.00354 |
| Beijing | m01_h02 | -1.77419 | 364.8064 | m01_h02 | m01 | m01_h02 | 0.00011 | 1 | 31 | 0.00354 |

A timeframe column holds the member of the row (`m01_h00` at `HOUR`);
`tokens = TRUE` adds the token label (`h00`) as
`"<name>.token.<TIMEFRAME>"`.

Since each calendar joins under its own name, several can sit on one
table, which is then a crosswalk between them. Existing columns are
never overwritten; a clash is an error.

``` r

merra2_cities |>
  filter(city == "Helsinki") |>
  join_calendar(calendars$m12_h24) |>
  join_calendar(calendars$q4_hp3) |>
  select(datetime, m12_h24, q4_hp3) |>
  head(3)
```

| datetime            | m12_h24 | q4_hp3 |
|:--------------------|:--------|:-------|
| 2019-01-01 00:30:00 | NA      | NA     |
| 2019-01-01 01:30:00 | NA      | NA     |
| 2019-01-01 02:30:00 | NA      | NA     |

## Recasting between calendars

[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)
converts values from one calendar to another. Aggregation and
disaggregation are one operation, routed through the base grid. Three
rules apply.

**1. One rule per value column, and it is mandatory.** `rule=` serves
all columns of a call; a rule registered for a column name serves every
call. Here temperature is intensive and irradiance stands for an
extensive quantity.

``` r

register_calendar_rule("T10M",  "weighted_mean")
register_calendar_rule("SWGDN", "sum")
q <- recast_calendar(panel, cal, calendars$q4, year = 2019)
head(q, 4)
```

| timeslice | city    |     T10M |     SWGDN |
|:----------|:--------|---------:|----------:|
| Q1        | Beijing |  1.57130 | 10997.608 |
| Q2        | Beijing | 20.29625 | 19162.382 |
| Q3        | Beijing | 25.33197 | 16604.304 |
| Q4        | Beijing |  4.98687 |  8578.376 |

| rule            | meaning                                                |
|-----------------|--------------------------------------------------------|
| `sum`           | totals are kept: split going down, summed going up     |
| `weighted_mean` | mean weighted by the declared shares                   |
| `mean`          | plain mean over the grid points                        |
| `copy`          | the common value within the target; an error otherwise |
| `sd`            | dispersion over the grid points; up only               |

``` r

library(ggplot2)
ggplot(q, aes(timeslice, T10M, group = city, colour = city)) +
  geom_line() +
  scale_colour_viridis_d(option = "H", end = 0.8) +
  labs(x = NULL, y = "degC") +
  theme_calendar()
```

![](data-manipulation_files/figure-html/unnamed-chunk-8-1.png)

**2. Identifier columns stay.** Columns that are neither the key nor
values (here `city`) group the result, so a panel converts in one call
and totals are kept per group. `target` also accepts a timeframe of the
source calendar, `"ANNUAL"` being the root.

``` r

panel |>
  select(city, timeslice, SWGDN) |>
  recast_calendar(cal, target = "ANNUAL", year = 2019) |>
  left_join(summarise(panel, from_panel = sum(SWGDN), .by = city),
            by = "city") |>
  head(4)
```

| timeslice | city      |    SWGDN | from_panel |
|:----------|:----------|---------:|-----------:|
| ANNUAL    | Beijing   | 55342.67 |   55342.67 |
| ANNUAL    | Cape Town | 64983.83 |   64983.83 |
| ANNUAL    | Dakar     | 74552.53 |   74552.53 |
| ANNUAL    | Delhi     | 64217.18 |   64217.18 |

**3. Coverage is explicit.** Grid points the target does not cover
follow `na_action`.

| `na_action`        | effect                                           |
|--------------------|--------------------------------------------------|
| `"drop"` (default) | dropped, with a warning                          |
| `"keep"`           | a row with an `NA` timeslice, so totals are kept |
| `"error"`          | the call stops                                   |

The result holds every timeslice of the target, with `NA` where nothing
landed.

## The halves of the route

[`recast_to_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md)
takes timeslice data down to the base grid: extensive columns are split
so that totals are kept, and a `weight` column carries the source
shares.

``` r

m <- data.frame(timeslice = sprintf("m%02d", 1:12), energy = 1:12)
g <- recast_to_datetime(m, calendars$m12, year = 2019, rule = "sum",
                        by = "day")
head(g, 2)
```

| datetime   | year |  energy |  weight |
|:-----------|-----:|--------:|--------:|
| 2019-01-01 | 2019 | 0.03226 | 0.00274 |
| 2019-01-02 | 2019 | 0.03226 | 0.00274 |

``` r

sum(g$energy)
#> [1] 78
```

[`recast_from_datetime()`](https://optimal2050.github.io/timescales/r/reference/recast_to_datetime.md)
brings datetime rows up into any calendar. The two together are
[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md).

``` r

recast_from_datetime(g, calendars$q4, rule = "sum", by = "day")
```

| timeslice | year | energy |
|:----------|-----:|-------:|
| Q1        | 2019 |      6 |
| Q2        | 2019 |     15 |
| Q3        | 2019 |     24 |
| Q4        | 2019 |     33 |

Between the halves the data is on the grid, where weather covariates can
be joined by datetime, a season filtered out, or the series resampled.

## The crosswalk

Every recast is a join against a small crosswalk: one row per pair of
overlapping timeslices, with the counts of grid points and the share
weights.

``` r

calendar_map_between(calendars$m12, calendars$q4, year = 2019) |> head(4)
```

| year | m12 | q4  | n_from | n_overlap |       w |
|-----:|:----|:----|-------:|----------:|--------:|
| 2019 | m01 | Q1  |     31 |        31 | 0.08493 |
| 2019 | m02 | Q1  |     28 |        28 | 0.07671 |
| 2019 | m03 | Q1  |     31 |        31 | 0.08493 |
| 2019 | m04 | Q2  |     30 |        30 | 0.08219 |

Where an exact correspondence is known,
[`register_calendar_map_between()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_map.md)
replaces the derived crosswalk for that pair, and
[`register_calendar_conversion()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_conversion.md)
replaces the whole conversion with a function. Both are keyed by the
names of the calendars.

## Backends

The verbs are single dplyr pipelines, so the same code runs on a
`data.frame` or tibble, a `data.table` (through dtplyr) or an arrow
dataset or query.

| input | result |
|----|----|
| `data.frame`, tibble, `data.table` | the same class, with every timeslice of the target |
| dtplyr or arrow query | the query, not collected unless `collect = TRUE`; the timeslices observed only |

``` r

dt <- data.table::as.data.table(select(panel, city, timeslice, SWGDN))
dt |>
  recast_calendar(cal, calendars$q4, year = 2019, rule = "sum") |>
  class()
#> [1] "data.table" "data.frame"
```

``` r

lazy <- dtplyr::lazy_dt(dt) |>
  recast_calendar(cal, calendars$q4, year = 2019, rule = "sum")
class(lazy)
#> [1] "dtplyr_step_call" "dtplyr_step"
head(as.data.frame(dplyr::collect(lazy)), 3)
```

| timeslice | city    |    SWGDN |
|:----------|:--------|---------:|
| Q1        | Beijing | 10997.61 |
| Q2        | Beijing | 19162.38 |
| Q3        | Beijing | 16604.30 |

The calendar side of every join is a small table in memory, so an arrow
dataset on disk is not read into memory for the arithmetic.

## Time and space in one pipeline

The generic
[`recast()`](https://optimal2050.github.io/nestedscales/r/reference/recast.html)
dispatches on the scale object, so one verb chains time and space when
geoscales is loaded. The example is not run here.

``` r

x |>
  recast(cal_hourly, cal_monthly, year = 2021, rule = "sum") |>
  recast(gs, target = "state", rule = "sum")
```

The contract is the same on both sides: explicit rules, identifier
columns kept, the same backends.

## Further reading

- [Concepts](https://optimal2050.github.io/timescales/r/articles/concepts.md):
  why the route passes through the base grid, and the shared vocabulary.
- [Calendar
  catalog](https://optimal2050.github.io/timescales/r/articles/calendars.md):
  the 43 designs shipped, by family.
- [Visualization](https://optimal2050.github.io/timescales/r/articles/visualization.md):
  the same pipelines in ggplot2.
