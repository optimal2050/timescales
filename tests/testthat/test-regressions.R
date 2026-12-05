# =========================================================================== #
# Regression pins migrated from dev/review-core-plan.md "Reproductions"
# (the 0.1.0 defects the conversion core was rewritten to fix), updated to
# the 0.5.0 API. The sum-inflation reproduction (#3) already lives in
# test-recast.R ("sum conserves totals -- the 0.1.0 defect").
# =========================================================================== #

test_that("every catalog calendar converts a covered datetime (no silent NA)", {
  # 0.1.0: m12a and h168 labels diverged from the formatter, so those
  # calendars silently converted NOTHING. The fix made the conversion
  # vocabulary-aware; this sweeps the whole catalog against it.
  d <- lubridate::ymd_h("2021-03-15 14", tz = "UTC")   # covered by all designs
  for (id in names(calendars)) {
    expect_false(is.na(datetime_to_timeslice(d, calendars[[id]])),
                 label = sprintf("calendar %s converts 2021-03-15", id))
  }
})

test_that("m12a converts datetimes (the silent-NA calendar defect)", {
  d <- lubridate::ymd_h("2021-03-15 14", tz = "UTC")
  expect_false(is.na(datetime_to_timeslice(d, calendar_build("m12a"))))
  expect_equal(datetime_to_timeslice(d, calendar_build("m12")), "m03")
})

test_that("weighted_mean reads the shares (the weighted_mean == mean defect)", {
  m <- .month_cal()
  q <- .quarter_cal()
  xm <- data.frame(timeslice = sprintf("m%02d", 1:12),
                   load = seq(100, 210, length.out = 12))
  wm <- recast_calendar(xm, m, q, year = 2021, rule = "weighted_mean",
                        by = "month")
  mn <- recast_calendar(xm, m, q, year = 2021, rule = "mean", by = "month")
  expect_false(identical(wm$load, mn$load))
})

test_that("d360/d364/d365 tokens expand to their full day count", {
  # 0.1.0: d360/d364 had no slot for the tail ydays
  expect_length(get_calendar_token("d360")$expand()$label, 360)
  expect_length(get_calendar_token("d364")$expand()$label, 364)
  expect_length(get_calendar_token("d365")$expand()$label, 365)
})

test_that("the energyRt bridge contract holds end to end", {
  skip_if_not_installed("energyRt")
  skip_if_not_installed("data.table")
  # an energyRt whose timetable has no `width` and no units reads `share` as
  # the part of the year of a timeslice and cannot take this hand-over
  skip_if_not(
    "units" %in% names(formals(energyRt::newCalendar)) &&
      methods::.hasSlot(energyRt::newCalendar(), "units"),
    "the installed energyRt predates share / width / weight timetables")
  cal <- calendar_build("q4", "h24", name = "q4_h24")
  lt <- calendar_leaftable(cal)
  tfs <- calendar_timeframes(cal)
  meta <- S7::prop(cal, "meta")
  # energyRt reads chronology from row order: coarsest-major, member order,
  # as its calendar import does
  ord <- do.call(order, lapply(tfs, function(tf) {
    match(as.character(lt[[tf]]), calendar_timeslices(cal, tf))
  }))
  lt <- lt[ord, , drop = FALSE]
  # the timetable energyRt takes: one bare label per timeframe and row, the
  # leaf names in `timeslice`, and the lengths as the leaftable states them:
  # `share` one unit of the timeframe (one hour for HOUR), `width` the length
  # in units, `weight` the repetitions
  lv <- fx_bare_leaftable(cal)[ord, , drop = FALSE]
  lv$ANNUAL <- "ANNUAL"
  tt <- data.table::as.data.table(
    lv[, c("ANNUAL", tfs, "timeslice", "share", "width", "weight")])
  # energyRt's `year_fraction` is the part of the year the rows enumerate,
  # share x width; the repetitions are in `weight`
  ec <- energyRt::newCalendar(name = "q4_h24", timetable = tt,
                              year_fraction = sum(lt$share * lt$width),
                              tokens = meta$tokens, units = as.list(meta$units))
  expect_identical(nrow(ec@timeslice_share), 101L)   # 1 + 4 + 96
  held <- as.data.frame(ec@timetable)
  expect_identical(as.character(held$HOUR), calendar_timeslices(cal)[ord])
  expect_equal(held$share, lt$share)
  expect_equal(held$width, lt$width)
  expect_equal(held$weight, lt$weight)
  expect_equal(sum(held$share * held$width * held$weight), 1)
  expect_equal(unlist(ec@units), meta$units)
  expect_equal(unlist(ec@tokens), meta$tokens)

  # the way back: the timetable energyRt holds, in the call its bridge makes,
  # is the calendar that was handed over
  back <- calendar_from_leaftable(
    held[, c(tfs, "share", "width", "weight")], timeframes = tfs,
    name = ec@name, layout = "nested",
    year_fraction = sum(held$share * held$width * held$weight),
    tokens = unlist(ec@tokens), units = unlist(ec@units))
  expect_identical(calendar_id(back), calendar_id(cal))
  expect_equal(calendar_leaftable(back), calendar_leaftable(cal),
               ignore_attr = TRUE)
  expect_equal(S7::prop(back, "meta")$units, meta$units)
  expect_equal(S7::prop(back, "meta")$year_fraction, 1)

  # a share that is the part of the year of an hourly timeslice, the earlier
  # form of the hand-over, is refused by energyRt
  old <- data.table::as.data.table(
    cbind(lv[, c("ANNUAL", tfs, "timeslice")], share = lt$total))
  expect_error(energyRt::newCalendar(name = "q4_h24", timetable = old),
               "counted in units of 1 hour")
})
