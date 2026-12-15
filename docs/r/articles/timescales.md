# Getting started with timescales

## Purpose

Energy-system, climate and operations models divide the year into
*timeslices*, and different models choose different divisions: 365 days,
12 months, 4 quarters of 24 hours, the 168 hours of an average week. The
labels are arbitrary, the shares of the year are set by the model, and
converting data between divisions is error-prone.

`timescales` represents a division as a **Calendar**: an ordered
hierarchy of *timeframes* (`MONTH`, `HOUR`, …) whose finest members are
the timeslices. One object gives a stable schema for the labels and
their shares of the year, mappings to and from real datetimes,
conversions between any two calendars, and figures.

## A five-minute tour

### 1. Build a calendar

A calendar is named by its tokens: `m12_h24` is 12 months of 24 hours,
288 timeslices.
[`calendar_catalog()`](https://optimal2050.github.io/timescales/r/reference/calendar_catalog.md)
lists the 43 designs shipped.

``` r

cal <- calendar("m12_h24")
cal
#> Calendar: m12_h24 
#> Timeframes (2):
#>   - MONTH (12) [token: m12]
#>   - HOUR (288) [token: h24, unit: 1 h]
#> Leaf timeslices: 288
#> year_fraction: 1
#> year_start: month=1, day=1
#> utc_offset_minutes: 0
```

[`gg_calendar()`](https://optimal2050.github.io/timescales/r/reference/gg_calendar.md)
draws the object: one band per timeframe under the `ANNUAL` root, each
timeslice as wide as its share of the year.

``` r

gg_calendar(cal)
```

![](timescales_files/figure-html/unnamed-chunk-2-1.png)

| constructor | takes |
|----|----|
| `calendar("m12_h24")` | a name made of tokens |
| `calendar_build("m12", "h24")` | the tokens one by one |
| [`calendar_from_leaftable()`](https://optimal2050.github.io/timescales/r/reference/calendar_from_leaftable.md) | the table of timeslices itself |

### 2. Inspect the structure

The leaftable holds one row per timeslice.

``` r

head(calendar_leaftable(cal), 4)
```

| MONTH | HOUR    |   share | width | weight |   total |
|:------|:--------|--------:|------:|-------:|--------:|
| m01   | m01_h00 | 0.00011 |     1 |     31 | 0.00354 |
| m01   | m01_h01 | 0.00011 |     1 |     31 | 0.00354 |
| m01   | m01_h02 | 0.00011 |     1 |     31 | 0.00354 |
| m01   | m01_h03 | 0.00011 |     1 |     31 | 0.00354 |

| column | meaning |
|----|----|
| one per timeframe | the member of the row at that timeframe; the finest one is the timeslice |
| `share` | one unit of the timeframe as a fraction of the year: one hour for a timeslice counted in hours |
| `width` | the length of the timeslice, in those units |
| `weight` | the number of times the timeslice repeats: 31 for an hour of an average January day |
| `total` | `share x width x weight`, the part of the year the timeslice stands for |

``` r

calendar_timeframes(cal)
#> [1] "MONTH" "HOUR"
calendar_timeslices(cal, "MONTH")
#>  [1] "m01" "m02" "m03" "m04" "m05" "m06" "m07" "m08" "m09" "m10" "m11" "m12"
```

### 3. Map datetimes to timeslices

``` r

times <- as.POSIXct(c("2025-01-15 03:00", "2025-07-20 18:00"), tz = "UTC")
datetime_to_timeslice(times, cal)
#> [1] "m01_h03" "m07_h18"
```

### 4. Convert data between calendars

Monthly values become quarterly means, weighted by the days of each
month.

``` r

monthly <- data.frame(
  timeslice = sprintf("m%02d", 1:12),
  load  = c(120, 118, 105,  92,  85,  88,  95, 100,  98,  90, 105, 122)
)
recast_calendar(monthly, source = calendar("m12"), target = calendar("q4"),
                year = 2025, rule = "weighted_mean", by = "day")
```

| timeslice |      load |
|:----------|----------:|
| Q1        | 114.21111 |
| Q2        |  88.29670 |
| Q3        |  97.66304 |
| Q4        | 105.67391 |

The rule is mandatory, given per call or registered per column with
[`register_calendar_rule()`](https://optimal2050.github.io/timescales/r/reference/register_calendar_rule.md);
no rule is guessed.
[`join_calendar()`](https://optimal2050.github.io/timescales/r/reference/join_calendar.md)
adds the labels and timeframe columns of a calendar to a table without
converting it.

### 5. Draw data on a calendar

A load by timeslice serves as the example: higher in winter, and higher
in the afternoon.
[`join_calendar()`](https://optimal2050.github.io/timescales/r/reference/join_calendar.md)
adds the month and the hour of the day of each timeslice; `x` keeps the
two columns the figures need.

``` r

library(ggplot2)
xt <- data.frame(timeslice = calendar_timeslices(cal)) |>
  join_calendar(cal, timeframes = TRUE, tokens = TRUE)
month <- as.integer(factor(xt$m12_h24.MONTH))
hour  <- as.integer(xt$m12_h24.token.HOUR) - 1
xt$load <- 100 + 20 * cos(2 * pi * (month - 1) / 12) +
  30 * sin(2 * pi * (hour - 9) / 24)
x <- xt[c("timeslice", "load")]
head(xt[c("timeslice", "m12_h24.MONTH", "m12_h24.token.HOUR", "load")], 3)
```

| timeslice | m12_h24.MONTH | m12_h24.token.HOUR |     load |
|:----------|:--------------|:-------------------|---------:|
| m01_h00   | m01           | h00                | 98.78680 |
| m01_h01   | m01           | h01                | 94.01924 |
| m01_h02   | m01           | h02                | 91.02223 |

The same 288 values in five views. As one line, in the order of the
timeslices:

``` r

ggplot(x, aes(seq_along(load), load)) +
  geom_line() +
  labs(x = "timeslice", y = "load") +
  theme_calendar()
```

![](timescales_files/figure-html/unnamed-chunk-8-1.png)

As one line per month over the hours of the day:

``` r

ggplot(xt, aes(m12_h24.token.HOUR, load, group = m12_h24.MONTH,
              colour = m12_h24.MONTH)) +
  geom_line() +
  scale_colour_viridis_d(option = "H") +
  scale_x_discrete(breaks = calendar_breaks(8)) +
  labs(x = "hour", y = "load", colour = "month") +
  theme_calendar()
```

![](timescales_files/figure-html/unnamed-chunk-9-1.png)

As a heat map, the months across and the hours of the day up:

``` r

gg_calendar(cal, data = x, z = "load", type = "heatmap", palette = "H")
```

![](timescales_files/figure-html/unnamed-chunk-10-1.png)

On the bands of the calendar, each filled with the load averaged to its
timeframe:

``` r

gg_calendar(cal, data = x, z = "load", year = 2025, palette = "H")
```

![](timescales_files/figure-html/unnamed-chunk-11-1.png)

And on the planes of the stack:

``` r

gg_calendar(cal, data = x, z = "load", year = 2025, palette = "H",
            type = "stack")
```

![](timescales_files/figure-html/unnamed-chunk-12-1.png)

[`vignette("visualization")`](https://optimal2050.github.io/timescales/r/articles/visualization.md)
covers the layers, the wall calendar, profiles and duration curves.

## Further reading

- [Concepts](https://optimal2050.github.io/timescales/r/articles/concepts.md):
  timeframes, tokens, calendars, recasting.
- [Data
  structures](https://optimal2050.github.io/timescales/r/articles/data-structures.md):
  the parts of a `Calendar` and the registries.
- [Data
  manipulation](https://optimal2050.github.io/timescales/r/articles/data-manipulation.md):
  join, recast, crosswalks, backends.
- [Calendars](https://optimal2050.github.io/timescales/r/articles/calendars.md):
  the catalog, fiscal years, wall calendars.
- [Visualization](https://optimal2050.github.io/timescales/r/articles/visualization.md):
  the figures on real weather data.
