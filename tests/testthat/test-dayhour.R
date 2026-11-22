# =========================================================================== #
# HOUR and DAYHOUR: a real hour of the year against the hour of an average day.
# =========================================================================== #

# @covers calendar_build depth=U
# @covers calendar_catalog depth=U

.dayhour_ids <- c("m12_h24", "m12a_h24", "q4_h24", "s4_h24", "w52_h24",
                  "w53_h24", "wd7_h24", "wk2_h24", "fy04_m12_h24",
                  "fy04_q4_h24")
.hour_ids <- c("d360_h24", "d364_h24", "d365_h24", "d366_h24",
               "m12_md360_h24", "m12_md365_h24", "m12_md366_h24",
               "fy04_d365_h24")

test_that("the catalog holds HOUR for dated hours and DAYHOUR otherwise", {
  ids <- calendar_catalog()$id
  tfs <- lapply(stats::setNames(ids, ids),
                function(id) calendar_timeframes(calendar(id)))
  has <- function(tf) ids[vapply(tfs, function(v) tf %in% v, logical(1))]
  expect_setequal(has("DAYHOUR"), .dayhour_ids)
  expect_setequal(has("HOUR"), .hour_ids)
  expect_length(intersect(has("HOUR"), has("DAYHOUR")), 0L)
  # the hour of the week is neither
  expect_identical(tfs$w52_h168, c("WEEK", "WHOUR"))
  expect_identical(tfs$w53_h168, c("WEEK", "WHOUR"))
  # the catalog table agrees with the built calendars
  cat_df <- calendar_catalog()
  expect_identical(cat_df$timeframes,
                   unname(vapply(tfs, paste, character(1), collapse = "/")))
})

test_that("every HOUR of the catalog is one hour of its year", {
  for (id in calendar_catalog()$id) {
    cal <- calendar(id)
    lt <- calendar_leaftable(cal)
    tfs <- calendar_timeframes(cal)
    if (!"HOUR" %in% tfs) next
    # dated hours: 24 per day of a year of 360 to 366 days, all equal
    days <- nrow(lt) / 24
    expect_true(days %in% 360:366, label = id)
    expect_identical(tfs[length(tfs)], "HOUR", label = id)
    expect_equal(lt$share, rep(1 / (24 * days), nrow(lt)),
                 tolerance = 1e-12, label = id)
    expect_true(.is_year_hour(lt$share), label = id)
  }
})

test_that("every average-day calendar of the catalog holds DAYHOUR", {
  for (id in calendar_catalog()$id) {
    e <- .CALENDAR_CATALOG[[id]]
    if (!"h24" %in% e$tokens) next
    cal <- calendar(id)
    lt <- calendar_leaftable(cal)
    tfs <- calendar_timeframes(cal)
    real <- .is_year_hour(lt$share)
    expect_identical(tfs[length(tfs)], if (real) "HOUR" else "DAYHOUR",
                     label = id)
    expect_identical(id %in% .dayhour_ids, !real, label = id)
    # the token is recorded under the timeframe it gave
    expect_identical(unname(S7::prop(cal, "meta")$tokens[tfs[length(tfs)]]),
                     "h24", label = id)
    # shares and weights of an average-day calendar still cover the year
    expect_equal(sum(lt$share), 1, tolerance = 1e-12, label = id)
    expect_equal(S7::prop(cal, "meta")$year_fraction, 1, label = id)
  }
  expect_identical(S7::prop(calendar("m12_h24"), "meta")$tokens,
                   c(MONTH = "m12", DAYHOUR = "h24"))
  expect_identical(S7::prop(calendar("d365_h24"), "meta")$tokens,
                   c(YDAY = "d365", HOUR = "h24"))
})

test_that("the shipped calendars hold the same timeframes as the catalog", {
  for (id in names(calendars)) {
    expect_identical(S7::prop(calendars[[id]], "timeframes"),
                     calendar_timeframes(calendar(id)), label = id)
    expect_identical(S7::prop(calendars[[id]], "meta")$tokens,
                     S7::prop(calendar(id), "meta")$tokens, label = id)
  }
})

test_that("an hourly token gives HOUR only under the hours of a year", {
  expect_identical(calendar_timeframes(calendar_build("h24")), "DAYHOUR")
  expect_identical(calendar_timeframes(calendar_build("d365", "h24")),
                   c("YDAY", "HOUR"))
  expect_identical(
    calendar_timeframes(calendar_build("d365", "h24", year_fraction = 0.5)),
    c("YDAY", "HOUR"))
  # a YDAY token that does not enumerate dated days
  register_calendar_token("d4part", "YDAY", function() {
    data.frame(label = sprintf("p%d", 1:4), share = c(90, 91, 92, 92) / 365)
  })
  on.exit(rm("d4part", envir = .TOKEN_REGISTRY), add = TRUE)
  expect_identical(calendar_timeframes(calendar_build("d4part", "h24")),
                   c("YDAY", "DAYHOUR"))
  expect_error(calendar_build("h24", "h24"), "Duplicate timeframes")
  expect_true("DAYHOUR" %in% CORE_TIMEFRAMES)
  expect_identical(get_calendar_token("h24")$timeframe, "HOUR")
})

test_that("a hand-built HOUR must hold real hours", {
  bare <- data.frame(SEASON = rep(c("WIN", "SUM"), each = 2),
                     HOUR = rep(c("h00", "h12"), 2), share = 0.25)
  expect_error(calendar_from_leaftable(bare, c("SEASON", "HOUR")),
               "DAYHOUR")
  names(bare)[2] <- "DAYHOUR"
  expect_no_error(calendar_from_leaftable(bare, c("SEASON", "DAYHOUR")))
  # the hours of a year, and a subset of them, are real hours
  full <- fx_bare_leaftable(calendar("d365_h24"))
  expect_no_error(calendar_from_leaftable(full, c("YDAY", "HOUR")))
  two <- full[full$YDAY %in% c("d015", "d196"), ]
  expect_no_error(calendar_from_leaftable(two, c("YDAY", "HOUR"),
                                          year_fraction = sum(two$share)))
  # the same days re-weighted to cover the year stand for several days each
  two$share <- 1 / nrow(two)
  two$weight <- NULL
  expect_error(calendar_from_leaftable(two, c("YDAY", "HOUR")), "DAYHOUR")
  # real hours may be named either way
  names(full)[names(full) == "HOUR"] <- "DAYHOUR"
  expect_no_error(calendar_from_leaftable(full, c("YDAY", "DAYHOUR")))
  # the class itself holds the rule
  m <- calendar("m12_h24")
  lt <- calendar_leaftable(m)
  names(lt)[names(lt) == "DAYHOUR"] <- "HOUR"
  expect_error(
    Calendar(leaftable = lt, timeframes = c("MONTH", "HOUR"),
             members = stats::setNames(S7::prop(m, "members"),
                                       c("MONTH", "HOUR")),
             meta = list(name = "x")),
    "DAYHOUR")
})

test_that("a subset keeps the hourly timeframe of its source", {
  d <- filter_calendar(calendar("d365_h24"), "YDAY", c("d015", "d196"))
  expect_identical(calendar_timeframes(d), c("YDAY", "HOUR"))
  m <- filter_calendar(calendar("m12_h24"), "MONTH", "m01")
  expect_identical(calendar_timeframes(m), c("MONTH", "DAYHOUR"))
  expect_identical(calendar_timeframes(calendar("m12_h24")["DAYHOUR",
                                                           "m01_h00"]),
                   c("MONTH", "DAYHOUR"))
})

test_that("the hour of the day is read from HOUR and DAYHOUR alike", {
  m <- calendar("m12_h24")
  d <- calendar("d365_h24")
  expect_identical(tsl2hour(calendar_timeslices(m), m), rep(0:23, 12))
  expect_identical(tsl2hour(calendar_timeslices(d), d), rep(0:23, 365))
  for (tf in c("HOUR", "DAYHOUR")) {
    expect_identical(as_timeframe(c("m01_h05", "m12_h23"), tf, calendar = m),
                     c(5L, 23L), label = tf)
    expect_identical(as_timeframe(c("d001_h05", "d365_h23"), tf,
                                  calendar = d), c(5L, 23L), label = tf)
    expect_identical(as_timeframe("m01_h05", tf, calendar = m,
                                  format = "token"), "h05", label = tf)
    expect_identical(as_timeframe(c(0, 13), tf, format = "token"),
                     c("h00", "h13"), label = tf)
    expect_identical(as_timeframe(c(0, 13), tf, format = "token",
                                  calendar = m), c("h00", "h13"), label = tf)
    # a calendar that holds neither: a day does not determine an hour
    expect_error(as_timeframe("d001", tf, calendar = "d365"), tf)
  }
  dtm <- as.POSIXct(c("2021-03-15 14:00", "2021-12-31 23:00"), tz = "UTC")
  expect_identical(as_timeframe(dtm, "DAYHOUR"), as_timeframe(dtm, "HOUR"))
  expect_identical(as_timeframe(dtm, "DAYHOUR", format = "token"),
                   c("h14", "h23"))
  expect_identical(hour2HOUR(c(0, 20), m), c("h00", "h20"))
  # an average-day timeslice is a function of a dated hour
  expect_identical(tsl2month("m04_h20", m), 4L)
})

test_that("datetimes match a DAYHOUR calendar as they matched HOUR", {
  dtm <- as.POSIXct(c("2021-01-15 05:00", "2021-07-04 23:00"), tz = "UTC")
  expect_identical(datetime_to_timeslice(dtm, calendar("m12_h24")),
                   c("m01_h05", "m07_h23"))
  expect_identical(datetime_to_timeslice(dtm, calendar("m12a_h24")),
                   c("JAN_h05", "JUL_h23"))
  expect_identical(datetime_to_timeslice(dtm, calendar("s4_h24")),
                   c("WIN_h05", "SUM_h23"))
  expect_identical(datetime_to_timeslice(dtm, calendar("wd7_h24")),
                   c("FRI_h05", "SUN_h23"))
  # the default grid step of a DAYHOUR calendar is the hour
  expect_identical(.default_step(c("MONTH", "DAYHOUR")), "hour")
  g <- expand_calendar(calendar("m12_h24"), 2021)
  expect_identical(nrow(g), 8760L)
  expect_false(anyNA(g$timeslice))
  expect_identical(.FULL_CARDINALITY[["DAYHOUR"]], 24L)
  expect_identical(.TIMEFRAME_ORIGIN[["DAYHOUR"]], 0L)
  expect_identical(.TIMEFRAME_FORMATTERS$DAYHOUR(5), "h05")
})

test_that("the timeframe names are not aliases of each other", {
  m <- calendar("m12_h24")
  expect_error(calendar_map(m, "MONTH", "HOUR"), "timeframes")
  expect_error(filter_calendar(m, "HOUR", token = "h00"), "timeframes")
  expect_error(calendar_timeslices(m, "HOUR"), "timeframes")
  expect_error(join_calendar(
    data.frame(timeslice = calendar_timeslices(m)), m, timeframes = "HOUR"),
    "not timeframes")
  expect_error(calendar_timeslices(calendar("d365_h24"), "DAYHOUR"),
               "timeframes")
})

test_that("successors and the inferred complete calendar follow DAYHOUR", {
  m <- calendar("s4_h24")
  nx <- calendar_next(m, within = "SEASON")
  expect_identical(nx$next_timeslice[24], "WIN_h00")
  expect_identical(calendar_next(m, "DAYHOUR"), calendar_next(m))
  # a hand-built subset with no tokens: the complete form is inferred
  lt <- fx_bare_leaftable(calendar("m12_h24"))
  lt <- lt[lt$MONTH %in% c("m01", "m07"), ]
  h <- calendar_from_leaftable(lt, c("MONTH", "DAYHOUR"), name = "hand_sub",
                               year_fraction = sum(lt$share))
  expect_null(S7::prop(h, "meta")$tokens)
  ref <- .reference_calendar(h)
  expect_identical(calendar_timeframes(ref), c("MONTH", "DAYHOUR"))
  expect_identical(calendar_leaftable(ref),
                   calendar_leaftable(calendar("m12_h24")))
})
