# Visualization with ggplot2

## The functions

| kind | functions | use |
|----|----|----|
| finished figures | [`gg_calendar()`](https://optimal2050.github.io/timescales/r/reference/gg_calendar.md) with `type =` `"icicle"`, `"stack"`, `"heatmap"` or `"wall"`; [`autoplot()`](https://ggplot2.tidyverse.org/reference/autoplot.html) returns it, [`plot()`](https://energyRt.org/reference/draw.html) draws it | a figure in one call |
| layers | [`geom_calendar()`](https://optimal2050.github.io/timescales/r/reference/geom_calendar.md), [`geom_calendar_tile()`](https://optimal2050.github.io/timescales/r/reference/geom_calendar.md), [`theme_calendar()`](https://optimal2050.github.io/timescales/r/reference/geom_calendar.md), [`calendar_breaks()`](https://optimal2050.github.io/timescales/r/reference/calendar_breaks.md) | data on a calendar as one layer of a [`ggplot()`](https://ggplot2.tidyverse.org/reference/ggplot.html) |
| data behind the figures | [`calendar_layout()`](https://optimal2050.github.io/timescales/r/reference/calendar_layout.md), [`calendar_wall_layout()`](https://optimal2050.github.io/timescales/r/reference/calendar_wall_layout.md), [`calendar_weekdays()`](https://optimal2050.github.io/timescales/r/reference/calendar_weekdays.md) | plain tables, for figures the package does not provide |

## The sample

`merra2_cities` holds hourly weather of 2019 for twelve cities, among
them Helsinki (high latitude), Lima (equatorial) and Sydney (southern
hemisphere), from NASA’s MERRA-2 reanalysis. Instants are stamped at 30
minutes past the hour;
[`datetime_to_timeslice()`](https://optimal2050.github.io/timescales/r/reference/datetime_to_timeslice.md)
places them in hourly timeslices.

``` r

head(merra2_cities, 3)
```

| city | locid | datetime | T10M | W10M | W50M | WDIR | SWGDN | ALBEDO | PRECTOTCORR | RHOA |
|:---|---:|:---|---:|---:|---:|---:|---:|---:|---:|---:|
| Beijing | 150235 | 2019-01-01 00:30:00 | -10 | 4.9 | 6.8 | 140 | 79 | 0.18 | 0 | 1.34 |
| Beijing | 150235 | 2019-01-01 01:30:00 | -9 | 5.9 | 7.0 | 150 | 211 | 0.16 | 0 | 1.34 |
| Beijing | 150235 | 2019-01-01 02:30:00 | -6 | 6.2 | 7.1 | 160 | 331 | 0.15 | 0 | 1.32 |

The examples use Helsinki and its means by month and hour.

``` r

cal <- calendars$m12_h24
hel <- filter(merra2_cities, city == "Helsinki")
hel_timeslices <- hel |>
  mutate(timeslice = datetime_to_timeslice(datetime, cal)) |>
  summarise(T10M = mean(T10M), .by = timeslice)
head(hel_timeslices, 3)
```

| timeslice |     T10M |
|:----------|---------:|
| m01_h00   | -3.54839 |
| m01_h01   | -3.41935 |
| m01_h02   | -3.38710 |

## Four figures of one calendar

The **icicle** shows the structure: one band per timeframe under the
`ANNUAL` root, widths as shares of the year.

``` r

gg_calendar(cal)
```

![](visualization_files/figure-html/structure-1.png)

The **heat map** lays data out by the timeframes: the finest up, the
next across.

``` r

gg_calendar(cal, data = hel_timeslices, z = "T10M", palette = "H",
            type = "heatmap")
```

![](visualization_files/figure-html/heatmap-1.png)

The **stack** draws one plane per timeframe, `ANNUAL` on top, each plane
cut at the shares of the year.

``` r

gg_calendar(calendars$s4_hp3, type = "stack",
            frame = TRUE, connectors = TRUE,
            frame_fill = alpha("grey60", 0.12))
```

![](visualization_files/figure-html/stack-structure-1.png)

| argument of the stack | effect |
|----|----|
| `view` | `"oblique"`, `"top-down"`, `"cavalier"`, `"cabinet"`, `"military"`, `"isometric"`, `"dimetric"`, `"trimetric"`, `"perspective"`, `"pyramid"` |
| `rotate`, `direction` | turn the planes, flip the stack |
| `frame`, `frame_fill`, `connectors` | the sheet of each plane, its tint, and guides at the corners |
| `labels` | timeframes whose members are named on the plane |
| `colour` | border colour, one per plane; `NA` for none |

With `data` and `z` every plane takes the value recast to its timeframe
(`rule` and `year` as in
[`recast_calendar()`](https://optimal2050.github.io/timescales/r/reference/recast_calendar.md)),
so the stack shares one scale, from the annual mean on top to the finest
resolution. The `colour` vector drops the borders of the dense `HOUR`
plane.

``` r

gg_calendar(cal, type = "stack",
            data = hel_timeslices, z = "T10M",
            rule = "weighted_mean", year = 2019,
            labels = "MONTH",
            colour = c("grey35", "grey35", NA),
            frame = TRUE,
            frame_fill = alpha("grey60", 0.10)) +
  labs(fill = "degC")
```

![](visualization_files/figure-html/stack-data-1.png)

The **wall** calendar draws one panel per month, the days in a grid of
weeks. Hourly datetimes are aggregated to days with `fun`. The weekday
of a date depends on the year, so `year` is needed; `week_start` takes
any of `MON..SUN`.

``` r

gg_calendar(calendar("m12_md365"), data = hel, z = "T10M",
            year = 2019, type = "wall", palette = "H") +
  labs(fill = "degC",
       title = "Helsinki daily mean temperature, 2019")
```

![](visualization_files/figure-html/wall-1.png)

## Layers

The geoms are thin: each returns one
[`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
layer whose data is derived from the data of the plot.

| property | consequence |
|----|----|
| inputs are column names (`datetime =`, `timeslice =`, `z =`), not [`aes()`](https://ggplot2.tidyverse.org/reference/aes.html) mappings | the layer aggregates before ggplot2 trains its scales, which a Stat cannot do for discrete axes |
| axes are factors in the order of the calendar | [`scale_x_discrete()`](https://ggplot2.tidyverse.org/reference/scale_discrete.html), [`facet_wrap()`](https://ggplot2.tidyverse.org/reference/facet_wrap.html) and themes apply; [`calendar_breaks()`](https://optimal2050.github.io/timescales/r/reference/calendar_breaks.md) thins a long axis and keeps its ends; a fiscal axis starts at `m04` |
| columns named in `by =` are kept | aggregation runs within each combination, and the columns serve [`facet_wrap()`](https://ggplot2.tidyverse.org/reference/facet_wrap.html) |

[`geom_calendar()`](https://optimal2050.github.io/timescales/r/reference/geom_calendar.md)
takes a datetime column. Wind in Helsinki on the full `d365_h24`
calendar, with the Global Wind Atlas colours of energypal:

``` r

ggplot(hel) +
  geom_calendar(calendar = calendars$d365_h24,
                datetime = "datetime", z = "W50M") +
  energypal::scale_fill_energy_c(palette = "windatlas") +
  scale_x_discrete(breaks = calendar_breaks(10)) +
  scale_y_discrete(breaks = calendar_breaks()) +
  labs(x = "day of year", y = "hour", fill = "m/s",
       title = "Helsinki wind speed at 50 m, 2019") +
  theme_calendar()
```

![](visualization_files/figure-html/wind-heatmap-1.png)

On `m12_h24` the same call gives an average day per month, and
`by = "city"` keeps the column for the facets. Times are UTC, so solar
noon sits at the offset of each longitude (Lima about 16 h, Sydney about
01 h); a calendar with `utc_offset_minutes` shifts it to local time.

``` r

ggplot(merra2_cities) +
  geom_calendar(calendar = cal, datetime = "datetime", z = "SWGDN",
                by = "city") +
  facet_wrap(~city) +
  energypal::scale_fill_energy_c(palette = "solaratlas_ghi") +
  scale_x_discrete(breaks = calendar_breaks(4)) +
  scale_y_discrete(breaks = calendar_breaks()) +
  labs(x = "month", y = "hour", fill = "W/m2",
       title = "Mean solar irradiance by month and hour, 2019") +
  theme_calendar()
```

![](visualization_files/figure-html/solar-heatmap-1.png)

[`geom_calendar_tile()`](https://optimal2050.github.io/timescales/r/reference/geom_calendar.md)
takes data already keyed by timeslice. The axes are the token labels of
the two timeframes, so the 288 timeslices fill a grid of 12 by 24.

``` r

ggplot(hel_timeslices) +
  geom_calendar_tile(calendar = cal, z = "T10M") +
  scale_fill_viridis_c(option = "H") +
  scale_x_discrete(breaks = calendar_breaks()) +
  scale_y_discrete(breaks = calendar_breaks()) +
  labs(x = "month", y = "hour", fill = "degC",
       title = "Helsinki mean temperature (m12_h24)") +
  theme_calendar()
```

![](visualization_files/figure-html/timeslice-tiles-1.png)

## Recasting before the plot

A panel keyed by timeslice recasts between calendars, and identifier
columns such as `city` group the result.

``` r

panel <- merra2_cities |>
  mutate(timeslice = datetime_to_timeslice(datetime, cal)) |>
  summarise(across(c(T10M, W50M), mean), .by = c(city, timeslice))
panel |>
  recast_calendar(calendars$m12_h24, calendars$s4, year = 2019,
                  rule = "weighted_mean", values = c("T10M", "W50M")) |>
  filter(city == "Helsinki")
```

| timeslice | city     |     T10M |    W50M |
|:----------|:---------|---------:|--------:|
| WIN       | Helsinki | -0.46898 | 7.65991 |
| SPR       | Helsinki |  4.89493 | 5.94733 |
| SUM       | Helsinki | 16.77717 | 5.33786 |
| FAL       | Helsinki |  7.90018 | 6.44835 |

`calendars$q4_hp3` cross-cuts months and hours with quarters and hour
types; the call is the same.

``` r

panel |>
  recast_calendar(cal, calendars$q4_hp3, year = 2019,
                  rule = "weighted_mean", values = c("T10M", "W50M")) |>
  head(4)
```

| timeslice | city    |     T10M |    W50M |
|:----------|:--------|---------:|--------:|
| Q1_DAY    | Beijing |  3.05253 | 5.68071 |
| Q1_PEAK   | Beijing | -1.88611 | 5.89778 |
| Q1_NIGHT  | Beijing |  1.29753 | 5.38963 |
| Q2_DAY    | Beijing | 21.95405 | 5.82418 |

Under `rule = "sum"` totals are kept per group: the annual irradiance of
each city equals the sum over its timeslices.

``` r

irr <- merra2_cities |>
  mutate(timeslice = datetime_to_timeslice(datetime, cal)) |>
  summarise(SWGDN = sum(SWGDN), .by = c(city, timeslice))
irr |>
  recast_calendar(cal, target = "ANNUAL", year = 2019, rule = "sum") |>
  left_join(summarise(irr, from_panel = sum(SWGDN), .by = city),
            by = "city") |>
  head(4)
```

| timeslice | city      |   SWGDN | from_panel |
|:----------|:----------|--------:|-----------:|
| ANNUAL    | Beijing   | 1685648 |    1685648 |
| ANNUAL    | Cape Town | 1972784 |    1972784 |
| ANNUAL    | Dakar     | 2267102 |    2267102 |
| ANNUAL    | Delhi     | 1954674 |    1954674 |

## One resource, three calendars

The wind year of Reykjavik on three calendars of decreasing size (months
by hours, an average day per quarter, seasons by hour types) shows what
each reduction keeps. The spatial counterpart, one wind resource at
three map resolutions, is in the [geoscales visualization
article](https://optimal2050.github.io/geoscales/r/articles/visualization.html).

``` r

rey <- merra2_cities |> filter(city == "Reykjavik")
for (id in c("m12_h24", "q4_h24", "s4_hp3")) {
  cal_i <- calendars[[id]]
  w <- rey |>
    mutate(timeslice = datetime_to_timeslice(datetime, cal_i)) |>
    summarise(W50M = mean(W50M), .by = timeslice)
  print(gg_calendar(cal_i, data = w, z = "W50M", palette = "G",
                    type = "heatmap") +
          labs(title = paste("Reykjavik wind on", id), fill = "m/s"))
}
```

![](visualization_files/figure-html/scales-trio-1.png)![](visualization_files/figure-html/scales-trio-2.png)![](visualization_files/figure-html/scales-trio-3.png)

## Profiles

Timeslices are ordered factors, so a line plot needs only `group`.
Monthly mean temperature of all cities:

``` r

panel |>
  select(city, timeslice, T10M) |>
  recast_calendar(cal, target = "MONTH", year = 2019,
                  rule = "weighted_mean") |>
  ggplot(aes(timeslice, T10M, color = city, group = city)) +
  geom_line(linewidth = 1) +
  scale_color_viridis_d(option = "H", end = 0.8) +
  labs(x = NULL, y = "degC",
       title = "Monthly mean temperature, 2019") +
  theme_calendar()
```

![](visualization_files/figure-html/resolutions-1.png)

For profiles of the day by season, the panel is recast to `s4_h24` and
[`join_calendar()`](https://optimal2050.github.io/timescales/r/reference/join_calendar.md)
adds the columns to plot by.

| column | holds |
|----|----|
| `s4_h24.SEASON` | the season of the row |
| `s4_h24.HOUR` | the member at `HOUR`: `WIN_h00`, one per season and hour |
| `s4_h24.token.HOUR` | its token label, the hour of the day `h00..h23` (with `tokens = TRUE`) |

``` r

panel |>
  recast_calendar(cal, calendars$s4_h24, year = 2019,
                  rule = "weighted_mean", values = c("T10M", "W50M")) |>
  join_calendar(calendars$s4_h24, timeframes = TRUE, tokens = TRUE) |>
  ggplot(aes(`s4_h24.token.HOUR`, T10M,
             color = `s4_h24.SEASON`, group = `s4_h24.SEASON`)) +
  geom_line(linewidth = 0.8) +
  facet_wrap(~city) +
  scale_color_viridis_d(option = "D", end = 0.85) +
  scale_x_discrete(breaks = calendar_breaks(5)) +
  labs(x = "hour (UTC)", y = "degC", color = "season",
       title = "Temperature by hour and season, 2019") +
  theme_calendar()
```

![](visualization_files/figure-html/diurnal-1.png)

## Ranges

Monthly temperature envelopes, the hourly extremes around the mean, are
one grouped
[`summarise()`](https://dplyr.tidyverse.org/reference/summarise.html)
and a
[`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html).

``` r

merra2_cities |>
  mutate(timeslice = datetime_to_timeslice(datetime, calendars$m12)) |>
  summarise(lo = min(T10M), hi = max(T10M), avg = mean(T10M),
            .by = c(city, timeslice)) |>
  mutate(timeslice = factor(timeslice,
                            levels = calendars$m12@members$MONTH)) |>
  ggplot(aes(timeslice, group = city)) +
  geom_ribbon(aes(ymin = lo, ymax = hi, fill = city), alpha = 0.3) +
  geom_line(aes(y = avg, color = city), linewidth = 1) +
  scale_fill_viridis_d(option = "H", end = 0.8) +
  scale_color_viridis_d(option = "H", end = 0.8) +
  labs(x = NULL, y = "degC",
       title = "Temperature envelopes (hourly extremes), 2019") +
  theme_calendar()
```

![](visualization_files/figure-html/ribbon-1.png)

## Duration curves

Values sorted in descending order against cumulative duration.
`join_calendar(meta = TRUE)` adds the share of the year of each
timeslice; the cumulative share times 8,760 is hours.

``` r

panel |>
  select(city, timeslice, W50M) |>
  join_calendar(cal, meta = TRUE) |>
  arrange(city, desc(W50M)) |>
  mutate(hours = cumsum(m12_h24.share) * 8760, .by = city) |>
  ggplot(aes(hours, W50M, color = city)) +
  geom_step(linewidth = 0.8) +
  scale_color_viridis_d(option = "H", end = 0.8) +
  labs(x = "hours per year", y = "m/s",
       title = "Wind speed duration curves (m12_h24), 2019") +
  theme_calendar()
```

![](visualization_files/figure-html/duration-1.png)

## Fiscal figures

The order of the members reaches every axis and facet. On the `fy04_*`
calendars (April to March, see
[`vignette("calendars")`](https://optimal2050.github.io/timescales/r/articles/calendars.md))
the wall starts in April, and its panels carry the Gregorian year
(`APR 2019` to `MAR 2020`). The sample covers 2019, so the data is cut
to the fiscal year first; otherwise January to March 2019 would fall on
the panels of 2020.

``` r

hel_fy <- hel |>
  filter(datetime >= as.POSIXct("2019-04-01", tz = "UTC"))
gg_calendar(calendar("fy04_d365"), data = hel_fy, z = "SWGDN",
            year = 2019, type = "wall", palette = "H") +
  labs(fill = "W/m2",
       title = "Helsinki solar irradiance, fiscal 2019 (Apr-Mar)")
```

![](visualization_files/figure-html/fiscal-wall-1.png)

On a value axis the fiscal months are labelled with their year.
`drop = FALSE` keeps the empty months of 2020.

``` r

fy <- calendar("fy04_m12")
fy_axis <- tibble(timeslice = fy@members$MONTH) |>
  mutate(m = as.integer(sub("^m", "", timeslice)),
         label = paste(month.abb[m], if_else(m >= 4L, 2019L, 2020L)),
         label = factor(label, levels = label))
hel_fy |>
  mutate(timeslice = datetime_to_timeslice(datetime, fy)) |>
  summarise(SWGDN = mean(SWGDN), .by = timeslice) |>
  left_join(fy_axis, by = "timeslice") |>
  ggplot(aes(label, SWGDN)) +
  geom_col(fill = "#1AE4B6") +
  scale_x_discrete(drop = FALSE) +
  labs(x = NULL, y = "W/m2",
       title = "Helsinki mean solar irradiance, fiscal 2019") +
  theme_calendar(axis.text.x = element_text(angle = 45, hjust = 1))
```

![](visualization_files/figure-html/fiscal-bars-1.png)

For space, geoscales draws region hierarchies and maps with
`gg_geoscale()` and `geom_geoscale()`; see its *Visualization with
ggplot2* article.
