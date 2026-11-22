# Helper: a regular monthly calendar (12 months, share = days/365)
.month_df <- function() {
  days <- c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
  data.frame(
    MONTH  = sprintf("m%02d", 1:12),
    share  = days / 365,
    stringsAsFactors = FALSE
  )
}

test_that("calendar_from_leaftable builds a minimal Calendar", {
  cal <- calendar_from_leaftable(.month_df(), timeframes = "MONTH",
                              name = "m12", desc = "12 months")
  expect_s7_class(cal, Calendar)
  expect_equal(cal@timeframes, "MONTH")
  expect_equal(nrow(cal@leaftable), 12)
  expect_equal(cal@meta$name, "m12")
  expect_equal(cal@meta$year_fraction, 1)
  expect_setequal(cal@members$MONTH, sprintf("m%02d", 1:12))
})

test_that("calendar_from_leaftable auto-generates timeslice IDs when missing", {
  df <- .month_df()
  cal <- calendar_from_leaftable(df, timeframes = "MONTH")
  expect_equal(calendar_timeslices(cal), sprintf("m%02d", 1:12))
})

test_that("calendar_from_leaftable preserves user-supplied timeslice IDs", {
  df <- .month_df()
  df$timeslice <- paste0("S", seq_len(12))
  cal <- calendar_from_leaftable(df, timeframes = "MONTH")
  expect_equal(calendar_timeslices(cal), paste0("S", seq_len(12)))
  # the names carry no label, so the bare labels are kept
  expect_equal(.token_labels(cal, "MONTH"), sprintf("m%02d", 1:12))
  expect_equal(
    datetime_to_timeslice(as.POSIXct("2021-03-05", tz = "UTC"), cal), "S3")
})

test_that("calendar_from_leaftable reads members and bare labels alike", {
  bare <- data.frame(
    SEASON = rep(c("WIN", "SUM"), each = 2), PART = rep(c("DAY", "NIGHT"), 2),
    share = 0.25)
  a <- calendar_from_leaftable(bare, c("SEASON", "PART"), name = "x")
  expect_identical(calendar_timeslices(a),
                   c("WIN_DAY", "WIN_NIGHT", "SUM_DAY", "SUM_NIGHT"))
  expect_identical(calendar_timeslices(a, "PART"), calendar_timeslices(a))
  # the layout a Calendar stores is accepted as it is
  b <- calendar_from_leaftable(calendar_leaftable(a), c("SEASON", "PART"),
                               name = "x")
  expect_identical(calendar_leaftable(b), calendar_leaftable(a))
  expect_identical(S7::prop(b, "members"), S7::prop(a, "members"))
  expect_identical(calendar_id(b), calendar_id(a))
  # a supplied `timeslice` column names the leaves of a bare table
  named <- transform(bare, timeslice = c("wd", "wn", "sd", "sn"))
  d <- calendar_from_leaftable(named, c("SEASON", "PART"), name = "x")
  expect_identical(calendar_timeslices(d), c("wd", "wn", "sd", "sn"))
  expect_identical(calendar_timeslices(d, "SEASON"), c("WIN", "SUM"))
  expect_identical(.token_labels(d, "PART"), bare$PART)
  # bare labels that happen to be unique are members unless said otherwise
  qm <- data.frame(QUARTER = rep(sprintf("Q%d", 1:4), each = 3),
                   MONTH = sprintf("m%02d", 1:12), share = 1 / 12)
  expect_identical(
    calendar_timeslices(calendar_from_leaftable(qm, c("QUARTER", "MONTH"))),
    qm$MONTH)
  expect_identical(
    calendar_timeslices(calendar_from_leaftable(qm, c("QUARTER", "MONTH"),
                                                layout = "bare")),
    paste(qm$QUARTER, qm$MONTH, sep = "_"))
  expect_error(
    calendar_from_leaftable(named, c("SEASON", "PART"), layout = "nested"),
    "timeslice")
})

test_that("a timeframe that cross-cuts the chain keeps its own codes", {
  cal <- calendar("s4_h24")
  lt <- calendar_leaftable(cal)
  lt$DAYPART <- ifelse(tsl2hour(lt$HOUR, cal) %in% 8:19, "DAY", "NIGHT")
  x <- calendar_from_leaftable(lt, c("SEASON", "DAYPART", "HOUR"),
                               name = "s4_dn_h24")
  expect_setequal(calendar_timeslices(x), calendar_timeslices(cal))
  expect_identical(calendar_timeslices(x, "DAYPART"), c("NIGHT", "DAY"))
  expect_false(nestedscales::scale_nests(x, "SEASON", "DAYPART"))
  # the chain skips it: an hour is still read inside its season
  expect_identical(.token_parent(x, "HOUR"), "SEASON")
  expect_identical(tsl2hour(calendar_timeslices(cal), x),
                   tsl2hour(calendar_timeslices(cal), cal))
  expect_identical(expand_calendar(x, 2021), expand_calendar(cal, 2021))
  # no token path, so no selection by token
  expect_error(filter_calendar(x, "DAYPART", token = "DAY"), "no token")
  day <- filter_calendar(x, "DAYPART", "DAY")
  expect_length(calendar_timeslices(day), 4 * 12)
  # pruning to it drops the timeframe it does not nest in
  p <- prune_calendar(x, "DAYPART")
  expect_identical(calendar_timeframes(p), "DAYPART")
  expect_equal(sum(calendar_leaftable(p)$total), 1)
})

test_that("calendar_from_leaftable handles a 2-level hierarchy", {
  df <- expand.grid(
    MONTH = sprintf("m%02d", 1:12),
    HOUR  = sprintf("h%02d", 0:23),
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  days <- c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
  names(days) <- sprintf("m%02d", 1:12)
  # an hour of an average day: one hour, repeated on the days of its month
  df$share  <- 1 / 8760
  df$weight <- unname(days[df$MONTH])

  cal <- calendar_from_leaftable(df, timeframes = c("MONTH", "HOUR"),
                              name = "m12_h24")
  expect_equal(sum(cal@leaftable$total), 1)
  # the days put into the share are not an hour
  old <- df
  old$share <- days[old$MONTH] / 365 / 24
  old$weight <- NULL
  expect_error(calendar_from_leaftable(old, timeframes = c("MONTH", "HOUR")),
               "must be one unit")
  expect_equal(nrow(cal@leaftable), 12 * 24)
  expect_equal(cal@timeframes, c("MONTH", "HOUR"))
  # the members of HOUR are the nodes: one per month and hour
  expect_length(cal@members$HOUR, 12 * 24)
  expect_setequal(cal@members$HOUR, calendar_timeslices(cal))
  expect_identical(cal@leaftable$HOUR, calendar_timeslices(cal))
  expect_false("timeslice" %in% names(cal@leaftable))
  expect_true(nestedscales::scale_nests(cal, "MONTH", "HOUR"))
  # the bare labels are the token labels of the members
  expect_setequal(.token_labels(cal, "HOUR"), sprintf("h%02d", 0:23))
  # composed member names
  expect_true(all(grepl("^m\\d{2}_h\\d{2}$", calendar_timeslices(cal))))
})

test_that("calendar_from_leaftable enforces sum(share) == year_fraction", {
  df <- .month_df()
  df$share <- df$share * 2  # now sums to 2, not 1
  expect_error(
    calendar_from_leaftable(df, timeframes = "MONTH"),
    "year_fraction"
  )
})

test_that("calendar_from_leaftable rejects missing timeframe columns", {
  df <- .month_df()
  expect_error(
    calendar_from_leaftable(df, timeframes = c("MONTH", "HOUR")),
    "missing timeframe columns"
  )
})

test_that("calendar_from_leaftable rejects non-positive share", {
  df <- .month_df()
  df$share[1] <- 0
  expect_error(
    calendar_from_leaftable(df, timeframes = "MONTH"),
    "share"
  )
})

test_that("calendar_from_leaftable rejects duplicate timeslice IDs", {
  df <- .month_df()
  df$timeslice <- rep("dup", 12)
  expect_error(
    calendar_from_leaftable(df, timeframes = "MONTH"),
    "timeslice"
  )
})

test_that("calendar_from_leaftable accepts custom year_start and offset", {
  df <- .month_df()
  cal <- calendar_from_leaftable(
    df, timeframes = "MONTH",
    year_start = list(month = 4L, day = 1L),
    utc_offset_minutes = 60L
  )
  expect_equal(cal@meta$year_start$month, 4L)
  expect_equal(cal@meta$utc_offset_minutes, 60L)
})

test_that("Calendar print method runs without error", {
  cal <- calendar_from_leaftable(.month_df(), timeframes = "MONTH",
                              name = "m12")
  expect_output(print(cal), "Calendar:")
  expect_output(print(cal), "Timeframes")
  expect_output(print(cal), "Leaf timeslices")
})
