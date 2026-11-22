# =========================================================================== #
# Weight 0: a timeslice kept in the calendar and left out of the sample.
# =========================================================================== #

# @covers calendar_coverage depth=U

# `cal` with the weight of the rows outside `keep` (members of `timeframe`)
# set to 0
.zero_outside <- function(cal, timeframe, keep) {
  lt <- calendar_leaftable(cal)
  lt$weight[!lt[[timeframe]] %in% keep] <- 0
  meta <- S7::prop(cal, "meta")
  # a subset records the fraction of its parent's weight it holds
  if (!is.null(meta[["coverage"]])) {
    meta$coverage[["weight"]] <- sum(lt$weight) / meta$parent_totals[["weight"]]
  }
  Calendar(leaftable = lt, timeframes = S7::prop(cal, "timeframes"),
           members = S7::prop(cal, "members"), meta = meta)
}

test_that("a weight of 0 is valid and a negative one is not", {
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "SEASON", "WIN")
  expect_no_error(S7::validate(z))
  lt <- calendar_leaftable(z)
  # the rows, the shares and the widths are those of the calendar
  expect_identical(lt[names(lt) != "weight"],
                   calendar_leaftable(cal)[names(lt) != "weight"])
  expect_identical(sum(lt$weight == 0), 72L)
  expect_identical(S7::prop(z, "meta")$year_fraction, 1)
  expect_identical(calendar_id(z), calendar_id(cal))
  expect_identical(calendar_timeslices(z), calendar_timeslices(cal))
  # a calendar with every timeslice left out is refused by the shared class
  expect_error(.zero_outside(cal, "SEASON", character()), "sums to zero")
  bad <- calendar_leaftable(cal)
  bad$weight[1] <- -1
  expect_error(
    Calendar(leaftable = bad, timeframes = S7::prop(cal, "timeframes"),
             members = S7::prop(cal, "members"), meta = S7::prop(cal, "meta")),
    "weight` must be >= 0")
})

test_that("coverage counts the timeslices of positive weight", {
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "SEASON", "WIN")
  expect_equal(calendar_coverage(z, "share"), 90 / 365)
  expect_equal(calendar_coverage(z)[["share"]], 90 / 365)
  # the weight a timeslice had is not known: nothing was subset
  expect_identical(calendar_coverage(z, "weight"), 1)
  expect_identical(names(calendar_coverage(z)), c("share", "weight"))
  # the same share as the subset that drops the rows
  win <- filter_calendar(cal, "SEASON", "WIN")
  expect_equal(calendar_coverage(z, "share"), calendar_coverage(win, "share"))
  # a subset with a row left out: a fraction of the root parent
  wz <- .zero_outside(win, "DAYHOUR", setdiff(calendar_timeslices(win),
                                              "WIN_h00"))
  expect_equal(calendar_coverage(wz, "share"), 90 * 23 / 8760)
  expect_equal(calendar_coverage(wz, "weight"), 90 * 23 / 8760)
  # zero weights in a subset whose recorded coverage is not updated
  wl <- calendar_leaftable(win)
  wl$weight[1] <- 0
  expect_error(
    Calendar(leaftable = wl, timeframes = S7::prop(win, "timeframes"),
             members = S7::prop(win, "members"), meta = S7::prop(win, "meta")),
    "does not match the leaftable")
  # none left out, none counted out
  expect_identical(calendar_coverage(cal), c(share = 1, weight = 1))
})

test_that("summary() reports the timeslices left out", {
  cal <- calendar("s4_h24")
  s0 <- summary(cal)
  expect_identical(s0$n_left_out, 0L)
  expect_false(s0$sampled)
  expect_false(any(grepl("left out", capture.output(print(s0)))))
  z <- .zero_outside(cal, "SEASON", "WIN")
  s <- summary(z)
  expect_identical(s$n_left_out, 72L)
  expect_identical(s$n_timeslices, 96L)
  expect_true(s$sampled)
  expect_equal(s$coverage[["share"]], 90 / 365)
  expect_identical(s$year_fraction, 1)
  out <- capture.output(print(s))
  expect_true(any(grepl("left out: +72 of 96 timeslices \\(weight 0\\)",
                        out)))
  expect_true(any(grepl("SAMPLED: +share 24.7%", out)))
})

test_that("the rows left out are dropped with filter_calendar()", {
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "SEASON", "WIN")
  lt <- calendar_leaftable(z)
  sub <- filter_calendar(z, "DAYHOUR", lt$DAYHOUR[lt$weight > 0])
  expect_identical(calendar_timeslices(sub),
                   calendar_timeslices(filter_calendar(cal, "SEASON", "WIN")))
  expect_true(all(calendar_leaftable(sub)$weight > 0))
  expect_identical(summary(sub)$n_left_out, 0L)
  expect_equal(calendar_coverage(sub, "share"), 90 / 365)
  # the source is the calendar as given, zero weights included
  src <- calendar_source(sub)
  expect_identical(calendar_leaftable(src), lt)
  expect_identical(calendar_source(sub, record = TRUE)$id, calendar_id(z))
})

test_that("date-time conversions and recasts keep the rows left out", {
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "SEASON", "WIN")
  dtm <- as.POSIXct(c("2021-01-15 07:00:00", "2021-07-15 18:00:00"),
                    tz = "UTC")
  expect_identical(dtm2tsl(dtm, z), dtm2tsl(dtm, cal))
  expect_identical(dtm2tsl(dtm, z), c("WIN_h07", "SUM_h18"))
  x <- data.frame(timeslice = calendar_timeslices(cal), v = seq_len(96))
  s4 <- calendar("s4")
  for (rule in c("weighted_mean", "mean", "sum")) {
    expect_identical(recast_calendar(x, z, s4, year = 2021, rule = rule),
                     recast_calendar(x, cal, s4, year = 2021, rule = rule),
                     label = rule)
  }
  expect_identical(recast_to_datetime(x, z, year = 2021, rule = "copy"),
                   recast_to_datetime(x, cal, year = 2021, rule = "copy"))
  expect_identical(calendar_share(z, "SEASON"), calendar_share(cal, "SEASON"))
  expect_identical(calendar_map(z, "DAYHOUR", "SEASON"),
                   calendar_map(cal, "DAYHOUR", "SEASON"))
  # the weight column is attached as it is
  j <- join_calendar(x, z, key = "timeslice", meta = TRUE)
  expect_identical(sum(j[["s4_h24.weight"]] == 0), 72L)
  # a coarser calendar sums the weights: a season with no weight stays 0
  p <- calendar_leaftable(prune_calendar(z, "SEASON"))
  expect_equal(p$weight, c(2160, 0, 0, 0))
})

test_that("the icicle draws the timeslices left out empty", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "DAYHOUR", c("WIN_h00", "WIN_h12", "SUM_h12"))
  for (fill in c("order", "share", "weight", "width")) {
    d <- gg_calendar(z, fill = fill)$data
    hr <- d[d$timeframe == "DAYHOUR", ]
    expect_identical(hr$timeslice[!is.na(hr$.fill)],
                     c("WIN_h00", "WIN_h12", "SUM_h12"), label = fill)
    # a band is empty where its segment has no timeslice of positive weight
    se <- d[d$timeframe == "SEASON", ]
    expect_identical(is.na(se$.fill), c(FALSE, TRUE, FALSE, TRUE),
                     label = fill)
    expect_false(is.na(d$.fill[d$timeframe == "ANNUAL"]), label = fill)
  }
  # the geometry is the calendar's: nothing is closed up
  d0 <- gg_calendar(cal)$data
  d <- gg_calendar(z)$data
  expect_identical(d[c("timeslice", "xmin", "xmax")],
                   d0[c("timeslice", "xmin", "xmax")])
  expect_false(anyNA(d0$.fill))
  # with a reference: the gaps of the sample and the rows left out
  win <- filter_calendar(cal, "SEASON", c("WIN", "SUM"))
  wz <- .zero_outside(win, "SEASON", "WIN")
  dr <- gg_calendar(wz)$data
  sr <- dr[dr$timeframe == "SEASON", ]
  expect_identical(is.na(sr$.fill), c(FALSE, TRUE, TRUE, TRUE))
})
