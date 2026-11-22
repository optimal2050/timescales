# =========================================================================== #
# The generic functions of nestedscales applied to a Calendar agree with the
# functions of this package: both read the members from the timeframe
# columns.
# =========================================================================== #

test_that("members, shares and navigation agree", {
  for (id in c("m12_h24", "m12_md365_h24", "s4_hp3", "m12")) {
    cal <- calendar(id)
    tfs <- calendar_timeframes(cal)
    for (tf in tfs) {
      expect_identical(nestedscales::scale_members(cal, tf),
                       calendar_timeslices(cal, tf), label = paste(id, tf))
      expect_identical(
        nestedscales::scale_share(cal, tf, weight = "total")[c(tf, "share")],
        calendar_share(cal, tf), label = paste(id, tf))
    }
    expect_identical(nestedscales::scale_members(cal),
                     calendar_timeslices(cal, tfs[length(tfs)]), label = id)
    expect_setequal(nestedscales::scale_members(cal), calendar_timeslices(cal))
    expect_identical(nestedscales::scale_leaf_frame(cal), tfs[length(tfs)])
    expect_identical(nestedscales::scale_leaf_column(cal), tfs[length(tfs)])
    expect_identical(nestedscales::scale_frames(cal), tfs)
    if (length(tfs) > 1L) {
      expect_true(nestedscales::scale_nests(cal, tfs[1], tfs[length(tfs)]),
                  label = id)
    }
  }
  cal <- calendar("m12_h24")
  expect_length(nestedscales::scale_members(cal, "HOUR"), 288L)
  expect_identical(nestedscales::scale_children(cal, "MONTH", "m02"),
                   calendar_children(cal, "MONTH", "m02"))
  expect_identical(nestedscales::scale_parents(cal, "HOUR", "m02_h05"),
                   calendar_parents(cal, "HOUR", "m02_h05"))
  expect_identical(nestedscales::scale_parents(cal, "HOUR", "m02_h05"),
                   "m02")
})

test_that("recast_scale() to a timeframe gives one row per member", {
  cal <- calendar("m12_h24")
  x <- data.frame(timeslice = calendar_timeslices(cal), v = as.numeric(1:288))
  # up: the hours of each month
  a <- as.data.frame(nestedscales::recast_scale(
    x, cal, source = "HOUR", target = "MONTH", key = "timeslice",
    rule = "sum"))
  b <- recast_calendar(x, cal, "MONTH", year = 2021, rule = "sum")
  expect_identical(nrow(a), 12L)
  expect_setequal(as.character(a[[1]]), b$timeslice)
  expect_equal(a$v[match(b$timeslice, as.character(a[[1]]))], b$v,
               tolerance = 1e-12)
  # down: every month onto its 24 hours, 288 rows
  d <- as.data.frame(nestedscales::recast_scale(
    b, cal, source = "MONTH", target = "HOUR", key = "timeslice",
    rule = "mean"))
  expect_identical(nrow(d), 288L)
  expect_setequal(as.character(d[[1]]), calendar_timeslices(cal))
  e <- recast_calendar(b, prune_calendar(cal, "MONTH"), cal, year = 2021,
                       rule = "mean")
  expect_equal(d$v[match(e$timeslice, as.character(d[[1]]))], e$v,
               tolerance = 1e-12)
})

test_that("prune_scale() and filter_scale() return the same calendars", {
  cal <- calendar("m12_md365_h24")
  for (tf in c("MONTH", "MDAY")) {
    a <- nestedscales::prune_scale(cal, tf)
    b <- prune_calendar(cal, tf)
    expect_no_error(S7::validate(a))
    expect_identical(calendar_leaftable(a), calendar_leaftable(b), label = tf)
    expect_identical(S7::prop(a, "members"), S7::prop(b, "members"))
    expect_identical(S7::prop(a, "leaf"), tf)
    expect_identical(calendar_id(a), calendar_id(b), label = tf)
    expect_identical(S7::prop(a, "meta")$tokens, S7::prop(b, "meta")$tokens)
  }
  f1 <- nestedscales::filter_scale(cal, "MDAY", c("m02_d01", "m02_d02"))
  f2 <- filter_calendar(cal, "MDAY", c("m02_d01", "m02_d02"))
  expect_identical(calendar_leaftable(f1), calendar_leaftable(f2))
  expect_identical(S7::prop(f1, "members"), S7::prop(f2, "members"))
})

test_that("scale_tree() and scale_id() see the leaf on the finest timeframe", {
  skip_if(is.null(.ns_fun("scale_tree")))
  cal <- calendar("m12_h24")
  expect_identical(nestedscales::scale_id(cal), calendar_id(cal))
  tr <- nestedscales::scale_tree(cal)
  cols <- tr$part[tr$parent == "leaftable"]
  expect_setequal(cols, c("MONTH", "HOUR", "share", "width", "weight",
                          "total"))
})
