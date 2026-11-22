# =========================================================================== #
# Calendars saved under the earlier layout: bare labels in the timeframe
# columns and a separate `timeslice` column. The fixtures were saved from the
# shipped dataset before it was rebuilt (m12_h24, m12_md365) and from a
# filter of it (four days of d365_h24); they also carry the earlier class
# definition, with the leaf column stored as `key`. Like every stored form
# before the present one, they hold the part of the year of a timeslice in
# `share` and that part in hours in `weight`.
# =========================================================================== #

# @covers upgrade_calendar depth=U

test_that("the fixtures are in the earlier layout", {
  for (nm in c("m12_h24", "m12_md365", "sampled")) {
    old <- fx_old_form(nm)
    expect_true(.is_old_layout(old), label = nm)
    lt <- attr(old, "leaftable", exact = TRUE)
    expect_true("timeslice" %in% names(lt), label = nm)
  }
  expect_identical(attr(fx_old_form("m12_h24"), "leaftable")$HOUR[1:2],
                   c("h00", "h01"))
})

test_that("upgrade_calendar() gives the current layout, row for row", {
  for (nm in c("m12_h24", "m12_md365", "sampled")) {
    old <- fx_old_form(nm)
    olt <- attr(old, "leaftable", exact = TRUE)
    up <- upgrade_calendar(old)
    expect_false(.is_old_layout(up), label = nm)
    expect_no_error(S7::validate(up))
    lt <- calendar_leaftable(up)
    tfs <- calendar_timeframes(up)
    otfs <- attr(old, "frames", exact = TRUE)
    expect_identical(tfs, otfs, label = nm)
    expect_false("timeslice" %in% names(lt), label = nm)
    # the leaf ids are the former `timeslice` values
    expect_identical(lt[[tfs[length(tfs)]]], olt$timeslice, label = nm)
    expect_identical(calendar_timeslices(up), olt$timeslice, label = nm)
    # the part of the year of every timeslice is the stored one
    expect_equal(lt$total, olt$share, tolerance = 1e-14, label = nm)
    expect_equal(lt$total, lt$share * lt$width * lt$weight, label = nm)
    # the former columns are the token labels
    for (i in seq_along(tfs)) {
      expect_identical(.token_labels(up, tfs[i]),
                       as.character(olt[[otfs[i]]]),
                       label = paste(nm, tfs[i]))
    }
    expect_identical(S7::prop(up, "meta")$name,
                     attr(old, "meta", exact = TRUE)$name)
    # a current calendar is returned as it is
    expect_identical(upgrade_calendar(up), up)
  }
  expect_identical(calendar_leaftable(upgrade_calendar(fx_old_form("m12_h24"))),
                   calendar_leaftable(calendar("m12_h24")))
  expect_identical(
    calendar_leaftable(upgrade_calendar(fx_old_form("m12_md365"))),
    calendar_leaftable(calendar("m12_md365")))
  expect_error(upgrade_calendar(data.frame()), "Calendar")
})

test_that("an old-form sample upgrades to the sample of the current parent", {
  up <- upgrade_calendar(fx_old_form("sampled"))
  new <- filter_calendar(calendar("d365_h24"), "YDAY",
                         c("d015", "d105", "d196", "d288"))
  expect_identical(calendar_leaftable(up), calendar_leaftable(new))
  expect_identical(S7::prop(up, "members"), S7::prop(new, "members"))
  expect_identical(calendar_id(up), calendar_id(new))
  expect_equal(calendar_coverage(up), calendar_coverage(new))
})

test_that("every function takes an old-form calendar as it is", {
  old <- fx_old_form("m12_h24")
  new <- calendar("m12_h24")
  ts <- calendar_timeslices(new)
  x <- data.frame(timeslice = ts, v = seq_along(ts))

  # queries and navigation
  expect_output(print(old), "HOUR \\(288\\)")
  expect_identical(format(old), format(new))
  expect_equal(summary(old), summary(upgrade_calendar(old)))
  expect_equal(summary(old)$timeframes, c(MONTH = 12L, HOUR = 288L))
  expect_identical(names(old), names(new))
  expect_identical(as.data.frame(old), as.data.frame(new))
  expect_identical(calendar_timeframes(old), calendar_timeframes(new))
  expect_identical(calendar_rank(old, "HOUR"), 2L)
  expect_identical(calendar_timeslices(old), ts)
  expect_identical(calendar_timeslices(old, "HOUR"), ts)
  expect_identical(calendar_leaftable(old), calendar_leaftable(new))
  expect_identical(calendar_id(old), calendar_id(new))
  expect_identical(calendar_tree(old)$part, calendar_tree(new)$part)
  expect_identical(calendar_family(old), calendar_family(new))
  expect_identical(calendar_ancestry(old), calendar_ancestry(new))
  expect_identical(calendar_children(old, "MONTH", "m02"),
                   calendar_children(new, "MONTH", "m02"))
  expect_identical(calendar_parents(old, "HOUR", token = "h05"),
                   calendar_parents(new, "HOUR", token = "h05"))
  expect_identical(calendar_descendants(old, "MONTH", "m02"),
                   calendar_descendants(new, "MONTH", "m02"))
  expect_identical(calendar_ancestors(old, "HOUR", "m02_h05"),
                   calendar_ancestors(new, "HOUR", "m02_h05"))
  expect_identical(calendar_share(old, "HOUR"),
                   calendar_share(new, "HOUR"))
  expect_identical(calendar_next(old, within = "MONTH"),
                   calendar_next(new, within = "MONTH"))
  expect_identical(calendar_coverage(old), calendar_coverage(new))
  expect_identical(calendar_layout(old), calendar_layout(new))

  # transforms
  expect_identical(
    calendar_leaftable(filter_calendar(old, "HOUR", token = "h00")),
    calendar_leaftable(filter_calendar(new, "HOUR", token = "h00")))
  expect_identical(calendar_leaftable(old["MONTH", "m01"]),
                   calendar_leaftable(new["MONTH", "m01"]))
  expect_identical(calendar_leaftable(prune_calendar(old, "MONTH")),
                   calendar_leaftable(prune_calendar(new, "MONTH")))

  # datetimes and conversions
  dtm <- as.POSIXct(c("2021-01-15 05:00", "2021-07-04 23:00"), tz = "UTC")
  expect_identical(datetime_to_timeslice(dtm, old),
                   datetime_to_timeslice(dtm, new))
  expect_identical(dtm2tsl(dtm, old), dtm2tsl(dtm, new))
  expect_identical(expand_calendar(old, 2021), expand_calendar(new, 2021))
  expect_identical(tsl2hour(ts, old), tsl2hour(ts, new))
  expect_identical(tsl2month(ts, old), tsl2month(ts, new))
  expect_identical(tsl2dtm(ts[1:30], old, year = 2021),
                   tsl2dtm(ts[1:30], new, year = 2021))
  expect_identical(
    as_timeframe(c(0, 5), "HOUR", format = "token", calendar = old),
    c("h00", "h05"))

  # maps, recasts, joins
  expect_identical(calendar_map(old, "MONTH", "HOUR"),
                   calendar_map(new, "MONTH", "HOUR"))
  clear_calendar_maps()
  expect_identical(calendar_map_between(old, calendar("q4"), year = 2021),
                   calendar_map_between(new, calendar("q4"), year = 2021))
  for (target in list("MONTH", "ANNUAL", calendar("q4"))) {
    expect_identical(
      recast_calendar(x, old, target, year = 2021, rule = "sum"),
      recast_calendar(x, new, target, year = 2021, rule = "sum"))
  }
  xq <- data.frame(timeslice = calendar_timeslices(calendar("q4_h24")), v = 1)
  expect_identical(
    recast_calendar(xq, calendar("q4_h24"), old, year = 2021, rule = "mean"),
    recast_calendar(xq, calendar("q4_h24"), new, year = 2021, rule = "mean"))
  g <- recast_to_datetime(x, new, year = 2021, rule = "sum")
  expect_identical(recast_to_datetime(x, old, year = 2021, rule = "sum"), g)
  expect_identical(recast_from_datetime(g, old, rule = "sum"),
                   recast_from_datetime(g, new, rule = "sum"))
  expect_identical(
    join_calendar(x, old, timeframes = TRUE, meta = TRUE, tokens = TRUE),
    join_calendar(x, new, timeframes = TRUE, meta = TRUE, tokens = TRUE))
})

test_that("the plots and the wall take an old-form calendar", {
  skip_if_not_installed("ggplot2")
  old <- fx_old_form("m12_md365")
  new <- calendar("m12_md365")
  expect_identical(calendar_weekdays(old, 2021), calendar_weekdays(new, 2021))
  expect_identical(calendar_wall_layout(old, 2021),
                   calendar_wall_layout(new, 2021))
  for (type in c("icicle", "stack", "heatmap")) {
    expect_identical(
      ggplot2::ggplot_build(gg_calendar(old, type = type))$data[[1]],
      ggplot2::ggplot_build(gg_calendar(new, type = type))$data[[1]],
      label = type)
  }
  expect_s3_class(gg_calendar(old, type = "wall", year = 2021), "ggplot")
  expect_s3_class(ggplot2::autoplot(old), "ggplot")
  x <- data.frame(timeslice = calendar_timeslices(new), v = 1:365)
  p <- ggplot2::ggplot(x) + geom_calendar_tile(calendar = old, z = "v")
  expect_identical(nrow(ggplot2::ggplot_build(p)$data[[1]]), 365L)
})

test_that("an old-form object with custom timeslice names keeps its labels", {
  old <- fx_old_form("m12_h24")
  lt <- attr(old, "leaftable", exact = TRUE)
  lt$timeslice <- sprintf("s%03d", seq_len(nrow(lt)))
  attr(old, "leaftable") <- lt
  up <- upgrade_calendar(old)
  expect_identical(calendar_timeslices(up), lt$timeslice)
  expect_identical(.token_labels(up, "HOUR"), lt$HOUR)
  expect_identical(tsl2hour(lt$timeslice, up), rep(0:23, 12))
  expect_identical(
    datetime_to_timeslice(as.POSIXct("2021-02-01 01:00", tz = "UTC"), up),
    "s026")
  expect_identical(calendar_timeslices(prune_calendar(up, "MONTH")),
                   sprintf("m%02d", 1:12))
})

test_that("member tables of an old-form object are re-keyed to the members", {
  old <- fx_old_form("m12_h24")
  tab <- S7::prop(nestedscales::attach_attributes_scale(
    calendar("m12"),
    data.frame(frame = "MONTH", member = "m01", attribute = "tariff",
               value = 2, kind = "property", unit_of_measure = "EUR",
               source = "test")), "attributes")
  tab <- rbind(tab, tab)
  tab$frame[2] <- "HOUR"
  tab$member[2] <- "h05"
  attr(old, "attributes") <- tab
  got <- S7::prop(upgrade_calendar(old), "attributes")
  # the month row stays; the hour label becomes the member of every month
  expect_identical(got$member, c("m01", sprintf("m%02d_h05", 1:12)))
  expect_identical(got$frame, c("MONTH", rep("HOUR", 12)))
  expect_equal(got$value, rep(2, 13))
})

# --------------------------------------------------------------------------- #
# Calendars stored while the hours of an average day were named HOUR

test_that("the fixtures name the hours of an average day HOUR", {
  for (nm in c("s4_h24", "m12_h24-subset", "d365_h24-subset")) {
    old <- fx_hour_form(nm)
    expect_false(.is_old_layout(old), label = nm)
    expect_true("HOUR" %in% attr(old, "frames", exact = TRUE), label = nm)
    expect_null(attr(old, "meta", exact = TRUE)[["source"]], label = nm)
  }
  # no `total`: the arrangement that kept the part of the year in `share`
  for (nm in c("s4_h24", "m12_h24-subset", "d365_h24-subset")) {
    expect_true(.needs_upgrade(fx_hour_form(nm)), label = nm)
  }
  expect_false(.needs_upgrade(calendar("s4_h24")))
})

test_that("a stored average-day calendar is stated as hours that repeat", {
  old <- fx_hour_form("s4_h24")
  olt <- attr(old, "leaftable", exact = TRUE)
  ometa <- attr(old, "meta", exact = TRUE)
  up <- upgrade_calendar(old)
  expect_no_error(S7::validate(up))
  expect_identical(calendar_timeframes(up), c("SEASON", "HOUR"))
  expect_identical(S7::prop(up, "leaf"), "HOUR")
  lt <- calendar_leaftable(up)
  expect_identical(names(lt),
                   c("SEASON", "HOUR", "share", "width", "weight", "total"))
  # the members are the stored ones; the part of the year the stored table
  # kept in `share` is one hour times the days of the season
  expect_identical(lt[c("SEASON", "HOUR")], olt[c("SEASON", "HOUR")])
  expect_equal(lt$total, olt$share, tolerance = 1e-14)
  expect_equal(lt$share, rep(1 / 8760, 96))
  expect_identical(lt$width, rep(1, 96))
  expect_identical(lt$weight, rep(c(90, 92, 92, 91), each = 24))
  expect_identical(S7::prop(up, "members"),
                   attr(old, "members", exact = TRUE))
  # the metadata is the stored one, with the unit and the one weight
  meta <- S7::prop(up, "meta")
  expect_identical(meta$tokens, c(SEASON = "s4", HOUR = "h24"))
  expect_identical(meta$units, c(HOUR = 1))
  expect_identical(meta$weights, "total")
  expect_identical(meta$default_weight, "total")
  rest <- setdiff(names(ometa), c("coverage_class", "weights",
                                  "default_weight"))
  expect_identical(meta[rest], ometa[rest])
  # the coverage class stored as `representative` is `averaged`
  expect_identical(ometa$coverage_class, "representative")
  expect_identical(meta$coverage_class, "averaged")
  expect_null(calendar_source(up))
  # it is the calendar the catalog builds now
  new <- calendar("s4_h24")
  expect_identical(lt, calendar_leaftable(new))
  expect_identical(meta[names(S7::prop(new, "meta"))], S7::prop(new, "meta"))
  expect_identical(calendar_id(up), calendar_id(new))
  expect_identical(upgrade_calendar(up), up)
})

test_that("the functions convert a stored average-day calendar on entry", {
  old <- fx_hour_form("s4_h24")
  new <- calendar("s4_h24")
  ts <- calendar_timeslices(new)
  expect_identical(calendar_timeframes(old), c("SEASON", "HOUR"))
  expect_identical(calendar_timeslices(old, "HOUR"), ts)
  expect_identical(calendar_id(old), calendar_id(new))
  expect_identical(tsl2hour(ts, old), tsl2hour(ts, new))
  expect_identical(expand_calendar(old, 2021), expand_calendar(new, 2021))
  expect_output(print(old), "HOUR \\(96\\) \\[token: h24, unit: 1 h\\]")
  x <- data.frame(timeslice = ts, v = seq_along(ts))
  expect_identical(
    recast_calendar(x, old, calendar("m12"), year = 2021, rule = "sum"),
    recast_calendar(x, new, calendar("m12"), year = 2021, rule = "sum"))
  expect_identical(
    join_calendar(x, old, timeframes = TRUE, tokens = TRUE, meta = TRUE),
    join_calendar(x, new, timeframes = TRUE, tokens = TRUE, meta = TRUE))
  f <- filter_calendar(old, "HOUR", token = "h00")
  expect_identical(calendar_leaftable(f),
                   calendar_leaftable(filter_calendar(new, "HOUR",
                                                      token = "h00")))
})

test_that("a stored subset is converted by rule and left without a source", {
  old <- fx_hour_form("m12_h24-subset")
  up <- upgrade_calendar(old)
  new <- filter_calendar(calendar("m12_h24"), "MONTH", c("m01", "m07"))
  expect_identical(calendar_timeframes(up), c("MONTH", "HOUR"))
  expect_identical(calendar_leaftable(up), calendar_leaftable(new))
  expect_identical(calendar_id(up), calendar_id(new))
  expect_equal(calendar_coverage(up), calendar_coverage(new))
  expect_null(calendar_source(up))
  expect_identical(S7::prop(up, "meta")$parent_name, "m12_h24")
  # the coverage of the stored subset is re-keyed to the one weight
  expect_identical(names(S7::prop(up, "meta")[["coverage"]]), "total")
  expect_identical(names(S7::prop(up, "meta")[["parent_totals"]]), "total")
  expect_equal(calendar_coverage(up, "total"), 62 / 365)
  # dated hours: each is its own hour, once
  d <- fx_hour_form("d365_h24-subset")
  dlt <- attr(d, "leaftable", exact = TRUE)
  ult <- calendar_leaftable(upgrade_calendar(d))
  expect_identical(ult[c("YDAY", "HOUR")], dlt[c("YDAY", "HOUR")])
  expect_equal(ult$share, dlt$share)
  expect_identical(unique(ult$width), 1)
  expect_identical(unique(ult$weight), 1)
  expect_identical(calendar_timeframes(d), c("YDAY", "HOUR"))
  expect_null(calendar_source(d))
  expect_identical(
    calendar_leaftable(d),
    calendar_leaftable(filter_calendar(calendar("d365_h24"), "YDAY",
                                       c("d015", "d196"))))
  expect_equal(as.character(tsl2dtm("d196_h12", d, year = 2021)),
               "2021-07-15 12:00:00")
})
