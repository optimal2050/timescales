# The data link: a table bound to a Calendar.

skip_if(is.null(get0("bind_scale", envir = asNamespace("nestedscales"))),
        "the installed nestedscales has no data link")

test_that("binding records which calendar the timeslices are on", {
  cal <- calendar("m12_h24")
  d <- data.frame(timeslice = calendar_timeslices(cal)[1:4], load = 1:4)
  b <- bind_calendar(d, cal)
  ln <- calendar_link(b)
  expect_equal(ln$column, "timeslice")
  expect_equal(ln$frame, "timeslice")
  expect_equal(ln$id, calendar_id(cal))
  expect_equal(nrow(calendar_link(d)), 0L)
  expect_error(bind_calendar(data.frame(timeslice = "nope", load = 1), cal),
               "not")
  # a column under another name
  o <- bind_calendar(data.frame(slice = d$timeslice, load = d$load), cal,
                     c(slice = "timeslice"))
  expect_equal(calendar_link(o)$column, "slice")
})

test_that("the same labels on another calendar are told apart", {
  cal <- calendar("m12_h24")
  jan <- filter_calendar(cal, "MONTH", "m01")
  d <- data.frame(timeslice = calendar_timeslices(jan)[1:4], load = 1:4)
  # every label is a timeslice of both calendars
  expect_true(all(d$timeslice %in% calendar_timeslices(cal)))
  expect_false(identical(calendar_id(cal), calendar_id(jan)))
  b <- bind_calendar(d, cal)
  expect_error(join_calendar(b, jan, timeframes = "MONTH"), "is bound to")
  expect_error(recast_to_timebase(b, jan, year = 2025), "is bound to")
  expect_error(tsl2hour(b$timeslice, jan), "bound to calendar")
  expect_equal(tsl2hour(b$timeslice, cal), tsl2hour(d$timeslice, cal))
  # unbound data is taken on its names, as before
  expect_silent(suppressWarnings(join_calendar(d, jan, timeframes = "MONTH")))
})

test_that("recast_calendar() checks the source and binds to the target", {
  src <- calendar("m12_h24")
  tgt <- calendar("m12")
  d <- data.frame(timeslice = calendar_timeslices(src),
                  load = seq_along(calendar_timeslices(src)))
  plain <- recast_calendar(d, src, tgt, year = 2025, rule = "sum")
  out <- recast_calendar(bind_calendar(d, src), src, tgt, year = 2025,
                         rule = "sum")
  expect_equal(as.character(out$timeslice), plain$timeslice)
  expect_equal(out$load, plain$load)
  expect_equal(calendar_link(out)$id, calendar_id(tgt))
  expect_equal(nrow(calendar_link(plain)), 0L)
  expect_error(
    recast_calendar(bind_calendar(d, src), calendar("d365_h24"), tgt,
                    year = 2025, rule = "sum"),
    "is bound to")

  j <- join_calendar(bind_calendar(d, src), src, timeframes = "MONTH")
  expect_true(all(c("timeslice", "m12_h24") %in% calendar_link(j)$column))
})
