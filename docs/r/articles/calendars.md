# Calendar catalog

## The catalog

`timescales` ships a catalog of named calendar designs. `calendar(id)`
builds one, the dataset `calendars` holds them built, and
[`calendar_catalog()`](https://optimal2050.github.io/timescales/r/reference/calendar_catalog.md)
returns the table.

``` r

identical(calendar_leaftable(calendar("m12_h24")),
          calendar_leaftable(calendars$m12_h24))
#> [1] TRUE
```

| column | values |
|----|----|
| `coverage_class` | `complete`: every instant has a timeslice. `truncated`: a stylised year that drops instants (`d365` has no 29 February). `averaged`: timeslices merge recurring periods (`q4_h24` is an average day per quarter) |
| `regularity` | marks designs whose timeslices differ in length within a timeframe (`m12_md365`: February is short) |

The hours of every design are the timeframe `HOUR`, one hour as the
unit. In designs of dated days (`d365_h24`, `m12_md365_h24`) each hour
is there once; in an averaged design it repeats on the days it stands
for, its weight: 31 for an hour of January in `m12_h24`. A subset made
with
[`filter_calendar()`](https://optimal2050.github.io/timescales/r/reference/filter_calendar.md)
is not a catalog design; its coverage class is `sampled`.

The families follow, each with one member drawn.

### Days of the year

Day counters, with hours or without: `d365_h24` is the 8,760 hours of a
year, and some models use stylised years of 360 or 364 days.

``` r

fam("^d3[0-9]{2}(_h24)?$")
```

| id       | timeframes | n_timeslices | coverage_class | regularity |
|:---------|:-----------|-------------:|:---------------|:-----------|
| d360     | YDAY       |          360 | truncated      | regular    |
| d364     | YDAY       |          364 | truncated      | regular    |
| d365     | YDAY       |          365 | truncated      | regular    |
| d366     | YDAY       |          366 | complete       | regular    |
| d360_h24 | YDAY/HOUR  |         8640 | truncated      | regular    |
| d364_h24 | YDAY/HOUR  |         8736 | truncated      | regular    |
| d365_h24 | YDAY/HOUR  |         8760 | truncated      | regular    |
| d366_h24 | YDAY/HOUR  |         8784 | complete       | regular    |

``` r

gg_calendar(calendars$d365_h24)
```

![](calendars_files/figure-html/unnamed-chunk-3-1.png)

### Months

Twelve months (`m01..m12`, or `JAN..DEC` as `m12a`), with an average day
of 24 hours or without.

``` r

fam("^m12(a|_h24|a_h24)?$")
```

| id       | timeframes | n_timeslices | coverage_class | regularity |
|:---------|:-----------|-------------:|:---------------|:-----------|
| m12      | MONTH      |           12 | complete       | regular    |
| m12a     | MONTH      |           12 | complete       | regular    |
| m12_h24  | MONTH/HOUR |          288 | averaged       | regular    |
| m12a_h24 | MONTH/HOUR |          288 | averaged       | regular    |

``` r

gg_calendar(calendars$m12_h24)
```

![](calendars_files/figure-html/unnamed-chunk-5-1.png)

### Month and day of the month

A real month and day structure, for data keyed that way. It is not a
product of two tokens: February is short.

``` r

fam("^m12_md")
```

| id            | timeframes      | n_timeslices | coverage_class | regularity |
|:--------------|:----------------|-------------:|:---------------|:-----------|
| m12_md360     | MONTH/MDAY      |          360 | truncated      | regular    |
| m12_md360_h24 | MONTH/MDAY/HOUR |         8640 | truncated      | regular    |
| m12_md365     | MONTH/MDAY      |          365 | truncated      | irregular  |
| m12_md365_h24 | MONTH/MDAY/HOUR |         8760 | truncated      | irregular  |
| m12_md366     | MONTH/MDAY      |          366 | complete       | irregular  |
| m12_md366_h24 | MONTH/MDAY/HOUR |         8784 | complete       | irregular  |

``` r

gg_calendar(calendars$m12_md365)
```

![](calendars_files/figure-html/unnamed-chunk-7-1.png)

``` r

md <- calendar_leaftable(calendars$m12_md365)
tail(md[md$MONTH == "m02", ], 2)
```

| MONTH | MDAY    |   share | width | weight |   total |
|:------|:--------|--------:|------:|-------:|--------:|
| m02   | m02_d27 | 0.00274 |     1 |      1 | 0.00274 |
| m02   | m02_d28 | 0.00274 |     1 |      1 | 0.00274 |

``` r

datetime_to_timeslice(as.Date(c("2021-03-15", "2020-02-29")),
                      calendars$m12_md365)
#> [1] "m03_d15" NA
```

### Quarters and seasons

Four quarters, or the meteorological seasons. Winter is December to
February and crosses the year boundary, which is why `SEASON` is a
timeframe of its own.

``` r

fam("^(q4|s4)(_h24)?$")
```

| id     | timeframes   | n_timeslices | coverage_class | regularity |
|:-------|:-------------|-------------:|:---------------|:-----------|
| q4     | QUARTER      |            4 | complete       | regular    |
| s4     | SEASON       |            4 | complete       | regular    |
| q4_h24 | QUARTER/HOUR |           96 | averaged       | regular    |
| s4_h24 | SEASON/HOUR  |           96 | averaged       | regular    |

``` r

gg_calendar(calendars$s4_h24)
```

![](calendars_files/figure-html/unnamed-chunk-10-1.png)

### Weeks

52 or 53 weeks, with an average day (`_h24`) or the 168 hours of the
week (`_h168`).

``` r

fam("^w5")
```

| id       | timeframes | n_timeslices | coverage_class | regularity |
|:---------|:-----------|-------------:|:---------------|:-----------|
| w52      | WEEK       |           52 | truncated      | regular    |
| w53      | WEEK       |           53 | complete       | regular    |
| w52_h24  | WEEK/HOUR  |         1248 | averaged       | regular    |
| w53_h24  | WEEK/HOUR  |         1272 | averaged       | regular    |
| w52_h168 | WEEK/WHOUR |         8736 | truncated      | regular    |
| w53_h168 | WEEK/WHOUR |         8904 | complete       | irregular  |

``` r

gg_calendar(calendars$w52_h24)
```

![](calendars_files/figure-html/unnamed-chunk-12-1.png)

### Weekdays and day types

The seven weekdays, or workdays and weekends: the smallest designs that
keep the weekly cycle of demand.

``` r

fam("^(wd7|wk2)")
```

| id      | timeframes   | n_timeslices | coverage_class | regularity |
|:--------|:-------------|-------------:|:---------------|:-----------|
| wd7     | WDAY         |            7 | averaged       | regular    |
| wd7_h24 | WDAY/HOUR    |          168 | averaged       | regular    |
| wk2     | DAYTYPE      |            2 | averaged       | regular    |
| wk2_h24 | DAYTYPE/HOUR |           48 | averaged       | regular    |

``` r

gg_calendar(calendars$wk2_h24)
```

![](calendars_files/figure-html/unnamed-chunk-14-1.png)

### Hour types

Blocks of hours, alone or under a coarser timeframe.

| timeframe | token | members |
|----|----|----|
| `SEASON` | `s4` | `WIN` (December to February), `SPR`, `SUM`, `FAL` |
| `DAYTYPE` | `wk2` | `WORKDAY` (Monday to Friday), `WEEKEND` |
| `HOUR` | `hp3` | `DAY` (h06 to h16, 11 hours), `PEAK` (h17 to h20, 4 hours), `NIGHT` (h21 to h05, 9 hours) |

``` r

fam("hp3$")
```

| id       | timeframes   | n_timeslices | coverage_class | regularity |
|:---------|:-------------|-------------:|:---------------|:-----------|
| hp3      | HOUR         |            3 | averaged       | regular    |
| d365_hp3 | YDAY/HOUR    |         1095 | averaged       | regular    |
| m12a_hp3 | MONTH/HOUR   |           36 | averaged       | regular    |
| s4_hp3   | SEASON/HOUR  |           12 | averaged       | regular    |
| q4_hp3   | QUARTER/HOUR |           12 | averaged       | regular    |

``` r

gg_calendar(calendars$s4_hp3)
```

![](calendars_files/figure-html/unnamed-chunk-16-1.png)

All three map from datetimes. The blocks are defaults: another peak
window is a token registered with
[`register_calendar_token()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_token.md).

``` r

dtm <- as.POSIXct(c("2021-01-15 03:00", "2021-01-16 18:00",
                    "2021-07-14 12:00"), tz = "UTC")
data.frame(datetime = format(dtm),
           s4_hp3 = datetime_to_timeslice(dtm, calendars$s4_hp3),
           wk2_h24 = datetime_to_timeslice(dtm, calendars$wk2_h24))
```

| datetime            | s4_hp3    | wk2_h24     |
|:--------------------|:----------|:------------|
| 2021-01-15 03:00:00 | WIN_NIGHT | WORKDAY_h03 |
| 2021-01-16 18:00:00 | WIN_PEAK  | WEEKEND_h18 |
| 2021-07-14 12:00:00 | SUM_DAY   | WORKDAY_h12 |

### Fiscal years starting in April

The same designs with the year starting on 1 April, as in Indian
reporting; the members start at `m04` and `Q2`.

``` r

fam("^fy04")
```

| id            | timeframes   | n_timeslices | coverage_class | regularity |
|:--------------|:-------------|-------------:|:---------------|:-----------|
| fy04_m12      | MONTH        |           12 | complete       | regular    |
| fy04_m12_h24  | MONTH/HOUR   |          288 | averaged       | regular    |
| fy04_q4       | QUARTER      |            4 | complete       | regular    |
| fy04_q4_h24   | QUARTER/HOUR |           96 | averaged       | regular    |
| fy04_d365     | YDAY         |          365 | truncated      | regular    |
| fy04_d365_h24 | YDAY/HOUR    |         8760 | truncated      | regular    |

``` r

gg_calendar(calendars$fy04_m12)
```

![](calendars_files/figure-html/unnamed-chunk-19-1.png)

## Timeslices are as long as they are

A catalog calendar gives every timeslice the part of the year it stands
for, the column `total`: January is 31/365 of the year, not 1/12. This
is what makes `rule = "sum"` keep totals and `weighted_mean` weight
correctly.

``` r

head(calendar_leaftable(calendars$m12)[c("MONTH", "total")], 3)
```

| MONTH |   total |
|:------|--------:|
| m01   | 0.08493 |
| m02   | 0.07671 |
| m03   | 0.08493 |

## Share, width and weight

Three numbers state the length of a timeslice; their product `total` is
the time it stands for, and sums to the part of the year the calendar
covers.

| number | meaning |
|----|----|
| `share` | one unit of the timeframe, as a fraction of the year: one hour for a timeslice counted in hours, the timeslice itself for a month, a season, a day or a week |
| `width` | the length on the time axis, in those units |
| `weight` | the number of times the timeslice repeats; 0 leaves it out |

[`calendar_width()`](https://optimal2050.github.io/timescales/r/reference/calendar_width.md)
gives the numbers with the unit in hours, and the hours the timeslice
stands for.

``` r

one <- function(id, timeslice) {
  w <- calendar_width(calendars[[id]])
  cbind(calendar = id, w[match(timeslice, w[[1]]), -1])
}
rbind(one("d365_h24", "d015_h12"), one("s4_h24", "WIN_h12"),
      one("s4_hp3", "WIN_DAY"), one("wd7", "MON"), one("m12", "m01"))
```

| calendar | unit_hours | width |   weight |    hours |
|:---------|-----------:|------:|---------:|---------:|
| d365_h24 |          1 |     1 |  1.00000 |    1.000 |
| s4_h24   |          1 |     1 | 90.00000 |   90.000 |
| s4_hp3   |          1 |    11 | 90.00000 |  990.000 |
| wd7      |         24 |     1 | 52.14286 | 1251.429 |
| m12      |        744 |     1 |  1.00000 |  744.000 |

A dated hour is one hour, once. An hour of an average day repeats on 90
days. The `DAY` block of `s4_hp3` is 11 hours wide and repeats on 90
days. A weekday is one day in each of the 52.14 weeks of the year. A
month is its own unit, once.

A timeframe may declare its unit in hours in `meta$units`; `HOUR` and
the hour types declare one hour. A timeframe without a declared unit is
its own unit.

## Full, sampled and average-day calendars

A typical day is modelled in two ways: by sampling, which keeps real
days and leaves the rest of the year out, or by averaging, which merges
the days of a season into one.

``` r

full    <- calendars$d365_h24
sampled <- filter_calendar(full, "YDAY",
                           timeslice = c("d015", "d105", "d196", "d288"))
average <- calendars$s4_h24
blocks  <- calendars$s4_hp3

one <- function(cal, name, timeslice) {
  lt <- calendar_leaftable(cal)
  i <- match(timeslice, calendar_timeslices(cal))
  data.frame(calendar = name, timeslice = timeslice,
             share_hours = round(lt$share[i] * 8760, 2),
             width = lt$width[i], weight = lt$weight[i],
             covered = round(unname(calendar_coverage(cal)), 4))
}
rbind(one(full, "full", "d015_h12"),
      one(sampled, "sampled", "d015_h12"),
      one(average, "average day", "WIN_h12"),
      one(blocks, "hour types", "WIN_DAY"))
```

| calendar    | timeslice | share_hours | width | weight | covered |
|:------------|:----------|------------:|------:|-------:|--------:|
| full        | d015_h12  |           1 |     1 |      1 |   1.000 |
| sampled     | d015_h12  |           1 |     1 |      1 |   0.011 |
| average day | WIN_h12   |           1 |     1 |     90 |   1.000 |
| hour types  | WIN_DAY   |           1 |    11 |     90 |   1.000 |

| calendar | what a timeslice is | what it covers |
|----|----|----|
| full | one dated hour | the year |
| sampled | one dated hour | 96 of 8,760 hours; the rest is absent, and the sample is read against its source |
| average day | one hour of the day, repeated on the 90 days of the season | the year, without a source |
| hour types | a block 11 hours wide, repeated on 90 days | the year |

A sample is known by the source it records or by timeslices of weight 0;
an averaged design has neither. In the figures the sample is drawn
against its source, the hours left out empty, and the average day fills
each season with its 24 hours.

``` r

gg_calendar(full, max_segments = 1000)
```

![](calendars_files/figure-html/three-kinds-full-1.png)

``` r

gg_calendar(sampled, max_segments = 1000)
```

![](calendars_files/figure-html/three-kinds-sampled-1.png)

``` r

gg_calendar(average)
```

![](calendars_files/figure-html/three-kinds-average-1.png)

## Fiscal years: the `fy04_*` family

Many reporting systems run from April to March. The `fy04_*` designs
start the model year on 1 April: model year `y` runs from 1 April `y` to
31 March `y + 1`, so the Indian “FY 2021-22” is model year 2021.

``` r

fy <- calendar("fy04_m12")
calendar_timeslices(fy, "MONTH")
#>  [1] "m04" "m05" "m06" "m07" "m08" "m09" "m10" "m11" "m12" "m01" "m02" "m03"
range(as.Date(expand_calendar(fy, 2021, by = "day")$datetime))
#> [1] "2021-04-01" "2022-03-31"
datetime_to_timeslice(as.Date("2022-01-15"), fy)
#> [1] "m01"
```

| rule | consequence |
|----|----|
| labels stay Gregorian | April is `m04` and April to June is `Q2`; only the order of the members starts at the anchor |
| the catalog is UTC | data in local time maps as it is; for UTC instants at Indian midnight pass `utc_offset_minutes = 330L`. Constant offsets only: no time zones, no daylight saving |
| leap years | `fy04_d365` drops the 29 February of the following Gregorian year and keeps March aligned |

Any other start is an argument of any design:
`calendar("m12", year_start = list(month = 7L, day = 1L))`.

## Figures of a calendar

[`vignette("visualization")`](https://optimal2050.github.io/timescales/r/articles/visualization.md)
covers the figures on real data.
[`gg_calendar()`](https://optimal2050.github.io/timescales/r/reference/gg_calendar.md)
(also
[`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html);
[`plot()`](https://rdrr.io/r/graphics/plot.default.html) draws it) shows
the structure: one band per timeframe under the `ANNUAL` root, widths as
shares of the year. The colour restarts inside each parent
(`color_pattern = "within"`), and bands above `max_segments` are binned
before drawing.

With `data` and `z` each band is filled with the value recast to its
timeframe: here a year of wind in Reykjavik, from the annual mean to the
months and hours.

``` r

wind <- merra2_cities |>
  filter(city == "Reykjavik") |>
  mutate(timeslice = datetime_to_timeslice(datetime, calendars$m12_h24)) |>
  summarise(W50M = mean(W50M), .by = timeslice)
gg_calendar(calendars$m12_h24, data = wind, z = "W50M",
            rule = "weighted_mean", year = 2019) +
  ggplot2::labs(fill = "m/s")
```

![](calendars_files/figure-html/icicle-data-1.png)

`type = "heatmap"` lays the same data out by the timeframes: the finest
up, the next across, coarser ones as facets. The axes carry the token
labels, so `m12_h24` is a grid of 12 months by 24 hours.

``` r

gg_calendar(calendars$m12_h24, data = wind, z = "W50M", palette = "C",
            type = "heatmap")
```

![](calendars_files/figure-html/unnamed-chunk-22-1.png)

[`calendar_layout()`](https://optimal2050.github.io/timescales/r/reference/calendar_layout.md)
returns the rectangles of the first figure as a table, for other
plotting systems.

``` r

head(calendar_layout(calendars$q4_h24), 5)
```

| timeframe | label | timeslice | rank | xmin | xmax | ymin | ymax | total | share | width | weight | order | within |
|:---|:---|:---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| ANNUAL | ANNUAL | ANNUAL | 0 | 0.00000 | 1.00000 | 2 | 2.9 | 1.00000 | 1.00000 | 1 | 1 | 1 | 1 |
| QUARTER | Q1 | Q1 | 1 | 0.00000 | 0.24658 | 1 | 1.9 | 0.24658 | 0.24658 | 1 | 1 | 1 | 1 |
| QUARTER | Q2 | Q2 | 1 | 0.24658 | 0.49589 | 1 | 1.9 | 0.24932 | 0.24932 | 1 | 1 | 25 | 2 |
| QUARTER | Q3 | Q3 | 1 | 0.49589 | 0.74795 | 1 | 1.9 | 0.25205 | 0.25205 | 1 | 1 | 49 | 3 |
| QUARTER | Q4 | Q4 | 1 | 0.74795 | 1.00000 | 1 | 1.9 | 0.25205 | 0.25205 | 1 | 1 | 73 | 4 |

## Wall calendars

`type = "wall"` draws one panel per month, the days in a grid of weeks.
Which weekday a date falls on depends on the year, so `year` is needed;
without it the days are laid out seven to a row, with a message.

``` r

gg_calendar(calendar("m12_md365"), type = "wall", year = 2021)
```

![](calendars_files/figure-html/unnamed-chunk-24-1.png)

Daily data fills the cells (finer data is aggregated by `fun`), and
fiscal calendars start in April.

``` r

cal <- calendar("fy04_d365")
set.seed(1)
x <- data.frame(timeslice = calendar_timeslices(cal),
                v = cumsum(rnorm(365)))
gg_calendar(cal, data = x, z = "v", year = 2021, type = "wall")
```

![](calendars_files/figure-html/unnamed-chunk-25-1.png)

[`calendar_weekdays()`](https://optimal2050.github.io/timescales/r/reference/calendar_weekdays.md)
returns the dates, weekdays and weeks behind the figure, and
[`calendar_wall_layout()`](https://optimal2050.github.io/timescales/r/reference/calendar_wall_layout.md)
its tiles.

``` r

head(calendar_weekdays(calendar("m12_md365"), 2021), 3)
```

| timeslice | date       | MONTH | mday | wday | wrow | wyear |
|:----------|:-----------|:------|-----:|:-----|-----:|------:|
| m01_d01   | 2021-01-01 | m01   |    1 | FRI  |    1 |     1 |
| m01_d02   | 2021-01-02 | m01   |    2 | SAT  |    1 |     1 |
| m01_d03   | 2021-01-03 | m01   |    3 | SUN  |    1 |     1 |

## Recasting across the catalog

Any two catalog calendars convert into each other, and totals are kept
under `rule = "sum"`.

``` r

x <- data.frame(timeslice = calendar_timeslices(calendars$m12),
                energy = c(310, 280, 300, 250, 220, 230,
                           260, 270, 240, 250, 280, 320))
recast_calendar(x, calendars$m12, calendars$s4, year = 2021, rule = "sum",
                by = "day")
```

| timeslice | energy |
|:----------|-------:|
| WIN       |    910 |
| SPR       |    770 |
| SUM       |    760 |
| FAL       |    770 |

The root `ANNUAL` aggregates within one calendar.

``` r

recast_calendar(x, calendars$m12, target = "ANNUAL", year = 2021,
                rule = "sum", by = "day")
```

| timeslice | energy |
|:----------|-------:|
| ANNUAL    |   3210 |
