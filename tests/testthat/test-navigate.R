# Navigation, queries and subsetting (the geoscales mirror) ------------------

test_that("calendar_timeframes / rank / timeslices", {
  cal <- calendar("q4_h24")
  expect_equal(calendar_timeframes(cal), c("QUARTER", "DAYHOUR"))
  expect_equal(calendar_rank(cal, "QUARTER"), 1L)
  expect_equal(calendar_rank(cal, "DAYHOUR"), 2L)
  expect_true(is.na(calendar_rank(cal, "NOPE")))
  expect_equal(calendar_timeslices(cal, "QUARTER"), sprintf("Q%d", 1:4))
  expect_equal(length(calendar_timeslices(cal)), 96L)
  # the members of the finest timeframe are the leaves
  expect_identical(calendar_timeslices(cal, "DAYHOUR"),
                   calendar_timeslices(cal))
  expect_identical(calendar_timeslices(cal, "DAYHOUR")[c(1, 25)],
                   c("Q1_h00", "Q2_h00"))
  expect_error(calendar_timeslices(cal, "DAYHOUR", qualified = TRUE),
               "unused argument")
  expect_error(calendar_timeslices(cal, "ANNUAL"), "root")
})

test_that("calendar_family lists immediate parent-child pairs", {
  fam <- calendar_family(calendar("q4_h24"))
  expect_named(fam, c("parent_timeframe", "parent", "child_timeframe",
                      "child"))
  expect_equal(nrow(fam), 96L)   # 4 quarters x 24 hours
  expect_setequal(unique(fam$parent), sprintf("Q%d", 1:4))
  # every child has one parent
  expect_identical(fam$parent[fam$child == "Q3_h05"], "Q3")
  expect_false(anyDuplicated(fam$child) > 0L)
  # restricting to a step
  fam2 <- calendar_family(calendar("m12_md365_h24"), parent = "MDAY")
  expect_setequal(unique(fam2$parent_timeframe), "MDAY")
  # single-timeframe calendar has no pairs
  expect_equal(nrow(calendar_family(calendar("m12"))), 0L)
})

test_that("children / parents / descendants / ancestors are consistent", {
  cal <- calendar("m12_md365_h24")
  ch <- calendar_children(cal, "MONTH", "m02")
  expect_equal(length(ch), 28L)          # Feb days (365-day design)
  expect_true(all(grepl("^m02_d", ch)))
  # a member has one parent
  expect_equal(calendar_parents(cal, "MDAY", "m01_d31"), "m01")
  # the MDAY token labels repeat across months (ragged family): the parents
  # of the members carrying one label are ALL months containing it -- d31
  # exists only in the seven 31-day months
  expect_equal(calendar_parents(cal, "MDAY", token = "d31"),
               c("m01", "m03", "m05", "m07", "m08", "m10", "m12"))
  expect_equal(length(calendar_parents(cal, "MDAY", token = "d01")), 12L)
  # a token label is not a member name
  expect_error(calendar_parents(cal, "MDAY", "d31"), "pass them as `token`")
  expect_error(calendar_parents(cal, "MDAY", "m01_d31", token = "d31"),
               "not both")
  # descendants reach the finest level
  d <- calendar_descendants(cal, "MONTH", "m02")
  expect_named(d, c("timeframe", "timeslice"))
  expect_equal(sum(d$timeframe == "MDAY"), 28L)
  expect_equal(sum(d$timeframe == "HOUR"), 28L * 24L)
  # ancestors of an hour
  a <- calendar_ancestors(cal, "HOUR", "m02_d03_h13")
  expect_identical(a$timeframe, c("MONTH", "MDAY"))
  expect_identical(a$timeslice, c("m02", "m02_d03"))
  at <- calendar_ancestors(cal, "HOUR", token = "h13")
  expect_setequal(unique(at$timeframe), c("MONTH", "MDAY"))
  expect_equal(sum(at$timeframe == "MDAY"), 365L)
  # boundaries error clearly
  expect_error(calendar_children(cal, "HOUR", token = "h00"), "finest")
  expect_error(calendar_parents(cal, "MONTH", "m01"), "coarsest")
  expect_error(calendar_children(cal, "MONTH", "nope"), "unknown timeslice")
})

test_that("calendar_share normalizes globally and within parents", {
  s <- calendar_share(calendar("m12"), "MONTH")
  expect_equal(sum(s$share), 1, tolerance = 1e-9)
  expect_equal(s$MONTH, sprintf("m%02d", 1:12))
  expect_equal(s$share[1], 31 / 365, tolerance = 1e-9)

  # one row per member
  sh <- calendar_share(calendar("q4_h24"), "DAYHOUR")
  expect_equal(nrow(sh), 96L)
  expect_identical(sh$DAYHOUR, calendar_timeslices(calendar("q4_h24")))
  expect_equal(sh$share, calendar_leaftable(calendar("q4_h24"))$share,
               tolerance = 1e-12)

  sw <- calendar_share(calendar("q4_h24"), "DAYHOUR", within = "QUARTER")
  expect_named(sw, c("QUARTER", "DAYHOUR", "share"))
  expect_equal(nrow(sw), 96L)
  for (q in sprintf("Q%d", 1:4)) {
    expect_equal(sum(sw$share[sw$QUARTER == q]), 1, tolerance = 1e-9)
  }
  expect_error(calendar_share(calendar("q4_h24"), "QUARTER",
                              within = "DAYHOUR"), "coarser")
})

test_that("filter_calendar keeps raw shares and sets year_fraction", {
  cal <- calendar("s4_h24")
  win <- filter_calendar(cal, "SEASON", "WIN")
  expect_s3_class(win, "timescales::Calendar")
  lv <- S7::prop(win, "leaftable")
  expect_equal(nrow(lv), 24L)
  expect_setequal(unique(lv$SEASON), "WIN")
  yf <- S7::prop(win, "meta")$year_fraction
  expect_equal(yf, sum(lv$share), tolerance = 1e-12)
  expect_equal(yf, 90 / 365, tolerance = 1e-9)
  # vocabulary subset to survivors
  expect_equal(S7::prop(win, "members")$SEASON, "WIN")
  # `[` sugar is the same operation
  win2 <- cal["SEASON", "WIN"]
  expect_identical(S7::prop(win2, "leaftable"), lv)
  expect_error(filter_calendar(cal, "SEASON", "nope"), "unknown timeslice")
})

test_that("filter_calendar selects by member name or by token label", {
  cal <- calendar("s4_h24")
  one <- filter_calendar(cal, "DAYHOUR", "WIN_h00")
  expect_identical(calendar_timeslices(one), "WIN_h00")
  # a token label keeps the member carrying it under every parent
  h00 <- filter_calendar(cal, "DAYHOUR", token = "h00")
  expect_identical(calendar_timeslices(h00),
                   paste0(c("WIN", "SPR", "SUM", "FAL"), "_h00"))
  expect_identical(S7::prop(h00, "meta")$name, "s4_h24[DAYHOUR:h00]")
  expect_equal(S7::prop(h00, "meta")$year_fraction, 1 / 24, tolerance = 1e-12)
  expect_identical(filter_calendar(cal, "DAYHOUR", timeslice = NULL,
                                   token = "h00"), h00)
  # on the first timeframe a member is its own label
  expect_identical(filter_calendar(cal, "SEASON", token = "WIN"),
                   filter_calendar(cal, "SEASON", "WIN"))
  expect_error(filter_calendar(cal, "DAYHOUR", "h00"), "pass them as `token`")
  expect_error(filter_calendar(cal, "DAYHOUR", "WIN_h00", token = "h00"),
               "not both")
  expect_error(filter_calendar(cal, "DAYHOUR", token = "h99"),
               "unknown token label")
  expect_error(filter_calendar(cal, "DAYHOUR"), "required")
  expect_error(cal["DAYHOUR", "h00"], "pass them as `token`")
})

test_that("calendar_family() is empty when the filter leaves no pair", {
  cal <- calendar("q4_h24")
  # QUARTER is the coarsest timeframe, so nothing has it as a child
  out <- calendar_family(cal, child = "QUARTER")
  expect_s3_class(out, "data.frame")
  expect_identical(nrow(out), 0L)
  expect_named(out, c("parent_timeframe", "parent", "child_timeframe", "child"))
})
