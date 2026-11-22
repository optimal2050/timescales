# =========================================================================== #
# Weight 0: a timeslice kept in the calendar and left out of the sample. It
# stands for nothing (`total` 0), so coverage, recasts and shares pass it by.
# =========================================================================== #

# @covers calendar_coverage depth=U

# `cal` with the weight of the rows outside `keep` (members of `timeframe`)
# set to 0
.zero_outside <- function(cal, timeframe, keep) {
  lt <- calendar_leaftable(cal)
  lt$weight[!lt[[timeframe]] %in% keep] <- 0
  meta <- S7::prop(cal, "meta")
  # a subset records the fraction of its parent it stands for
  if (!is.null(meta[["coverage"]])) {
    meta$coverage[["total"]] <-
      sum(lt$share * lt$width * lt$weight) / meta$parent_totals[["total"]]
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
  keep <- !names(lt) %in% c("weight", "total")
  expect_identical(lt[keep], calendar_leaftable(cal)[keep])
  expect_identical(sum(lt$weight == 0), 72L)
  expect_identical(lt$total[lt$weight == 0], rep(0, 72))
  # the year the calendar was built for is still the whole one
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
    "weight` must be >= 0.*WIN_h00")
  # what is left may not stand for more than the calendar was built for
  more <- calendar_leaftable(z)
  more$weight[1] <- 1e4
  expect_error(
    Calendar(leaftable = more, timeframes = S7::prop(cal, "timeframes"),
             members = S7::prop(cal, "members"), meta = S7::prop(cal, "meta")),
    "year_fraction")
})

test_that("coverage counts the timeslices of positive weight", {
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "SEASON", "WIN")
  expect_equal(calendar_coverage(z), c(total = 90 / 365))
  expect_equal(calendar_coverage(z, "total"), 90 / 365)
  # the same as the subset that drops the rows
  win <- filter_calendar(cal, "SEASON", "WIN")
  expect_equal(calendar_coverage(z), calendar_coverage(win))
  # a subset with a row left out: a fraction of the root parent
  wz <- .zero_outside(win, "HOUR", setdiff(calendar_timeslices(win),
                                           "WIN_h00"))
  expect_equal(calendar_coverage(wz, "total"), 90 * 23 / 8760)
  # zero weights in a subset whose recorded coverage is not updated
  wl <- calendar_leaftable(win)
  wl$weight[1] <- 0
  expect_error(
    Calendar(leaftable = wl, timeframes = S7::prop(win, "timeframes"),
             members = S7::prop(win, "members"), meta = S7::prop(win, "meta")),
    "does not match the leaftable")
  # none left out, none counted out
  expect_identical(calendar_coverage(cal), c(total = 1))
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
  expect_equal(s$coverage[["total"]], 90 / 365)
  expect_identical(s$year_fraction, 1)
  out <- capture.output(print(s))
  expect_true(any(grepl("left out: +72 of 96 timeslices \\(weight 0\\)",
                        out)))
  expect_true(any(grepl("SAMPLED: +24.7% of the year", out)))
})

test_that("the rows left out are dropped with filter_calendar()", {
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "SEASON", "WIN")
  lt <- calendar_leaftable(z)
  sub <- filter_calendar(z, "HOUR", lt$HOUR[lt$weight > 0])
  expect_identical(calendar_leaftable(sub),
                   calendar_leaftable(filter_calendar(cal, "SEASON", "WIN")))
  expect_identical(summary(sub)$n_left_out, 0L)
  # what was kept is all of what the calendar stood for
  expect_equal(calendar_coverage(sub, "total"), 1)
  expect_equal(S7::prop(sub, "meta")$year_fraction, 90 / 365)
  # the source is the calendar as given, zero weights included
  src <- calendar_source(sub)
  expect_identical(calendar_leaftable(src), lt)
  expect_identical(calendar_source(sub, record = TRUE)$id, calendar_id(z))
})

test_that("datetimes still match a timeslice left out", {
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "SEASON", "WIN")
  dtm <- as.POSIXct(c("2021-01-15 07:00:00", "2021-07-15 18:00:00"),
                    tz = "UTC")
  expect_identical(dtm2tsl(dtm, z), dtm2tsl(dtm, cal))
  expect_identical(dtm2tsl(dtm, z), c("WIN_h07", "SUM_h18"))
  expect_identical(expand_calendar(z, 2021), expand_calendar(cal, 2021))
  expect_identical(calendar_next(z), calendar_next(cal))
  x <- data.frame(timeslice = calendar_timeslices(cal), v = seq_len(96))
  # the weights are attached as they are
  j <- join_calendar(x, z, key = "timeslice", meta = TRUE)
  expect_identical(sum(j[["s4_h24.weight"]] == 0), 72L)
  expect_identical(sum(j[["s4_h24.total"]] == 0), 72L)
})

test_that("recasts and shares pass a timeslice left out by", {
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "SEASON", "WIN")
  win <- filter_calendar(cal, "SEASON", "WIN")
  x <- data.frame(timeslice = calendar_timeslices(cal), v = seq_len(96))
  xw <- x[1:24, ]
  # a weighted mean is the one of the sample: winter alone
  got <- recast_calendar(x, z, "ANNUAL", year = 2021, rule = "weighted_mean")
  ref <- recast_calendar(xw, win, "ANNUAL", year = 2021,
                         rule = "weighted_mean")
  expect_equal(got$v, ref$v)
  expect_equal(got$v, mean(1:24))
  expect_false(isTRUE(all.equal(
    got$v,
    recast_calendar(x, cal, "ANNUAL", year = 2021, rule = "weighted_mean")$v)))
  # between calendars as well
  gq <- recast_calendar(x, z, calendar("q4"), year = 2021,
                        rule = "weighted_mean")
  rq <- recast_calendar(xw, win, calendar("q4"), year = 2021,
                        rule = "weighted_mean", na_action = "keep")
  expect_equal(gq$v[gq$timeslice == "Q1"], rq$v[rq$timeslice == "Q1"])
  # a timeslice left out is no part of the crosswalk, whatever the rule: a
  # value supplied for it is not read, and none is expected
  for (rule in c("sum", "mean")) {
    ref <- recast_calendar(xw, win, "ANNUAL", year = 2021, rule = rule)$v
    expect_equal(recast_calendar(x, z, "ANNUAL", year = 2021, rule = rule)$v,
                 ref, label = rule)
    expect_no_warning(
      got <- recast_calendar(xw, z, "ANNUAL", year = 2021, rule = rule))
    expect_equal(got$v, ref, label = rule)
  }
  expect_equal(recast_calendar(xw, z, "ANNUAL", year = 2021, rule = "sum")$v,
               sum(1:24))
  mb <- calendar_map_between(z, calendar("q4"), year = 2021)
  expect_true(all(startsWith(mb$s4_h24, "WIN_")))
  # a season with nothing kept has share 0
  sh <- calendar_share(z, "SEASON")
  expect_equal(sh$share, c(1, 0, 0, 0))
  expect_equal(calendar_share(z, "HOUR")$share[1:24], rep(1 / 24, 24))
  # the crosswalk gives it no weight
  m <- calendar_map(z, "HOUR", "SEASON")
  expect_equal(sum(m$w[m$SEASON != "WIN"]), 0)
  full <- calendar_map(cal, "HOUR", "SEASON")
  expect_equal(m$w[m$SEASON == "WIN"],
               full$w[match(m$HOUR[m$SEASON == "WIN"], full$HOUR)])
  # a coarser calendar: winter is itself, the other seasons are left out
  p <- prune_calendar(z, "SEASON")
  pl <- calendar_leaftable(p)
  expect_equal(pl$total, c(90 / 365, 0, 0, 0))
  expect_identical(pl$weight, c(1, 0, 0, 0))
  expect_equal(pl$share, c(90 / 365, rep(24 / 8760, 3)))
  expect_equal(calendar_coverage(p, "total"), 90 / 365)
  expect_error(nestedscales::prune_scale(z, "SEASON"), "prune_calendar")
  # a season kept in part shrinks to what is kept
  part <- .zero_outside(cal, "HOUR", setdiff(calendar_timeslices(cal),
                                             "WIN_h00"))
  pp <- calendar_leaftable(prune_calendar(part, "SEASON"))
  expect_equal(pp$total[1], 90 * 23 / 8760)
  expect_identical(pp$weight, rep(1, 4))
})

test_that("a calendar without zero weights is unaffected", {
  stored <- fx_invariance_stored()
  for (id in c("s4_h24", "s4_hp3")) {
    expect_equal(suppressWarnings(fx_invariance(id)), stored$calendars[[id]],
                 tolerance = 1e-12, label = id)
  }
})

test_that("the icicle draws the timeslices left out empty", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("s4_h24")
  z <- .zero_outside(cal, "HOUR", c("WIN_h00", "WIN_h12", "SUM_h12"))
  for (fill in c("order", "total", "share", "width", "weight")) {
    d <- gg_calendar(z, fill = fill)$data
    hr <- d[d$timeframe == "HOUR", ]
    expect_identical(hr$timeslice[!is.na(hr$.fill)],
                     c("WIN_h00", "WIN_h12", "SUM_h12"), label = fill)
    # a band is empty where its segment has no timeslice of positive weight
    se <- d[d$timeframe == "SEASON", ]
    expect_identical(is.na(se$.fill), c(FALSE, TRUE, FALSE, TRUE),
                     label = fill)
    expect_false(is.na(d$.fill[d$timeframe == "ANNUAL"]), label = fill)
  }
  # every timeslice keeps a place, so the gaps show: a timeslice left out
  # is drawn one cycle long
  d <- calendar_layout(z)
  hr <- d[d$timeframe == "HOUR", ]
  expect_true(all(hr$xmax > hr$xmin))
  expect_equal(max(d$xmax), 1)
  gap <- hr$xmax[2] - hr$xmin[2]
  expect_equal((hr$xmax[1] - hr$xmin[1]) / gap, 90)
  expect_false(anyNA(gg_calendar(cal)$data$.fill))
  # with a reference: the gaps of the sample and the rows left out
  two <- filter_calendar(cal, "SEASON", c("WIN", "SUM"))
  wz <- .zero_outside(two, "SEASON", "WIN")
  dr <- gg_calendar(wz)$data
  sr <- dr[dr$timeframe == "SEASON", ]
  expect_identical(is.na(sr$.fill), c(FALSE, TRUE, TRUE, TRUE))
})
