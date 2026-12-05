# =========================================================================== #
# Grids in a time zone other than UTC: day-of-year calendars are labelled by
# the local calendar date (leap-day drop, fiscal anchor, day counter).
# =========================================================================== #

.tz_zones <- c("Europe/Berlin", "America/New_York", "Asia/Kolkata",
               "Pacific/Auckland")

# Day of the model year from the local date written out as text, with the
# leap day dropped: a reference that never touches a POSIXct date conversion.
.tz_ref_day <- function(dtm, tz, first_month = 1L) {
  d <- as.Date(format(dtm, "%Y-%m-%d", tz = tz))
  y <- as.integer(format(d, "%Y"))
  m <- as.integer(format(d, "%m"))
  ay <- ifelse(m >= first_month, y, y - 1L)
  anchor <- as.Date(sprintf("%04d-%02d-01", ay, first_month))
  fy <- ifelse(first_month <= 2L, ay, ay + 1L)
  leap <- (fy %% 4L == 0L & fy %% 100L != 0L) | fy %% 400L == 0L
  f29 <- as.Date(ifelse(leap, sprintf("%04d-02-29", fy), NA_character_))
  n <- as.integer(d - anchor) + 1L - as.integer(!is.na(f29) & f29 < d)
  n[!is.na(f29) & d == f29] <- NA_integer_
  n
}

test_that("day-of-year calendars follow the local date in every zone", {
  designs <- list(
    list(id = "d365", first = 1L, years = 2020:2021),
    list(id = "d365_h24", first = 1L, years = 2020:2021),
    list(id = "d365_hp3", first = 1L, years = 2020:2021),
    list(id = "fy04_d365", first = 4L, years = 2019:2021),
    list(id = "fy04_d365_h24", first = 4L, years = 2019:2021)
  )
  for (dsg in designs) {
    cal <- calendar(dsg$id)
    for (tz in .tz_zones) {
      for (y in dsg$years) {
        lab <- paste(dsg$id, tz, y)
        g <- expand_calendar(cal, y, tz = tz)
        n <- .tz_ref_day(g$datetime, tz, dsg$first)
        day <- ifelse(is.na(n), NA_character_, sprintf("d%03d", n))
        expect_identical(sub("_.*$", "", g$timeslice), day, label = lab)
        if (grepl("_h24$", dsg$id)) {
          hour <- paste0("h", format(g$datetime, "%H", tz = tz))
          expect_identical(sub("^.*_", "", g$timeslice[!is.na(n)]),
                           hour[!is.na(n)], label = lab)
        }
      }
    }
  }
})

test_that("the local first hour of the year is the first timeslice", {
  g <- expand_calendar(calendar("d365_h24"), 2021, tz = "Europe/Berlin")
  expect_identical(g$timeslice[1], "d001_h00")
  expect_identical(g$timeslice[nrow(g)], "d365_h23")
  expect_false(anyNA(g$timeslice))
})

test_that("the leap day is dropped on its local date", {
  for (tz in .tz_zones) {
    g <- expand_calendar(calendar("d365_h24"), 2020, tz = tz)
    gone <- is.na(g$timeslice)
    expect_identical(sum(gone), 24L, label = tz)
    expect_identical(unique(format(g$datetime[gone], "%m-%d", tz = tz)),
                     "02-29", label = tz)
    after <- as.POSIXct("2020-03-01 00:00:00", tz = tz)
    expect_identical(g$timeslice[g$datetime == after], "d060_h00", label = tz)
  }
})

test_that("the fiscal anchor is the local 1 April", {
  fy <- calendar("fy04_d365")
  for (tz in .tz_zones) {
    dtm <- as.POSIXct(c("2021-03-31 23:00:00", "2021-04-01 00:00:00"), tz = tz)
    expect_identical(datetime_to_timeslice(dtm, fy), c("d365", "d001"),
                     label = tz)
  }
  g <- expand_calendar(calendar("fy04_d365_h24"), 2021, tz = "Europe/Berlin")
  expect_identical(g$timeslice[1], "d001_h00")
  expect_false(anyNA(g$timeslice))
})

test_that("datetime_to_timeslice() agrees with as_timeframe() on the day", {
  dtm <- as.POSIXct(c("2021-01-01 00:00:00", "2021-06-30 23:30:00",
                      "2021-12-31 23:00:00"), tz = "Europe/Berlin")
  expect_identical(datetime_to_timeslice(dtm, calendar("d365")),
                   sprintf("d%03d", as.integer(as_timeframe(dtm, "YDAY"))))
})

test_that("the grid route keeps every local hour of a day-of-year calendar", {
  tz <- "Europe/Berlin"
  cal <- calendar("d365_h24")
  dtm <- seq(as.POSIXct("2021-01-01 00:00:00", tz = tz),
             as.POSIXct("2021-12-31 23:00:00", tz = tz), by = "hour")
  x <- data.frame(datetime = dtm, v = 1)

  up <- recast_from_datetime(x, calendar("d365"), year = 2021, rule = "sum",
                             by = "hour", tz = tz)
  expect_identical(nrow(up), 365L)
  expect_equal(sum(up$v), 8760)
  # 23 hours on the day the clocks go forward, 25 on the day they go back
  expect_equal(up$v[up$timeslice == "d001"], 24)
  expect_equal(up$v[up$timeslice == "d087"], 23)
  expect_equal(up$v[up$timeslice == "d304"], 25)

  j <- join_calendar(x, cal, tz = tz)
  expect_identical(j$d365_h24[1], "d001_h00")
  expect_false(anyNA(j$d365_h24))

  expect_identical(tsl2dtm("d001_h00", cal, 2021, tz = tz), dtm[1])

  down <- recast_to_datetime(
    data.frame(timeslice = calendar_timeslices(cal), v = 1), cal,
    year = 2021, rule = "mean", tz = tz)
  expect_identical(nrow(down), 8760L)

  mp <- calendar_map_between(cal, calendar("m12"), 2021, tz = tz)
  expect_identical(sum(mp$n_overlap), 8760L)
  expect_identical(mp$m12[mp$d365_h24 == "d001_h00"], "m01")
})

test_that("calendar_weekdays() dates a calendar with a UTC offset locally", {
  for (off in c(330L, -300L)) {
    wd <- calendar_weekdays(calendar("d365", utc_offset_minutes = off), 2021)
    expect_identical(wd$date[1], as.Date("2021-01-01"),
                     label = paste("offset", off))
    expect_identical(wd$date[365], as.Date("2021-12-31"),
                     label = paste("offset", off))
  }
})

# --------------------------------------------------------------------------- #
# calendar_map_between(): the cache and the row order
# --------------------------------------------------------------------------- #

test_that("the map cache tells calendars of one name apart", {
  clear_calendar_maps()
  m12 <- calendar("m12")
  base <- calendar_map_between(calendar("d365_h24"), m12, 2021)

  shifted <- calendar("d365_h24", utc_offset_minutes = 600L)
  got <- calendar_map_between(shifted, m12, 2021)
  expect_false(identical(got, base))
  clear_calendar_maps()
  expect_identical(calendar_map_between(shifted, m12, 2021), got)

  fiscal <- calendar("d365_h24", year_start = list(month = 4L, day = 1L))
  got <- calendar_map_between(fiscal, m12, 2021)
  expect_false(identical(got, base))
  clear_calendar_maps()
  expect_identical(calendar_map_between(fiscal, m12, 2021), got)

  # the same on the target side
  d365 <- calendar("d365")
  base_t <- calendar_map_between(m12, d365, 2021)
  shifted_t <- calendar("d365", year_start = list(month = 4L, day = 1L))
  expect_false(identical(calendar_map_between(m12, shifted_t, 2021), base_t))
})

test_that("the map cache tells structures and alignments of one name apart", {
  clear_calendar_maps()
  d365 <- calendar("d365")
  m12 <- calendar("m12")
  full <- calendar_map_between(d365, m12, 2021)
  expect_false(anyNA(full$m12))

  part <- filter_calendar(m12, "MONTH", c("m01", "m02"))
  meta <- S7::prop(part, "meta")
  meta$name <- "m12"
  S7::prop(part, "meta") <- meta
  got <- calendar_map_between(d365, part, 2021)
  expect_true(anyNA(got$m12))
  expect_setequal(stats::na.omit(got$m12), c("m01", "m02"))

  d360 <- calendar("d360")
  drop <- calendar_map_between(m12, d360, 2021)
  meta <- S7::prop(d360, "meta")
  meta$alignment <- list(YDAY = "repeat_last")
  last <- d360
  S7::prop(last, "meta") <- meta
  keep <- calendar_map_between(m12, last, 2021)
  expect_true(anyNA(drop$d360))
  expect_false(anyNA(keep$d360))
})

test_that("map rows are sorted by year, source and target label", {
  mp <- calendar_map_between(calendar("s4"), calendar("fy04_q4"), 2020:2021)
  expect_identical(unique(mp$s4[mp$year == 2020]),
                   c("FAL", "SPR", "SUM", "WIN"))
  expect_identical(
    order(mp$year, mp$s4, mp$fy04_q4, method = "radix"), seq_len(nrow(mp)))
  # an uncovered stretch is the last row of its source timeslice
  na <- calendar_map_between(calendar("m12"), calendar("d360"), 2021)
  expect_identical(which(is.na(na$d360)), nrow(na))
  expect_identical(na$m12[nrow(na)], "m12")
})

# --------------------------------------------------------------------------- #
# tables without a datetime
# --------------------------------------------------------------------------- #

test_that("a zero-row table recasts and joins to zero rows", {
  x <- data.frame(datetime = as.POSIXct(character(0), tz = "UTC"),
                  v = numeric(0), id = character(0))
  one <- data.frame(datetime = as.POSIXct("2021-03-05", tz = "UTC"),
                    v = 1, id = "a")
  m12 <- calendar("m12")

  up <- expect_no_warning(recast_from_datetime(x, m12, rule = "sum"))
  ref <- recast_from_datetime(one, m12, rule = "sum")
  expect_identical(nrow(up), 0L)
  expect_identical(names(up), names(ref))
  expect_identical(vapply(up, typeof, ""), vapply(ref, typeof, ""))

  j <- expect_no_warning(
    join_calendar(x, m12, timeframes = TRUE, tokens = TRUE, meta = TRUE))
  ref <- join_calendar(one, m12, timeframes = TRUE, tokens = TRUE, meta = TRUE)
  expect_identical(nrow(j), 0L)
  expect_identical(names(j), names(ref))
  expect_identical(lapply(j, class), lapply(ref, class))

  expect_identical(nrow(recast_from_datetime(tibble::as_tibble(x), m12,
                                             rule = "sum")), 0L)
})

test_that("missing datetimes take no part in the span of years", {
  m12 <- calendar("m12")
  x <- data.frame(datetime = as.POSIXct(c("2021-03-05", NA), tz = "UTC"),
                  v = c(1, 2))
  expect_warning(up <- recast_from_datetime(x, m12, rule = "sum"),
                 "1 row\\(s\\) of `data` fall on datetimes")
  expect_identical(up$timeslice, "m03")
  expect_identical(join_calendar(x, m12)$m12, c("m03", NA))

  x$datetime[1] <- NA
  expect_warning(up <- recast_from_datetime(x, m12, rule = "sum"),
                 "2 row\\(s\\) of `data` fall on datetimes")
  expect_identical(nrow(up), 0L)
  expect_identical(join_calendar(x, m12)$m12, c(NA_character_, NA_character_))
})

# --------------------------------------------------------------------------- #
# messages name the argument the caller passed
# --------------------------------------------------------------------------- #

test_that("navigation messages name `target` and `x`", {
  cal <- calendar("m12_h24")
  for (f in list(calendar_children, calendar_parents, calendar_descendants,
                 calendar_ancestors)) {
    tf <- if (identical(f, calendar_children) ||
              identical(f, calendar_descendants)) "MONTH" else "HOUR"
    expect_error(f(cal, tf, target = "XX"), "^`target` must be")
  }
  expect_error(calendar_children(1, "MONTH"), "^`x` must be a Calendar")
  expect_error(calendar_timeslices("m12"), "^`x` must be a Calendar")
  expect_error(calendar_weekdays(1, 2021), "^`x` must be a Calendar")
})

test_that("recast and join messages name `data`", {
  m12 <- calendar("m12")
  x <- data.frame(timeslice = c(calendar_timeslices(m12), "zz"), v = 1)
  expect_warning(recast_calendar(x, m12, calendar("q4"), 2021, rule = "sum"),
                 "code\\(s\\) in `data\\$timeslice` are not timeslices")
  expect_warning(recast_to_datetime(x, m12, year = 2021, rule = "sum",
                                    by = "month"),
                 "code\\(s\\) in `data\\$timeslice` are not timeslices")
  expect_warning(join_calendar(x, m12),
                 "code\\(s\\) in `data\\$timeslice` are not timeslices")
  chr <- data.frame(timeslice = calendar_timeslices(m12), v = "a")
  expect_error(recast_calendar(chr, m12, calendar("q4"), 2021, rule = "sum"),
               "no numeric value columns found in `data`")
  expect_error(recast_calendar(x[1:12, ], m12, calendar("q4"), 2021,
                               rule = "sum", values = "w"),
               "value column\\(s\\) not in `data`")
  x$.ts_to <- 1
  expect_error(recast_calendar(x, m12, calendar("q4"), 2021, rule = "sum"),
               "`data` uses reserved column name")
})
