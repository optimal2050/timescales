# =========================================================================== #
# HOUR: a timeslice one hour long, in a calendar of dated hours and in one of
# average days alike. The days an hour of an average day stands for are its
# weight.
# =========================================================================== #

# @covers calendar_build depth=U
# @covers calendar_catalog depth=U

.avg_hour_ids <- c("m12_h24", "m12a_h24", "q4_h24", "s4_h24", "w52_h24",
                   "w53_h24", "wd7_h24", "wk2_h24", "fy04_m12_h24",
                   "fy04_q4_h24")
.dated_hour_ids <- c("d360_h24", "d364_h24", "d365_h24", "d366_h24",
                     "m12_md360_h24", "m12_md365_h24", "m12_md366_h24",
                     "fy04_d365_h24")
# HOUR timeslices that are blocks several hours wide
.block_hour_ids <- c("hp3", "d365_hp3", "m12a_hp3", "s4_hp3", "q4_hp3")

test_that("every hourly design of the catalog holds HOUR", {
  ids <- calendar_catalog()$id
  tfs <- lapply(stats::setNames(ids, ids),
                function(id) calendar_timeframes(calendar(id)))
  has <- function(tf) ids[vapply(tfs, function(v) tf %in% v, logical(1))]
  expect_setequal(has("HOUR"), c(.avg_hour_ids, .dated_hour_ids,
                                 .block_hour_ids))
  expect_length(has("HOURTYPE"), 0L)
  expect_false("HOURTYPE" %in% CORE_TIMEFRAMES)
  expect_length(has("DAYHOUR"), 0L)
  expect_false("DAYHOUR" %in% CORE_TIMEFRAMES)
  # the hour of the week is its own timeframe
  expect_identical(tfs$w52_h168, c("WEEK", "WHOUR"))
  expect_identical(tfs$w53_h168, c("WEEK", "WHOUR"))
  # the catalog table agrees with the built calendars
  cat_df <- calendar_catalog()
  expect_identical(cat_df$timeframes,
                   unname(vapply(tfs, paste, character(1), collapse = "/")))
})

test_that("every HOUR of the catalog is one hour of its year", {
  for (id in c(.avg_hour_ids, .dated_hour_ids)) {
    cal <- calendar(id)
    lt <- calendar_leaftable(cal)
    tfs <- calendar_timeframes(cal)
    expect_identical(tfs[length(tfs)], "HOUR", label = id)
    expect_identical(S7::prop(cal, "meta")$units, c(HOUR = 1), label = id)
    expect_identical(unname(S7::prop(cal, "meta")$tokens["HOUR"]), "h24",
                     label = id)
    # one hour of a year of 360 to 366 days, the same for every row
    yh <- 1 / lt$share[1]
    expect_true(round(yh / 24) %in% 360:366, label = id)
    expect_equal(yh, 24 * round(yh / 24), tolerance = 1e-12, label = id)
    expect_equal(lt$share, rep(lt$share[1], nrow(lt)), tolerance = 1e-14,
                 label = id)
    expect_identical(lt$width, rep(1, nrow(lt)), label = id)
    expect_equal(calendar_width(cal)$unit_hours, rep(1, nrow(lt)),
                 label = id)
    if (id %in% .dated_hour_ids) {
      # a dated hour is there once, and the rows are the hours of the year
      expect_identical(lt$weight, rep(1, nrow(lt)), label = id)
      expect_equal(nrow(lt), yh, label = id)
    } else {
      # an hour of an average day repeats on the days it stands for
      expect_true(all(lt$weight > 1), label = id)
      expect_identical(.year_hours(lt, tfs, c(HOUR = 1)), 8760, label = id)
    }
    expect_equal(sum(lt$total), 1, tolerance = 1e-12, label = id)
    expect_equal(S7::prop(cal, "meta")$year_fraction, 1, label = id)
  }
  expect_equal(range(calendar_leaftable(calendar("m12_h24"))$weight),
               c(28, 31))
  expect_equal(unique(calendar_leaftable(calendar("s4_h24"))$weight),
               c(90, 92, 91))
  expect_equal(unique(calendar_leaftable(calendar("w52_h24"))$weight),
               365 / 52)
  expect_equal(unique(calendar_leaftable(calendar("wd7_h24"))$weight),
               365 / 7)
  expect_equal(unique(calendar_leaftable(calendar("wk2_h24"))$weight),
               365 * c(5, 2) / 7)
})

test_that("the shipped calendars hold the same timeframes as the catalog", {
  for (id in names(calendars)) {
    expect_identical(S7::prop(calendars[[id]], "timeframes"),
                     calendar_timeframes(calendar(id)), label = id)
    expect_identical(S7::prop(calendars[[id]], "meta")$tokens,
                     S7::prop(calendar(id), "meta")$tokens, label = id)
  }
})

test_that("an hourly token gives HOUR whatever the tokens before it", {
  h <- calendar_build("h24")
  expect_identical(calendar_timeframes(h), "HOUR")
  expect_equal(calendar_leaftable(h)$weight, rep(365, 24))
  expect_identical(calendar_timeframes(calendar_build("d365", "h24")),
                   c("YDAY", "HOUR"))
  # a fraction of the year: the hour stays an hour, the weight takes it
  half <- calendar_build("d365", "h24", year_fraction = 0.5)
  hl <- calendar_leaftable(half)
  expect_equal(unique(hl$share), 1 / 8760)
  expect_identical(unique(hl$weight), 0.5)
  expect_equal(sum(hl$total), 0.5)
  # a YDAY token that does not enumerate dated days
  register_calendar_token("d4part", "YDAY", function() {
    data.frame(label = sprintf("p%d", 1:4), share = c(90, 91, 92, 92) / 365)
  })
  on.exit(rm("d4part", envir = .TOKEN_REGISTRY), add = TRUE)
  p <- calendar_build("d4part", "h24")
  expect_identical(calendar_timeframes(p), c("YDAY", "HOUR"))
  expect_equal(unique(calendar_leaftable(p)$weight), c(90, 91, 92))
  expect_error(calendar_build("h24", "h24"), "Duplicate timeframes")
  expect_identical(get_calendar_token("h24")$timeframe, "HOUR")
  expect_identical(get_calendar_token("h24")$unit, 1)
})

test_that("a hand-built HOUR is one hour long", {
  # the days put into the share are not an hour
  bare <- data.frame(SEASON = rep(c("WIN", "SUM"), each = 2),
                     HOUR = rep(c("h00", "h12"), 2), share = 0.25)
  expect_error(calendar_from_leaftable(bare, c("SEASON", "HOUR")),
               "must be one unit of it: 1 hour.*WIN_h00")
  # one hour each, with the times it repeats as the weight
  bare$share <- 1 / 8760
  bare$weight <- 2190
  ok <- calendar_from_leaftable(bare, c("SEASON", "HOUR"))
  expect_equal(calendar_leaftable(ok)$total, rep(0.25, 4))
  expect_identical(calendar_width(ok)$unit_hours, rep(1, 4))
  # under another name the timeslice is its own unit
  names(bare)[2] <- "PART"
  bare$share <- 0.25
  bare$weight <- NULL
  expect_no_error(calendar_from_leaftable(bare, c("SEASON", "PART")))
  # the hours of a year, and a subset of them
  full <- fx_bare_leaftable(calendar("d365_h24"))
  expect_no_error(calendar_from_leaftable(full, c("YDAY", "HOUR")))
  two <- full[full$YDAY %in% c("d015", "d196"), ]
  expect_no_error(calendar_from_leaftable(two, c("YDAY", "HOUR"),
                                          year_fraction = 48 / 8760))
  # the same days made to cover the year: the weight says so, not the share
  two$share <- 1 / nrow(two)
  expect_error(calendar_from_leaftable(two, c("YDAY", "HOUR")),
               "must be one unit")
  two$share <- 1 / 8760
  two$weight <- 8760 / nrow(two)
  expect_no_error(calendar_from_leaftable(two, c("YDAY", "HOUR")))
  # a single hour that differs is named
  odd <- fx_bare_leaftable(calendar("s4_h24"))
  odd$share[odd$timeslice == "WIN_h07"] <- 2 / 8760
  odd$weight[odd$timeslice == "WIN_h07"] <- 45
  err <- tryCatch(calendar_from_leaftable(odd, c("SEASON", "HOUR")),
                  error = function(e) conditionMessage(e))
  expect_match(err, "timeslice\\(s\\): WIN_h07$")
  # an HOUR above a finer timeframe: its members are one hour long together
  mn <- expand.grid(MINUTE = sprintf("min%02d", 0:59),
                    HOUR = sprintf("h%02d", 0:23), stringsAsFactors = FALSE)
  mn$share <- 1 / (60 * 8760)
  mn$weight <- 365
  expect_no_error(calendar_from_leaftable(mn, c("HOUR", "MINUTE")))
  mn$share <- 2 * mn$share
  mn$weight <- 365 / 2
  expect_error(calendar_from_leaftable(mn, c("HOUR", "MINUTE")),
               "`HOUR` must each be one hour long")
})

test_that("timeslices finer than the hours take the repetition of the hour", {
  # a minute of an average day of a weekday: one minute, 52.14 times
  cal <- calendar("wd7_h24_min60")
  expect_identical(calendar_timeframes(cal), c("WDAY", "HOUR", "MINUTE"))
  lt <- calendar_leaftable(cal)
  expect_equal(lt$share, rep(1 / (60 * 8760), nrow(lt)))
  expect_identical(unique(lt$width), 1)
  expect_equal(unique(lt$weight), 365 / 7)
  expect_equal(sum(lt$total), 1)
  expect_equal(calendar_width(cal)$unit_hours, rep(1 / 60, nrow(lt)))
  # the hour above is one hour long, repeated
  hr <- calendar_leaftable(prune_calendar(cal, "HOUR"))
  expect_equal(hr$share, rep(1 / 8760, 168))
  expect_equal(hr$weight, rep(365 / 7, 168))
  # under dated hours a minute is there once
  one <- calendar_build("d365", "h24", "min60")
  ol <- calendar_leaftable(one)
  expect_equal(ol$share, rep(1 / (60 * 8760), nrow(ol)))
  expect_identical(unique(ol$weight), 1)
  # a stored calendar of the earlier arrangement is restated the same way
  old <- S7::set_props(cal, leaftable = {
    o <- lt[c("WDAY", "HOUR", "MINUTE")]
    o$share <- lt$total
    o$weight <- lt$total * 8760
    o
  }, .check = FALSE)
  expect_true(.needs_upgrade(old))
  expect_equal(calendar_leaftable(upgrade_calendar(old)), lt)
})

test_that("a subset keeps the hours and the weights of its source", {
  d <- filter_calendar(calendar("d365_h24"), "YDAY", c("d015", "d196"))
  expect_identical(calendar_timeframes(d), c("YDAY", "HOUR"))
  expect_identical(unique(calendar_leaftable(d)$weight), 1)
  m <- filter_calendar(calendar("m12_h24"), "MONTH", "m01")
  expect_identical(calendar_timeframes(m), c("MONTH", "HOUR"))
  expect_identical(unique(calendar_leaftable(m)$weight), 31)
  expect_equal(unique(calendar_leaftable(m)$share), 1 / 8760)
  expect_identical(S7::prop(m, "meta")$units, c(HOUR = 1))
  one <- calendar("m12_h24")["HOUR", "m01_h00"]
  expect_identical(calendar_timeframes(one), c("MONTH", "HOUR"))
  expect_equal(S7::prop(one, "meta")$year_fraction, 31 / 8760)
})

test_that("the hour of the day is read from HOUR", {
  m <- calendar("m12_h24")
  d <- calendar("d365_h24")
  expect_identical(tsl2hour(calendar_timeslices(m), m), rep(0:23, 12))
  expect_identical(tsl2hour(calendar_timeslices(d), d), rep(0:23, 365))
  expect_identical(as_timeframe(c("m01_h05", "m12_h23"), "HOUR", calendar = m),
                   c(5L, 23L))
  expect_identical(as_timeframe(c("d001_h05", "d365_h23"), "HOUR",
                                calendar = d), c(5L, 23L))
  expect_identical(as_timeframe("m01_h05", "HOUR", calendar = m,
                                format = "token"), "h05")
  expect_identical(as_timeframe(c(0, 13), "HOUR", format = "token"),
                   c("h00", "h13"))
  expect_identical(as_timeframe(c(0, 13), "HOUR", format = "token",
                                calendar = m), c("h00", "h13"))
  # a calendar that holds no hours: a day does not determine an hour
  expect_error(as_timeframe("d001", "HOUR", calendar = "d365"), "HOUR")
  dtm <- as.POSIXct(c("2021-03-15 14:00", "2021-12-31 23:00"), tz = "UTC")
  expect_identical(as_timeframe(dtm, "HOUR", format = "token"),
                   c("h14", "h23"))
  expect_error(as_timeframe(dtm, "DAYHOUR"), "Unsupported timeframe")
  expect_identical(hour2HOUR(c(0, 20), m), c("h00", "h20"))
  # an average-day timeslice is a function of a dated hour
  expect_identical(tsl2month("m04_h20", m), 4L)
})

test_that("datetimes match the hours of an average day", {
  dtm <- as.POSIXct(c("2021-01-15 05:00", "2021-07-04 23:00"), tz = "UTC")
  expect_identical(datetime_to_timeslice(dtm, calendar("m12_h24")),
                   c("m01_h05", "m07_h23"))
  expect_identical(datetime_to_timeslice(dtm, calendar("m12a_h24")),
                   c("JAN_h05", "JUL_h23"))
  expect_identical(datetime_to_timeslice(dtm, calendar("s4_h24")),
                   c("WIN_h05", "SUM_h23"))
  expect_identical(datetime_to_timeslice(dtm, calendar("wd7_h24")),
                   c("FRI_h05", "SUN_h23"))
  expect_identical(.default_step(c("MONTH", "HOUR")), "hour")
  g <- expand_calendar(calendar("m12_h24"), 2021)
  expect_identical(nrow(g), 8760L)
  expect_false(anyNA(g$timeslice))
})

test_that("successors and the inferred complete calendar follow HOUR", {
  m <- calendar("s4_h24")
  nx <- calendar_next(m, within = "SEASON")
  expect_identical(nx$next_timeslice[24], "WIN_h00")
  expect_identical(calendar_next(m, "HOUR"), calendar_next(m))
  # a hand-built subset with no tokens: the complete form is inferred
  lt <- fx_bare_leaftable(calendar("m12_h24"))
  lt <- lt[lt$MONTH %in% c("m01", "m07"), ]
  h <- calendar_from_leaftable(lt, c("MONTH", "HOUR"), name = "hand_sub",
                               year_fraction = 62 / 365)
  expect_null(S7::prop(h, "meta")$tokens)
  ref <- .reference_calendar(h)
  expect_identical(calendar_timeframes(ref), c("MONTH", "HOUR"))
  expect_identical(calendar_leaftable(ref),
                   calendar_leaftable(calendar("m12_h24")))
})

test_that("an HOUR timeslice may be a block several hours wide", {
  for (id in .block_hour_ids) {
    cal <- calendar(id)
    lt <- calendar_leaftable(cal)
    tfs <- calendar_timeframes(cal)
    expect_identical(tfs[length(tfs)], "HOUR", label = id)
    expect_true(.calendar_hour_blocks(cal), label = id)
    expect_identical(unname(S7::prop(cal, "meta")$tokens["HOUR"]), "hp3",
                     label = id)
    # the share is one hour; the hours of the block are its width
    expect_equal(lt$share, rep(1 / 8760, nrow(lt)), tolerance = 1e-14,
                 label = id)
    expect_identical(sort(unique(lt$width)), c(4, 9, 11), label = id)
    expect_equal(sum(lt$total), 1, tolerance = 1e-12, label = id)
  }
  expect_false(.calendar_hour_blocks(calendar("s4_h24")))
  expect_false(.calendar_hour_blocks(calendar("m12")))
  # single hours and blocks do not go together in one calendar
  expect_error(calendar_build("hp3", "h24"), "Duplicate timeframes")
  # a hand-built table of blocks: one hour as the share, the hours as width
  bl <- data.frame(HOUR = c("DAY", "PEAK", "NIGHT"), share = 1 / 8760,
                   width = c(11, 4, 9), weight = 365)
  hand <- calendar_from_leaftable(bl, "HOUR", name = "blocks")
  expect_true(.calendar_hour_blocks(hand))
  expect_identical(dtm2tsl(as.POSIXct("2021-03-01 21:00:00", tz = "UTC"),
                           hand), "NIGHT")
  # the hours put into the share are refused as for any HOUR
  bl$share <- bl$width / 8760
  bl$width <- 1
  expect_error(calendar_from_leaftable(bl, "HOUR"), "must be one unit")
})

test_that("the hour-of-day functions on a block", {
  blk <- calendar("s4_hp3")
  one <- calendar("s4_h24")
  ts <- calendar_timeslices(blk)
  # a datetime falls in the block that holds its hour
  dtm <- as.POSIXct(sprintf("2021-01-15 %02d:00:00", 0:23), tz = "UTC")
  expect_identical(
    dtm2tsl(dtm, blk),
    paste0("WIN_", rep(c("NIGHT", "DAY", "PEAK", "NIGHT"), c(6, 11, 4, 3))))
  expect_identical(datetime_to_timeslice(dtm, blk), dtm2tsl(dtm, blk))
  # an hour of the day gives its block
  expect_identical(hour2HOUR(c(0, 6, 16, 17, 20, 21, 23), blk),
                   c("NIGHT", "DAY", "DAY", "PEAK", "PEAK", "NIGHT", "NIGHT"))
  expect_identical(hour2HOUR(c(NA, 24), blk), c(NA_character_, NA_character_))
  expect_identical(hour2HOUR(c(0, 21), one), c("h00", "h21"))
  # a block is not a single hour
  expect_error(tsl2hour(ts, blk), "blocks of several hours")
  expect_error(as_timeframe("WIN_DAY", "HOUR", calendar = blk),
               "blocks of several hours")
  expect_identical(tsl2hour("WIN_h07", one), 7L)
  # the label of the block is read as for any timeframe
  expect_identical(.token_labels(blk, "HOUR")[1:3], c("DAY", "PEAK", "NIGHT"))
  expect_identical(tsl2month("d196_NIGHT", calendar("d365_hp3")), 7L)
  # the request by its earlier name answers with the block and its number
  withr::local_options(lifecycle_verbosity = "quiet")
  expect_identical(as_timeframe(ts[1:3], "HOURTYPE", calendar = blk,
                                format = "token"), c("DAY", "PEAK", "NIGHT"))
  expect_equal(as_timeframe(ts[1:3], "HOURTYPE", calendar = blk), 1:3)
  # single hours give their block through the crosswalk
  expect_identical(as_timeframe(c("WIN_h07", "WIN_h18", "WIN_h21"),
                                "HOURTYPE", calendar = one, format = "token"),
                   c("DAY", "PEAK", "NIGHT"))
  expect_identical(as_timeframe(c(1, 2, 3), "HOURTYPE", format = "token"),
                   c("DAY", "PEAK", "NIGHT"))
  expect_equal(as_timeframe(dtm[c(1, 7, 18, 22)], "HOURTYPE"), c(3, 1, 2, 3))
  withr::local_options(lifecycle_verbosity = "error")
  expect_error(as_timeframe(dtm, "HOURTYPE"), class = "defunctError")
})

test_that("grids and recasts of a calendar of blocks", {
  blk <- calendar("s4_hp3")
  ts <- calendar_timeslices(blk)
  # the default grid of a calendar of blocks is hourly: every block is on it
  expect_identical(.default_step(c("SEASON", "HOUR")), "hour")
  gh <- expand_calendar(blk, 2021)
  expect_identical(nrow(gh), 8760L)
  expect_identical(gh, expand_calendar(blk, 2021, by = "hour"))
  expect_false(anyNA(gh$timeslice))
  expect_equal(as.vector(table(gh$timeslice)[c("WIN_DAY", "WIN_PEAK",
                                               "WIN_NIGHT")]),
               90 * c(11, 4, 9))
  # hourly values onto the blocks and back conserve
  hr <- data.frame(
    datetime = seq(as.POSIXct("2021-01-01 00:00:00", tz = "UTC"),
                   by = "hour", length.out = 8760L), v = 1)
  agg <- recast_from_datetime(hr, blk, year = 2021, key = "datetime",
                              values = "v", rule = "sum")
  expect_equal(sum(agg$v), 8760)
  expect_equal(agg$v[match(ts, agg$timeslice)],
               calendar_width(blk)$hours)
  x <- data.frame(timeslice = ts, v = calendar_width(blk)$hours)
  d <- recast_calendar(x, blk, calendar("s4"), year = 2021, rule = "sum")
  expect_equal(d$v[match(c("WIN", "SPR", "SUM", "FAL"), d$timeslice)],
               24 * c(90, 92, 92, 91))
  # onto the hours of the year: every block, and the whole year
  td <- recast_to_datetime(x, blk, year = 2021, rule = "sum")
  expect_identical(nrow(td), 8760L)
  expect_equal(sum(td$v), 8760)
  expect_equal(sum(td$weight), 1)
  # timeframes read through the grid see every block
  expect_identical(tsl2month(c("d015_DAY", "d015_PEAK", "d196_NIGHT"),
                             calendar("d365_hp3")), c(1L, 1L, 7L))
  nx <- calendar_next(blk, within = "SEASON")
  expect_identical(nx$next_timeslice[1:3],
                   c("WIN_PEAK", "WIN_NIGHT", "WIN_DAY"))
})
