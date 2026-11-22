# The calendar catalog ---------------------------------------------------------

test_that("calendar_catalog() lists 43 designs with consistent metadata", {
  cat_df <- calendar_catalog()
  expect_equal(nrow(cat_df), 43L)
  expect_named(cat_df, c("id", "tokens", "timeframes", "n_timeslices",
                         "coverage_class", "regularity", "desc"))
  expect_true(all(cat_df$coverage_class %in%
                    c("complete", "truncated", "averaged")))
  expect_true(all(cat_df$regularity %in% c("regular", "irregular")))
})

test_that("every catalog id builds with the advertised timeslice count and
           stands for the whole year", {
  cat_df <- calendar_catalog()
  for (i in seq_len(nrow(cat_df))) {
    cal <- calendar(cat_df$id[i])
    leaves <- S7::prop(cal, "leaftable")
    expect_equal(nrow(leaves), cat_df$n_timeslices[i], info = cat_df$id[i])
    expect_equal(sum(leaves$total), 1, tolerance = 1e-9,
                 info = cat_df$id[i])
    expect_equal(leaves$total, leaves$share * leaves$width * leaves$weight,
                 tolerance = 1e-12, info = cat_df$id[i])
  }
})

test_that("well-known timeslice counts hold", {
  expected <- c(d365 = 365L, d365_h24 = 8760L, d366_h24 = 8784L,
                m12 = 12L, m12_h24 = 288L, q4_h24 = 96L, s4_h24 = 96L,
                m12_md365 = 365L, m12_md365_h24 = 8760L,
                m12_md360 = 360L, w52_h168 = 8736L, wd7_h24 = 168L,
                wk2_h24 = 48L, hp3 = 3L, s4_hp3 = 12L)
  cat_df <- calendar_catalog()
  got <- stats::setNames(cat_df$n_timeslices, cat_df$id)[names(expected)]
  expect_equal(got, expected)
})

test_that("catalog calendars carry coverage/regularity metadata", {
  meta <- S7::prop(calendar("q4_h24"), "meta")
  expect_equal(meta$coverage_class, "averaged")
  expect_equal(meta$regularity, "regular")
  meta2 <- S7::prop(calendar("m12_md365"), "meta")
  expect_equal(meta2$coverage_class, "truncated")
  expect_equal(meta2$regularity, "irregular")
})

test_that("timeslices are duration-proportional (the timeslices fix)", {
  expect_equal(S7::prop(calendar("m12"), "leaftable")$total[1], 31 / 365,
               tolerance = 1e-12)
  s4 <- S7::prop(calendar("s4"), "leaftable")
  expect_equal(s4$total[s4$SEASON == "WIN"], 90 / 365, tolerance = 1e-12)
  wk2 <- S7::prop(calendar("wk2"), "leaftable")
  expect_equal(wk2$total, c(5, 2) / 7, tolerance = 1e-12)
  hp3 <- S7::prop(calendar("hp3"), "leaftable")
  expect_equal(hp3$total, c(11, 4, 9) / 24, tolerance = 1e-12)
})

# The m12_md* family (non-Cartesian) -------------------------------------------

test_that("m12_md365 has ragged months and drops Feb 29", {
  md <- calendar("m12_md365")
  lv <- S7::prop(md, "leaftable")
  expect_equal(nrow(lv), 365L)
  expect_equal(sum(lv$MONTH == "m02"), 28L)
  expect_equal(sum(lv$MONTH == "m01"), 31L)
  expect_equal(datetime_to_timeslice(lubridate::ymd("2020-02-29"), md),
               NA_character_)
  expect_equal(datetime_to_timeslice(lubridate::ymd("2021-03-15"), md),
               "m03_d15")
})

test_that("m12_md366 covers Feb 29; m12_md360 drops day 31", {
  md366 <- calendar("m12_md366")
  expect_equal(datetime_to_timeslice(lubridate::ymd("2020-02-29"), md366),
               "m02_d29")
  md360 <- calendar("m12_md360")
  expect_equal(datetime_to_timeslice(lubridate::ymd("2021-01-31"), md360),
               NA_character_)
  expect_equal(datetime_to_timeslice(lubridate::ymd("2021-01-30"), md360),
               "m01_d30")
})

test_that("m12_md365_h24 nests hours inside ragged days", {
  cal <- calendar("m12_md365_h24")
  expect_equal(nrow(S7::prop(cal, "leaftable")), 8760L)
  dtm <- lubridate::ymd_h("2021-02-28 13", tz = "UTC")
  expect_equal(datetime_to_timeslice(dtm, cal), "m02_d28_h13")
})

# SEASON / DAYTYPE axes and the hour types -------------------------------------

test_that("new type axes extract from datetimes", {
  # 2021-01-15 = Friday, 2021-01-16 = Saturday
  expect_equal(as_timeframe(lubridate::ymd("2021-01-15"), "SEASON",
                            format = "token"), "WIN")
  expect_equal(as_timeframe(lubridate::ymd("2021-07-14"), "SEASON",
                            format = "token"), "SUM")
  expect_equal(as_timeframe(lubridate::ymd("2021-01-15"), "DAYTYPE",
                            format = "token"), "WORKDAY")
  expect_equal(as_timeframe(lubridate::ymd("2021-01-16"), "DAYTYPE",
                            format = "token"), "WEEKEND")
  # the hour types are timeslices of HOUR; a datetime falls in a block
  hrs <- lubridate::ymd_h(c("2021-01-15 18", "2021-01-15 03",
                            "2021-01-15 12"), tz = "UTC")
  expect_identical(dtm2tsl(hrs, "hp3"), c("PEAK", "NIGHT", "DAY"))
  # the earlier name of the request still answers
  withr::local_options(lifecycle_verbosity = "quiet")
  expect_equal(as_timeframe(hrs, "HOURTYPE", format = "token"),
               c("PEAK", "NIGHT", "DAY"))
  expect_equal(as_timeframe(hrs, "HOURTYPE"), c(2, 3, 1))
  # hour 21 is night; the day block is one piece
  h21 <- lubridate::ymd_h(c("2021-01-15 21", "2021-01-15 16",
                            "2021-01-15 06", "2021-01-15 05"), tz = "UTC")
  expect_identical(dtm2tsl(h21, "hp3"), c("NIGHT", "DAY", "DAY", "NIGHT"))
  expect_false("HOURTYPE" %in% CORE_TIMEFRAMES)
})

test_that("type-axis calendars map instants to composite timeslices", {
  dtm <- lubridate::ymd_h(c("2021-01-15 03", "2021-01-16 18"), tz = "UTC")
  expect_equal(datetime_to_timeslice(dtm, calendar("s4_hp3")),
               c("WIN_NIGHT", "WIN_PEAK"))
  expect_equal(datetime_to_timeslice(dtm, calendar("wk2_h24")),
               c("WORKDAY_h03", "WEEKEND_h18"))
})

test_that("recast conserves across catalog calendars (m12 -> s4)", {
  x <- data.frame(timeslice = sprintf("m%02d", 1:12), v = rep(1, 12))
  out <- recast_calendar(x, calendar("m12"), calendar("s4"), year = 2021,
                rule = "sum", by = "day")
  expect_equal(sum(out$v), 12, tolerance = 1e-10)
  expect_setequal(out$timeslice, c("WIN", "SPR", "SUM", "FAL"))
})

# The shipped dataset ----------------------------------------------------------

test_that("the calendars dataset matches the catalog", {
  expect_true(exists("calendars"))
  expect_equal(names(calendars), calendar_catalog()$id)
  # spot deep-equality against a fresh build
  expect_equal(S7::prop(calendars$q4_h24, "leaftable"),
               S7::prop(calendar("q4_h24"), "leaftable"))
  expect_equal(S7::prop(calendars$m12_md365, "leaftable"),
               S7::prop(calendar("m12_md365"), "leaftable"))
})

# Objects saved under the earlier class definition ----------------------------

# A Calendar whose leaf column is stored as the attribute `key`
.old_form_calendar <- function(id) {
  x <- calendar(id)
  attr(x, "key") <- attr(x, "leaf", exact = TRUE)
  attr(x, "leaf") <- NULL
  x
}

test_that("a Calendar storing its leaf column as `key` is still read", {
  new <- calendar("m12_h24")
  old <- .old_form_calendar("m12_h24")
  expect_null(attr(old, "leaf", exact = TRUE))
  expect_identical(nestedscales::scale_leaf_column(old), "HOUR")
  expect_identical(calendar_timeslices(old), calendar_timeslices(new))
  expect_identical(calendar_leaftable(old), calendar_leaftable(new))
  expect_identical(calendar_id(old), calendar_id(new))
  x <- data.frame(timeslice = calendar_timeslices(new), v = 1)
  expect_equal(
    recast_calendar(x, old, calendar("q4"), year = 2021, rule = "sum"),
    recast_calendar(x, new, calendar("q4"), year = 2021, rule = "sum")
  )
  expect_equal(join_calendar(x, old), join_calendar(x, new))
})

test_that("the shipped calendars are in the current layout", {
  for (id in names(calendars)) {
    expect_false(.is_old_layout(calendars[[id]]), label = id)
    expect_identical(calendar_leaftable(calendars[[id]]),
                     calendar_leaftable(calendar(id)), label = id)
    expect_identical(calendar_id(calendars[[id]]), calendar_id(calendar(id)),
                     label = id)
  }
})

test_that("a calendar saved under an earlier class reads and rebuilds", {
  # bare labels, a `timeslice` column and the leaf column stored as `key`
  old <- fx_old_form("m12_h24")
  new <- calendar("m12_h24")
  expect_identical(nestedscales::scale_leaf_column(old), "timeslice")
  expect_identical(calendar_id(old), calendar_id(new))
  expect_no_error(S7::validate(upgrade_calendar(old)))
  x <- data.frame(timeslice = calendar_timeslices(old), v = 1)
  expect_equal(
    recast_calendar(x, old, calendar("q4"), year = 2021, rule = "sum"),
    recast_calendar(x, new, calendar("q4"), year = 2021, rule = "sum")
  )
  # a write path swaps in the current class
  f <- filter_calendar(old, "MONTH", "m01")
  expect_identical(S7::prop(f, "leaf"), "HOUR")
  expect_equal(calendar_leaftable(f),
               calendar_leaftable(filter_calendar(new, "MONTH", "m01")))
  expect_identical(calendar_tree(old)$part, calendar_tree(new)$part)
})
