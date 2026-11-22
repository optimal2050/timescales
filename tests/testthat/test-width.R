# =========================================================================== #
# Width: the length of one occurrence of a leaf timeslice, in hours.
#   0 < width <= share x hours of the year
# Default: the full length; one hour for a finest timeframe DAYHOUR.
# =========================================================================== #

# @covers calendar_width depth=U

.width_dayhour_ids <- c("m12_h24", "m12a_h24", "q4_h24", "s4_h24", "w52_h24",
                        "w53_h24", "wd7_h24", "wk2_h24", "fy04_m12_h24",
                        "fy04_q4_h24")

# two parts of a 365-day year: a peak of `peak_hours` and the rest
.peak_table <- function(peak_hours = 22.5, width = NULL) {
  out <- data.frame(PART = c("PEAK", "REST"),
                    share = c(peak_hours, 8760 - peak_hours) / 8760,
                    stringsAsFactors = FALSE)
  if (!is.null(width)) out$width <- width
  out
}

test_that("the default width is the full length of the timeslice", {
  m12 <- calendar("m12")
  lt <- calendar_leaftable(m12)
  expect_identical(names(lt), c("MONTH", "share", "weight", "width"))
  expect_equal(lt$width,
               24 * c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31))
  expect_equal(lt$width, lt$share * 8760)
  # a hand-built table without the column
  cal <- calendar_from_leaftable(.peak_table(), "PART", name = "peak")
  expect_equal(calendar_leaftable(cal)$width, c(22.5, 8737.5))
  expect_equal(calendar_width(cal)$occurrences, c(1, 1))
  # a real hour is one hour wide, a dated day 24
  expect_equal(unique(calendar_leaftable(calendar("d365_h24"))$width), 1)
  expect_equal(unique(calendar_leaftable(calendar("d365"))$width), 24)
})

test_that("the default uses the hours of the calendar's own year", {
  hours <- c(d360_h24 = 8640, d364_h24 = 8736, d365_h24 = 8760,
             d366_h24 = 8784, m12_md360_h24 = 8640, m12_md366_h24 = 8784,
             w52_h168 = 8736)
  for (id in names(hours)) {
    cal <- calendar(id)
    lt <- calendar_leaftable(cal)
    expect_identical(
      .year_hours(lt, calendar_timeframes(cal)), hours[[id]], label = id)
    expect_equal(lt$width, rep(1, nrow(lt)), tolerance = 1e-12, label = id)
  }
  for (id in c("d360", "d366", "m12_md366")) {
    expect_equal(unique(calendar_leaftable(calendar(id))$width), 24,
                 label = id)
  }
  # no layer of dated days or hours: a 365-day year
  expect_identical(.year_hours(calendar_leaftable(calendar("s4_h24")),
                               c("SEASON", "DAYHOUR")), 8760)
})

test_that("the hours of an average day are one hour wide by default", {
  cal <- calendar("s4_h24")
  lt <- calendar_leaftable(cal)
  expect_identical(lt$width, rep(1, 96))
  expect_equal(lt$share[1] * 8760, 90)
  w <- calendar_width(cal)
  expect_identical(names(w), c("DAYHOUR", "width", "occurrences"))
  expect_identical(w$DAYHOUR, calendar_timeslices(cal))
  expect_equal(w$occurrences, rep(c(90, 92, 92, 91), each = 24))
  # built from tokens and from a table alike
  expect_identical(calendar_leaftable(calendar_build("q4", "h24"))$width,
                   rep(1, 96))
  bare <- data.frame(SEASON = rep(c("WIN", "SUM"), each = 2),
                     DAYHOUR = rep(c("h00", "h12"), 2), share = 0.25)
  expect_identical(
    calendar_leaftable(calendar_from_leaftable(bare, c("SEASON",
                                                       "DAYHOUR")))$width,
    rep(1, 4))
  # never wider than the hours the timeslice stands for
  tiny <- calendar("m12_h24", year_fraction = 1e-3)
  tl <- calendar_leaftable(tiny)
  expect_equal(tl$width, tl$share * 8760)
  expect_true(all(tl$width < 1))
})

test_that("a declared fractional width is kept", {
  cal <- calendar_from_leaftable(.peak_table(width = c(0.25, 8737.5)),
                                 "PART", name = "peak")
  lt <- calendar_leaftable(cal)
  expect_identical(lt$width, c(0.25, 8737.5))
  expect_setequal(names(lt), c("PART", "share", "weight", "width"))
  expect_equal(calendar_width(cal)$occurrences, c(90, 1))
  # the weight does not depend on the width
  expect_identical(lt$weight,
                   calendar_leaftable(calendar_from_leaftable(
                     .peak_table(), "PART", name = "peak"))$weight)
  # a width at the upper bound, within the tolerance
  expect_no_error(calendar_from_leaftable(
    .peak_table(width = c(22.5 * (1 + 1e-10), 8737.5)), "PART"))
})

test_that("a width outside (0, share x year hours] is an error", {
  expect_error(
    calendar_from_leaftable(.peak_table(width = c(0, 8737.5)), "PART"),
    "width` must be > 0 hours.*PEAK")
  expect_error(
    calendar_from_leaftable(.peak_table(width = c(0.25, -1)), "PART"),
    "width` must be > 0 hours.*REST")
  expect_error(
    calendar_from_leaftable(.peak_table(width = c(22.6, 8737.5)), "PART"),
    "must not exceed the hours a timeslice stands for.*PEAK")
  expect_error(
    calendar_from_leaftable(.peak_table(width = c(0.25, 8760)), "PART"),
    "must not exceed.*8760 hours of the year.*REST")
  expect_error(
    calendar_from_leaftable(.peak_table(width = c(NA, 1)), "PART"),
    "width` must be finite numeric")
  expect_error(
    calendar_from_leaftable(.peak_table(width = c("a", "b")), "PART"),
    "width` must be finite numeric")
  # the class itself refuses, and nothing is normalised on the way
  cal <- calendar("s4_h24")
  lt <- calendar_leaftable(cal)
  lt$width[lt$DAYHOUR == "WIN_h07"] <- 91
  expect_error(
    Calendar(leaftable = lt, timeframes = S7::prop(cal, "timeframes"),
             members = S7::prop(cal, "members"), meta = S7::prop(cal, "meta")),
    "WIN_h07")
  # `width` is a column, not a timeframe
  expect_error(
    calendar_from_leaftable(data.frame(width = c("a", "b"), share = 0.5),
                            "width"),
    "reserved names")
})

test_that("a subset keeps the width of the rows it keeps", {
  cal <- calendar_from_leaftable(
    data.frame(PART = c("PEAK", "SHOULDER", "REST"),
               share = c(22.5, 365, 8372.5) / 8760,
               width = c(0.25, 1, 8372.5)),
    "PART", name = "parts")
  sub <- filter_calendar(cal, "PART", c("PEAK", "REST"))
  expect_identical(calendar_leaftable(sub)$width, c(0.25, 8372.5))
  expect_identical(calendar_leaftable(cal["PART", "SHOULDER"])$width, 1)
  expect_equal(calendar_width(sub)$occurrences, c(90, 1))
  # shipped designs: average-day hours and dated hours
  win <- filter_calendar(calendar("s4_h24"), "SEASON", "WIN")
  expect_identical(calendar_leaftable(win)$width, rep(1, 24))
  expect_equal(calendar_width(win)$occurrences, rep(90, 24))
  days <- filter_calendar(calendar("d366_h24"), "YDAY", c("d015", "d196"))
  expect_equal(calendar_leaftable(days)$width, rep(1, 48),
               tolerance = 1e-12)
  expect_equal(calendar_width(days)$occurrences, rep(1, 48))
  # the weight of a subset is the one of its rows, whatever the width
  expect_identical(calendar_leaftable(sub)$weight,
                   calendar_leaftable(cal)$weight[c(1, 3)])
  # the shared engine's subset keeps it as well
  eng <- nestedscales::filter_scale(cal, "PART", c("PEAK", "REST"))
  expect_identical(nestedscales::scale_leaftable(eng)$width,
                   c(0.25, 8372.5))
})

test_that("a coarser calendar has the default width of its timeslices", {
  cal <- calendar("s4_h24")
  s4 <- prune_calendar(cal, "SEASON")
  expect_equal(calendar_leaftable(s4)$width, 24 * c(90, 92, 92, 91))
  expect_equal(calendar_leaftable(prune_calendar(cal, "ANNUAL"))$width, 8760)
  expect_equal(
    unique(calendar_leaftable(prune_calendar(calendar("d366_h24"),
                                             "YDAY"))$width), 24)
  eng <- nestedscales::prune_scale(cal, "SEASON")
  expect_no_error(S7::validate(eng))
  expect_equal(nestedscales::scale_leaftable(eng)$width,
               24 * c(90, 92, 92, 91))
})

test_that("upgrade_calendar() gives a stored calendar its width", {
  # a calendar of the current layout saved before the column existed
  cal <- calendar("d365")
  lt <- calendar_leaftable(cal)
  lt$width <- NULL
  stored <- S7::set_props(cal, leaftable = lt, .check = FALSE)
  expect_false("width" %in% names(attr(stored, "leaftable", exact = TRUE)))
  expect_error(S7::validate(stored), "missing columns: width")
  up <- upgrade_calendar(stored)
  expect_no_error(S7::validate(up))
  expect_identical(up, cal)
  expect_identical(upgrade_calendar(up), up)
  # the functions of the package convert on entry
  expect_identical(calendar_leaftable(stored), calendar_leaftable(cal))
  expect_equal(calendar_width(stored)$width, rep(24, 365))
  # the stored fixtures: average-day hours get one hour, dated ones their length
  expect_identical(
    calendar_leaftable(upgrade_calendar(fx_hour_form("s4_h24")))$width,
    rep(1, 96))
  for (nm in c("m12_h24", "m12_md365", "sampled")) {
    old <- fx_old_form(nm)
    expect_false("width" %in% names(attr(old, "leaftable", exact = TRUE)),
                 label = nm)
    ult <- calendar_leaftable(upgrade_calendar(old))
    expect_equal(ult$width,
                 rep(if (nm == "m12_md365") 24 else 1, nrow(ult)),
                 tolerance = 1e-12, label = nm)
  }
})

test_that("a definition file carries the width", {
  skip_if_not_installed("jsonlite")
  cal <- calendar_from_leaftable(.peak_table(width = c(0.25, 8737.5)),
                                 "PART", name = "peak")
  f <- withr::local_tempfile(fileext = ".json")
  nestedscales::write_scale(cal, f)
  back <- nestedscales::read_scale(f)
  expect_true(S7::S7_inherits(back, Calendar))
  expect_identical(calendar_leaftable(back)$width, c(0.25, 8737.5))
  expect_equal(calendar_leaftable(back), calendar_leaftable(cal))
  # a catalog calendar, with separate tables
  s4 <- calendar("s4_h24")
  d <- withr::local_tempdir()
  nestedscales::write_scale(s4, file.path(d, "s4.scale"), tables = "csv")
  back <- nestedscales::read_scale(file.path(d, "s4.scale"))
  expect_equal(calendar_leaftable(back), calendar_leaftable(s4))
  expect_identical(calendar_leaftable(back)$width, rep(1, 96))
  # a definition written without the column reads back with the default
  lt <- calendar_leaftable(s4)
  lt$width <- NULL
  bare <- S7::set_props(s4, leaftable = lt, .check = FALSE)
  f2 <- withr::local_tempfile(fileext = ".json")
  nestedscales::write_scale(bare, f2)
  expect_equal(calendar_leaftable(nestedscales::read_scale(f2)),
               calendar_leaftable(s4))
})

test_that("the catalog: DAYHOUR is one hour wide, the rest full length", {
  for (id in calendar_catalog()$id) {
    cal <- calendar(id)
    lt <- calendar_leaftable(cal)
    tfs <- calendar_timeframes(cal)
    full <- lt$share * .year_hours(lt, tfs)
    if (id %in% .width_dayhour_ids) {
      expect_identical(tfs[length(tfs)], "DAYHOUR", label = id)
      expect_identical(lt$width, rep(1, nrow(lt)), label = id)
      expect_true(all(full > 1), label = id)
    } else {
      expect_false("DAYHOUR" %in% tfs, label = id)
      expect_identical(lt$width, full, label = id)
      expect_equal(calendar_width(cal)$occurrences, rep(1, nrow(lt)),
                   label = id)
    }
    # the shipped dataset is the catalog
    expect_identical(calendar_leaftable(calendars[[id]]), lt, label = id)
  }
})

test_that("conversions between datetimes and timeslices do not read width", {
  cal <- calendar("s4_h24")
  lt <- calendar_leaftable(cal)
  lt$width <- 0.5
  half <- Calendar(leaftable = lt, timeframes = S7::prop(cal, "timeframes"),
                   members = S7::prop(cal, "members"),
                   meta = S7::prop(cal, "meta"))
  expect_identical(calendar_id(half), calendar_id(cal))
  dtm <- as.POSIXct(c("2021-01-15 07:00:00", "2021-07-15 18:00:00"),
                    tz = "UTC")
  expect_identical(dtm2tsl(dtm, half), dtm2tsl(dtm, cal))
  x <- data.frame(timeslice = calendar_timeslices(cal), v = seq_len(96))
  s4 <- calendar("s4")
  expect_identical(
    recast_calendar(x, half, s4, year = 2021, rule = "weighted_mean"),
    recast_calendar(x, cal, s4, year = 2021, rule = "weighted_mean"))
  expect_identical(recast_to_datetime(x, half, year = 2021, rule = "copy"),
                   recast_to_datetime(x, cal, year = 2021, rule = "copy"))
  expect_identical(calendar_share(half, "SEASON"),
                   calendar_share(cal, "SEASON"))
  expect_identical(calendar_coverage(half), calendar_coverage(cal))
  expect_identical(
    names(join_calendar(x, half, key = "timeslice", meta = TRUE)),
    names(join_calendar(x, cal, key = "timeslice", meta = TRUE)))
})
