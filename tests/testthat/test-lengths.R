# =========================================================================== #
# Share, width and weight: how a leaftable states the length of a timeslice.
#   share  -- one unit of the timeframe, as a fraction of the year
#   width  -- the length of the timeslice, in units
#   weight -- the times it repeats
#   total  -- share x width x weight, derived: the part of the year
# and the units a timeframe may declare (`meta$units`, hours).
# =========================================================================== #

# @covers calendar_width depth=U

.len <- function(id) calendar_leaftable(calendar(id))

test_that("the leaftable holds share, width, weight and the derived total", {
  for (id in calendar_catalog()$id) {
    lt <- .len(id)
    tfs <- calendar_timeframes(calendar(id))
    expect_identical(names(lt), c(tfs, "share", "width", "weight", "total"),
                     label = id)
    expect_identical(lt$total, lt$share * lt$width * lt$weight, label = id)
    expect_equal(sum(lt$total), 1, tolerance = 1e-12, label = id)
    # the shipped dataset is the catalog
    expect_identical(calendar_leaftable(calendars[[id]]), lt, label = id)
    expect_identical(S7::prop(calendars[[id]], "meta"),
                     S7::prop(calendar(id), "meta"), label = id)
  }
  meta <- S7::prop(calendar("m12_h24"), "meta")
  expect_identical(meta$weights, "total")
  expect_identical(meta$default_weight, "total")
})

test_that("the catalog: dated timeslices are their own unit, once", {
  own <- c("d360", "d364", "d365", "d366", "m12", "m12a", "m12_md360",
           "m12_md365", "m12_md366", "q4", "s4", "w52", "w53", "w52_h168",
           "w53_h168", "fy04_m12", "fy04_q4", "fy04_d365")
  for (id in own) {
    lt <- .len(id)
    expect_identical(lt$width, rep(1, nrow(lt)), label = id)
    expect_identical(lt$weight, rep(1, nrow(lt)), label = id)
    expect_identical(lt$total, lt$share, label = id)
    expect_null(S7::prop(calendar(id), "meta")$units, label = id)
  }
  expect_equal(.len("m12")$share,
               c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31) / 365)
  w <- calendar_width(calendar("m12"))
  expect_identical(names(w), c("MONTH", "unit_hours", "width", "weight",
                               "hours"))
  expect_equal(w$unit_hours,
               24 * c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31))
  expect_equal(w$hours, w$unit_hours)
  expect_equal(unique(calendar_width(calendar("d365"))$unit_hours), 24)
  expect_equal(unique(calendar_width(calendar("w52_h168"))$unit_hours), 1)
})

test_that("the catalog: an hour of an average day is one hour that repeats", {
  lt <- .len("s4_h24")
  expect_equal(lt$share, rep(1 / 8760, 96))
  expect_identical(lt$width, rep(1, 96))
  expect_identical(lt$weight, rep(c(90, 92, 92, 91), each = 24))
  w <- calendar_width(calendar("s4_h24"))
  expect_identical(w$HOUR, calendar_timeslices(calendar("s4_h24")))
  expect_identical(w$unit_hours, rep(1, 96))
  expect_equal(w$hours[w$HOUR == "WIN_h12"], 90)
  # a dated hour is the same hour, once
  d <- calendar_width(calendar("d365_h24"))
  expect_identical(unique(d$unit_hours), 1)
  expect_identical(unique(d$width), 1)
  expect_identical(unique(d$weight), 1)
  expect_equal(unique(d$hours), 1)
})

test_that("the catalog: an hour-type block is its hours in a day, repeated", {
  per_day <- c(DAY = 11, PEAK = 4, NIGHT = 9)
  days <- list(hp3 = 365, d365_hp3 = 1, s4_hp3 = c(90, 92, 92, 91),
               q4_hp3 = c(90, 91, 92, 92),
               m12a_hp3 = c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31))
  for (id in names(days)) {
    cal <- calendar(id)
    lt <- calendar_leaftable(cal)
    expect_identical(S7::prop(cal, "meta")$units, c(HOUR = 1), label = id)
    tfs <- calendar_timeframes(cal)
    expect_identical(tfs[length(tfs)], "HOUR", label = id)
    expect_equal(lt$share, rep(1 / 8760, nrow(lt)), tolerance = 1e-14,
                 label = id)
    expect_identical(lt$width,
                     unname(per_day[.token_labels(cal, "HOUR")]),
                     label = id)
    expect_equal(lt$weight, rep(rep(days[[id]], each = 3),
                                length.out = nrow(lt)), label = id)
    expect_identical(calendar_width(cal)$unit_hours, rep(1, nrow(lt)),
                     label = id)
  }
  w <- calendar_width(calendar("s4_hp3"))
  expect_equal(unlist(w[w$HOUR == "WIN_DAY", -1], use.names = FALSE),
               c(1, 11, 90, 990))
  # the blocks follow in their order within a day
  expect_identical(calendar_timeslices(calendar("hp3")),
                   c("DAY", "PEAK", "NIGHT"))
  expect_identical(calendar_timeslices(calendar("s4_hp3"))[1:3],
                   c("WIN_DAY", "WIN_PEAK", "WIN_NIGHT"))
  expect_identical(lengths(.HOUR_BLOCKS), c(DAY = 11L, PEAK = 4L, NIGHT = 9L))
  expect_setequal(unlist(.HOUR_BLOCKS), 0:23)
  expect_null(S7::prop(calendar("s4_hp3"), "meta")$hour_blocks)
})

test_that("the catalog: weekdays and day types are their piece of a week", {
  wd <- .len("wd7")
  expect_equal(wd$share, rep(1 / 365, 7))
  expect_identical(wd$width, rep(1, 7))
  expect_equal(wd$weight, rep(365 / 7, 7))
  expect_equal(calendar_width(calendar("wd7"))$unit_hours, rep(24, 7))
  # a day type is its days of the week as one piece, repeated every week
  wk <- .len("wk2")
  expect_equal(wk$share, c(5, 2) / 365)
  expect_identical(wk$width, c(1, 1))
  expect_equal(wk$weight, rep(365 / 7, 2))
  expect_equal(calendar_width(calendar("wk2"))$unit_hours, c(120, 48))
  expect_null(S7::prop(calendar("wk2"), "meta")$units)
  expect_null(S7::prop(calendar("wd7"), "meta")$units)
})

test_that("width and weight default to 1 and any positive width is valid", {
  tab <- data.frame(PART = c("PEAK", "REST"),
                    share = c(22.5, 8737.5) / 8760)
  cal <- calendar_from_leaftable(tab, "PART", name = "parts")
  lt <- calendar_leaftable(cal)
  expect_identical(lt$width, c(1, 1))
  expect_identical(lt$weight, c(1, 1))
  expect_identical(lt$total, lt$share)
  # a declared width and weight: 90 quarter-hours on one day each
  qh <- data.frame(PART = c("PEAK", "REST"),
                   share = c(0.25, 8737.5) / 8760, weight = c(90, 1))
  q <- calendar_from_leaftable(qh, "PART", name = "parts")
  expect_equal(calendar_leaftable(q)$total, lt$total)
  expect_equal(calendar_width(q)$hours, c(22.5, 8737.5))
  # a fractional width: half a unit
  hw <- data.frame(PART = c("PEAK", "REST"),
                   share = c(45, 8737.5) / 8760, width = c(0.5, 1))
  h <- calendar_from_leaftable(hw, "PART", name = "parts")
  expect_identical(calendar_leaftable(h)$width, c(0.5, 1))
  expect_equal(calendar_leaftable(h)$total, lt$total)
  # a stale `total` is recomputed
  tab$total <- c(0.5, 0.5)
  expect_identical(
    calendar_leaftable(calendar_from_leaftable(tab, "PART"))$total, lt$share)
})

test_that("the three numbers are checked", {
  tab <- function(...) {
    data.frame(PART = c("PEAK", "REST"), share = c(22.5, 8737.5) / 8760, ...)
  }
  expect_error(calendar_from_leaftable(tab(width = c(0, 1)), "PART"),
               "width` must be > 0.*PEAK")
  expect_error(calendar_from_leaftable(tab(width = c(1, -2)), "PART"),
               "width` must be > 0.*REST")
  expect_error(calendar_from_leaftable(tab(weight = c(1, -1)), "PART"),
               "weight` must be >= 0.*REST")
  expect_error(calendar_from_leaftable(tab(width = c(NA, 1)), "PART"),
               "width` must be finite numeric")
  expect_error(calendar_from_leaftable(tab(weight = c(Inf, 1)), "PART"),
               "weight` must be finite numeric")
  expect_error(calendar_from_leaftable(tab(width = c("a", "b")), "PART"),
               "width` must be finite numeric")
  # together the timeslices stand for the year fraction
  expect_error(calendar_from_leaftable(tab(weight = c(2, 1)), "PART"),
               "must equal `meta\\$year_fraction`")
  expect_error(calendar_from_leaftable(tab(width = c(1, 0.5)), "PART"),
               "must equal `meta\\$year_fraction`")
  # the class refuses a total that is not the product
  cal <- calendar("s4_h24")
  lt <- calendar_leaftable(cal)
  lt$total[lt$HOUR == "WIN_h07"] <- 0.5
  expect_error(S7::set_props(cal, leaftable = lt),
               "total` must equal share x width x weight.*WIN_h07")
  # the four columns are not timeframes
  for (nm in c("share", "width", "weight", "total")) {
    d <- data.frame(x = c("a", "b"), share = 0.5)
    names(d)[1] <- nm
    expect_error(calendar_from_leaftable(d, nm), label = nm)
  }
})

test_that("a declared unit and the timeslice's own length are one calendar", {
  days <- c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
  own <- calendar("m12")
  hrs <- calendar_from_leaftable(
    data.frame(MONTH = sprintf("m%02d", 1:12), share = 1 / 8760,
               width = 24 * days),
    "MONTH", name = "m12", units = c(MONTH = 1))
  expect_identical(S7::prop(hrs, "meta")$units, c(MONTH = 1))
  expect_null(S7::prop(own, "meta")$units)
  # the same part of the year, stated two ways
  expect_equal(calendar_leaftable(hrs)$total, calendar_leaftable(own)$total)
  expect_equal(calendar_width(own)$unit_hours, 24 * days)
  expect_identical(calendar_width(hrs)$unit_hours, rep(1, 12))
  expect_equal(calendar_width(hrs)$hours, calendar_width(own)$hours)
  expect_identical(calendar_id(hrs), calendar_id(own))
  # recasts, shares, coverage and the picture are the same
  x <- data.frame(timeslice = sprintf("m%02d", 1:12), v = c(3, 1, 4, 1, 5, 9,
                                                            2, 6, 5, 3, 5, 8))
  for (rule in c("weighted_mean", "mean", "sum")) {
    expect_equal(recast_calendar(x, hrs, calendar("q4"), year = 2021,
                                 rule = rule),
                 recast_calendar(x, own, calendar("q4"), year = 2021,
                                 rule = rule), label = rule)
    expect_equal(recast_calendar(x, hrs, "ANNUAL", year = 2021, rule = rule),
                 recast_calendar(x, own, "ANNUAL", year = 2021, rule = rule),
                 label = rule)
  }
  expect_equal(calendar_share(hrs, "MONTH"), calendar_share(own, "MONTH"))
  expect_equal(calendar_coverage(hrs), calendar_coverage(own))
  lay <- c("timeframe", "timeslice", "xmin", "xmax", "total")
  expect_equal(calendar_layout(hrs)[lay], calendar_layout(own)[lay])
  dtm <- as.POSIXct(c("2021-01-15 07:00:00", "2021-07-15 18:00:00"),
                    tz = "UTC")
  expect_identical(dtm2tsl(dtm, hrs), dtm2tsl(dtm, own))
})

test_that("units are checked and carried", {
  days <- c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
  tab <- data.frame(MONTH = sprintf("m%02d", 1:12), share = 1 / 8760,
                    width = 24 * days)
  # with a unit every share is the unit
  odd <- tab
  odd$share[3] <- 2 / 8760
  odd$width[3] <- 12 * 31
  expect_error(
    calendar_from_leaftable(odd, "MONTH", units = c(MONTH = 1)),
    "`MONTH` must be one unit of it: 1 hour.*timeslice\\(s\\): m03$")
  # a quarter-hour unit
  qh <- tab
  qh$share <- 0.25 / 8760
  qh$width <- 4 * qh$width
  q <- calendar_from_leaftable(qh, "MONTH", units = list(MONTH = 0.25))
  expect_identical(S7::prop(q, "meta")$units, c(MONTH = 0.25))
  expect_identical(calendar_width(q)$unit_hours, rep(0.25, 12))
  expect_equal(calendar_width(q)$hours, 24 * days)
  # what `units` may hold
  own <- data.frame(MONTH = sprintf("m%02d", 1:12), share = days / 365)
  expect_error(calendar_from_leaftable(own, "MONTH", units = c(MONTH = -1)),
               "units` must be positive numbers")
  expect_error(calendar_from_leaftable(own, "MONTH", units = c(1)),
               "units` must be positive numbers")
  expect_error(calendar_from_leaftable(own, "MONTH", units = c(WEEK = 168)),
               "names timeframes the calendar does not hold: WEEK")
  # an hour is one hour, declared or not; another unit for it is refused
  s4 <- calendar("s4_h24")
  expect_identical(.calendar_units(list(), c("SEASON", "HOUR")), c(HOUR = 1))
  meta <- S7::prop(s4, "meta")
  meta$units <- NULL
  bare <- Calendar(leaftable = calendar_leaftable(s4),
                   timeframes = c("SEASON", "HOUR"),
                   members = S7::prop(s4, "members"), meta = meta)
  expect_identical(calendar_width(bare), calendar_width(s4))
  # subsets and coarser calendars keep the units of the timeframes they keep
  expect_identical(
    S7::prop(filter_calendar(s4, "SEASON", "WIN"), "meta")$units,
    c(HOUR = 1))
  expect_null(S7::prop(prune_calendar(s4, "SEASON"), "meta")$units)
  expect_null(S7::prop(nestedscales::prune_scale(s4, "SEASON"), "meta")$units)
  # tokens state them
  register_calendar_token("qh4", "MINUTE", function() {
    data.frame(label = sprintf("q%d", 1:4), share = 0.25)
  }, unit = 0.25)
  on.exit(rm("qh4", envir = .TOKEN_REGISTRY), add = TRUE)
  expect_identical(get_calendar_token("qh4")$unit, 0.25)
  expect_error(register_calendar_token("bad", "MINUTE", function() {
    data.frame(label = "a", share = 1)
  }, unit = 0), "unit` must be a single positive number")
  # print, summary and the tree name the unit
  expect_output(print(s4), "HOUR \\(96\\) \\[token: h24, unit: 1 h\\]")
  expect_output(print(summary(calendar("s4_hp3"))),
                "width range: +4 .. 11 \\(units of 1 h\\)")
  expect_identical(summary(calendar("s4_hp3"))$units, c(HOUR = 1))
  skip_if(is.null(.ns_fun("scale_tree")))
  tr <- calendar_tree(calendar("s4_hp3"))
  expect_match(tr$note[tr$part == "share"], "one unit of HOUR (1 h)",
               fixed = TRUE)
  expect_match(calendar_tree(calendar("m12"))$note[2:6][
    calendar_tree(calendar("m12"))$part[2:6] == "share"],
    "the timeslice's own length", fixed = TRUE)
})

test_that("a subset keeps the three numbers of the rows it keeps", {
  cal <- calendar("s4_hp3")
  lt <- calendar_leaftable(cal)
  win <- filter_calendar(cal, "SEASON", "WIN")
  expect_identical(calendar_leaftable(win), {
    k <- lt[lt$SEASON == "WIN", ]
    rownames(k) <- NULL
    k
  })
  expect_equal(S7::prop(win, "meta")$year_fraction, 90 / 365)
  expect_equal(calendar_coverage(win, "total"), 90 / 365)
  eng <- nestedscales::filter_scale(cal, "SEASON", "WIN")
  expect_identical(nestedscales::scale_leaftable(eng),
                   calendar_leaftable(win))
  expect_equal(S7::prop(eng, "meta")$year_fraction, 90 / 365)
  days <- filter_calendar(calendar("d366_h24"), "YDAY", c("d015", "d196"))
  expect_equal(calendar_width(days)$hours, rep(1, 48))
})

test_that("a merged timeslice is its own unit", {
  # a month of average days is 31 days long, once
  mo <- calendar_leaftable(prune_calendar(calendar("m12_h24"), "MONTH"))
  expect_equal(mo$share, calendar_leaftable(calendar("m12"))$share)
  expect_identical(mo$width, rep(1, 12))
  expect_identical(mo$weight, rep(1, 12))
  expect_equal(mo$total, mo$share)
  # a day of dated hours
  dy <- calendar_leaftable(prune_calendar(calendar("d366_h24"), "YDAY"))
  expect_equal(unique(dy$share), 1 / 366)
  expect_identical(unique(dy$weight), 1)
  an <- calendar_leaftable(prune_calendar(calendar("s4_hp3"), "ANNUAL"))
  expect_equal(c(an$share, an$width, an$weight, an$total), c(1, 1, 1, 1))
  # the shared engine's collapse states the same
  eng <- nestedscales::prune_scale(calendar("m12_h24"), "MONTH")
  expect_no_error(S7::validate(eng))
  expect_equal(nestedscales::scale_leaftable(eng), mo)
  # a timeframe with a unit: the unit, the cycle in units, the repetitions
  mn <- expand.grid(MINUTE = sprintf("min%02d", 0:59),
                    HOUR = sprintf("h%02d", 0:23), stringsAsFactors = FALSE)
  mn$share <- 1 / (60 * 8760)
  mn$weight <- 365
  avg <- calendar_from_leaftable(mn, c("HOUR", "MINUTE"), name = "h24_min60")
  hr <- calendar_leaftable(prune_calendar(avg, "HOUR"))
  expect_equal(hr$share, rep(1 / 8760, 24))
  expect_equal(hr$width, rep(1, 24))
  expect_equal(hr$weight, rep(365, 24))
})

test_that("upgrade_calendar() restates a calendar of the committed forms", {
  for (id in c("s4_h24", "wk2", "wd7", "m12")) {
    old <- fx_dayhour_form(id)
    olt <- attr(old, "leaftable", exact = TRUE)
    expect_true(.needs_upgrade(old), label = id)
    expect_false("total" %in% names(olt), label = id)
    up <- upgrade_calendar(old)
    expect_no_error(S7::validate(up))
    new <- calendar(id)
    # the part of the year of every timeslice is the stored share
    expect_equal(calendar_leaftable(up)$total, olt$share, tolerance = 1e-14,
                 label = id)
    # and the calendar is the one the catalog builds now
    expect_identical(calendar_timeframes(up), calendar_timeframes(new),
                     label = id)
    expect_identical(calendar_leaftable(up), calendar_leaftable(new),
                     label = id)
    expect_identical(S7::prop(up, "members"), S7::prop(new, "members"),
                     label = id)
    nm <- names(S7::prop(new, "meta"))
    expect_identical(S7::prop(up, "meta")[nm], S7::prop(new, "meta"),
                     label = id)
    expect_identical(calendar_id(up), calendar_id(new), label = id)
    expect_identical(upgrade_calendar(up), up, label = id)
    # the functions of the package convert on entry
    expect_identical(calendar_width(old), calendar_width(new), label = id)
    expect_identical(calendar_coverage(old), c(total = 1), label = id)
  }
  expect_identical(attr(fx_dayhour_form("s4_h24"), "frames"),
                   c("SEASON", "DAYHOUR"))
  # a timeslice stored with weight 0 stays left out
  old <- fx_dayhour_form("s4_h24")
  lt <- attr(old, "leaftable", exact = TRUE)
  lt$weight[lt$SEASON != "WIN"] <- 0
  attr(old, "leaftable") <- lt
  up <- calendar_leaftable(upgrade_calendar(old))
  expect_identical(up$weight, rep(c(90, 0, 0, 0), each = 24))
  expect_equal(calendar_coverage(old, "total"), 90 / 365)
  # a subset of the committed form: its coverage is re-keyed
  sub <- fx_dayhour_form("s4_hp3")
  lt <- attr(sub, "leaftable", exact = TRUE)
  keep <- lt$SEASON == "WIN"
  meta <- attr(sub, "meta", exact = TRUE)
  meta$parent_totals <- c(share = 1, weight = 8760)
  meta$coverage <- c(share = 90 / 365, weight = 90 / 365)
  meta$year_fraction <- 90 / 365
  meta$parent_name <- "s4_hp3"
  attr(sub, "leaftable") <- lt[keep, ]
  attr(sub, "members") <- list(SEASON = "WIN",
                               HOURTYPE = lt$HOURTYPE[keep])
  expect_identical(attr(sub, "frames"), c("SEASON", "HOURTYPE"))
  attr(sub, "meta") <- meta
  us <- upgrade_calendar(sub)
  expect_identical(S7::prop(us, "meta")$parent_totals, c(total = 1))
  expect_equal(calendar_coverage(us, "total"), 90 / 365)
  expect_equal(calendar_leaftable(us)$width, c(12, 8, 4))
  expect_equal(calendar_leaftable(us)$weight, c(90, 90, 90))
})

test_that("a stored hour-type calendar keeps its blocks and their hours", {
  for (id in c("s4_hp3", "d365_hp3")) {
    old <- fx_dayhour_form(id)
    olt <- attr(old, "leaftable", exact = TRUE)
    expect_identical(attr(old, "frames")[2], "HOURTYPE", label = id)
    up <- upgrade_calendar(old)
    expect_no_error(S7::validate(up))
    lt <- calendar_leaftable(up)
    # the timeframe is HOUR; members, their order and the part of the year
    # of each are the stored ones
    expect_identical(calendar_timeframes(up)[2], "HOUR", label = id)
    expect_identical(lt$HOUR, olt$HOURTYPE, label = id)
    expect_identical(unname(S7::prop(up, "members")),
                     unname(attr(old, "members")), label = id)
    expect_equal(lt$total, olt$share, tolerance = 1e-14, label = id)
    # no hour is moved: DAY 12, NIGHT 8, PEAK 4, as stored
    expect_equal(lt$share, rep(1 / 8760, nrow(lt)), label = id)
    expect_equal(lt$width, rep(c(12, 8, 4), length.out = nrow(lt)),
                 label = id)
    expect_identical(S7::prop(up, "meta")$hour_blocks, .HOUR_BLOCKS_EARLIER,
                     label = id)
    expect_identical(S7::prop(up, "meta")$units, c(HOUR = 1), label = id)
    expect_identical(upgrade_calendar(up), up, label = id)
  }
  up <- upgrade_calendar(fx_dayhour_form("s4_hp3"))
  new <- calendar("s4_hp3")
  expect_equal(calendar_leaftable(up)$weight, rep(c(90, 92, 92, 91), each = 3))
  # hour 21 is DAY in the stored calendar and NIGHT in the one built now
  dtm <- as.POSIXct(c("2021-01-15 21:00:00", "2021-01-15 22:00:00",
                      "2021-01-15 12:00:00", "2021-01-15 18:00:00"),
                    tz = "UTC")
  expect_identical(dtm2tsl(dtm, up),
                   c("WIN_DAY", "WIN_NIGHT", "WIN_DAY", "WIN_PEAK"))
  expect_identical(dtm2tsl(dtm, new),
                   c("WIN_NIGHT", "WIN_NIGHT", "WIN_DAY", "WIN_PEAK"))
  expect_identical(hour2HOUR(c(21, 22), up), c("DAY", "NIGHT"))
  expect_identical(hour2HOUR(c(21, 22), new), c("NIGHT", "NIGHT"))
  # the stored object answers the same without an explicit upgrade
  expect_identical(dtm2tsl(dtm, fx_dayhour_form("s4_hp3")), dtm2tsl(dtm, up))
  # a subset and a definition file carry the assignment; a calendar pruned
  # above the hours drops it
  win <- filter_calendar(up, "SEASON", "WIN")
  expect_identical(S7::prop(win, "meta")$hour_blocks, .HOUR_BLOCKS_EARLIER)
  expect_null(S7::prop(prune_calendar(up, "SEASON"), "meta")$hour_blocks)
  skip_if_not_installed("jsonlite")
  f <- withr::local_tempfile(fileext = ".json")
  nestedscales::write_scale(up, f)
  back <- nestedscales::read_scale(f)
  expect_identical(S7::prop(back, "meta")$hour_blocks, .HOUR_BLOCKS_EARLIER)
  expect_identical(dtm2tsl(dtm, back), dtm2tsl(dtm, up))
  # written in the stored form, read as the upgraded calendar
  f2 <- withr::local_tempfile(fileext = ".json")
  nestedscales::write_scale(fx_dayhour_form("s4_hp3"), f2)
  back2 <- nestedscales::read_scale(f2)
  expect_equal(calendar_leaftable(back2), calendar_leaftable(up))
  expect_identical(S7::prop(back2, "meta")$hour_blocks, .HOUR_BLOCKS_EARLIER)
})

test_that("a definition file carries the three numbers and the units", {
  skip_if_not_installed("jsonlite")
  for (id in c("s4_h24", "s4_hp3", "wk2", "m12")) {
    cal <- calendar(id)
    f <- withr::local_tempfile(fileext = ".json")
    nestedscales::write_scale(cal, f)
    back <- nestedscales::read_scale(f)
    expect_true(S7::S7_inherits(back, Calendar), label = id)
    expect_equal(calendar_leaftable(back), calendar_leaftable(cal),
                 label = id)
    expect_identical(S7::prop(back, "meta")$units, S7::prop(cal, "meta")$units,
                     label = id)
    expect_identical(calendar_id(back), calendar_id(cal), label = id)
  }
  # separate tables, and a subset with its coverage
  win <- filter_calendar(calendar("s4_hp3"), "SEASON", "WIN")
  d <- withr::local_tempdir()
  nestedscales::write_scale(win, file.path(d, "win.scale"), tables = "csv")
  back <- nestedscales::read_scale(file.path(d, "win.scale"))
  expect_equal(calendar_leaftable(back), calendar_leaftable(win))
  expect_equal(calendar_coverage(back), calendar_coverage(win))
  expect_identical(S7::prop(back, "meta")$units, c(HOUR = 1))
  # a declared unit of another timeframe
  days <- c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
  hrs <- calendar_from_leaftable(
    data.frame(MONTH = sprintf("m%02d", 1:12), share = 1 / 8760,
               width = 24 * days),
    "MONTH", name = "m12h", units = c(MONTH = 1))
  f <- withr::local_tempfile(fileext = ".json")
  nestedscales::write_scale(hrs, f)
  back <- nestedscales::read_scale(f)
  expect_identical(S7::prop(back, "meta")$units, c(MONTH = 1))
  expect_equal(calendar_leaftable(back), calendar_leaftable(hrs))
})

test_that("a definition written in the committed form reads as the present", {
  skip_if_not_installed("jsonlite")
  # the stored objects of that form, written as they are: DAYHOUR, the part
  # of the year in `share`, hours in `weight`
  for (id in c("s4_h24", "m12")) {
    old <- fx_dayhour_form(id)
    f <- withr::local_tempfile(fileext = ".json")
    nestedscales::write_scale(old, f)
    hdr <- jsonlite::fromJSON(f, simplifyVector = FALSE)
    expect_false("total" %in% unlist(hdr$meta$weights), label = id)
    back <- nestedscales::read_scale(f)
    new <- calendar(id)
    expect_identical(calendar_timeframes(back), calendar_timeframes(new),
                     label = id)
    expect_equal(calendar_leaftable(back), calendar_leaftable(new),
                 label = id)
    expect_identical(S7::prop(back, "meta")$units, S7::prop(new, "meta")$units,
                     label = id)
    expect_identical(calendar_id(back), calendar_id(new), label = id)
  }
})

test_that("results do not depend on how the lengths are stated", {
  stored <- fx_invariance_stored()
  for (id in names(stored$calendars)) {
    now <- suppressWarnings(fx_invariance(id))
    expect_equal(now, stored$calendars[[id]], tolerance = 1e-12, label = id)
  }
  for (p in .invariance_pairs) {
    key <- paste(p, collapse = ">")
    now <- suppressWarnings(fx_invariance_pair(p[1], p[2]))
    expect_equal(now, stored$pairs[[key]], tolerance = 1e-12, label = key)
  }
})
