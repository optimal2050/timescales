# Timeslice data is matched to a Calendar by its labels alone. A column of
# class "scale_member" (nestedscales::bind_scale()) is read as plain labels.

.bind_scale <- function() {
  get0("bind_scale", envir = asNamespace("nestedscales"), inherits = FALSE)
}

test_that("calendar_id() is the name and a hash of the structure", {
  skip_if(is.null(get0("scale_id", envir = asNamespace("nestedscales"),
                       inherits = FALSE)),
          "the installed nestedscales has no scale_id()")
  cal <- calendar("m12_h24")
  jan <- filter_calendar(cal, "MONTH", "m01")
  id <- calendar_id(cal)
  expect_type(id, "character")
  expect_length(id, 1L)
  expect_match(id, "^m12_h24@")
  expect_identical(calendar_id(calendar("m12_h24")), id)
  expect_false(identical(calendar_id(cal), calendar_id(jan)))
})

test_that("the same labels serve a full calendar and a sampled one", {
  cal <- calendar("m12_h24")
  jan <- filter_calendar(cal, "MONTH", "m01")
  d <- data.frame(timeslice = calendar_timeslices(jan)[1:4], load = 1:4)
  # every label is a timeslice of both calendars
  expect_true(all(d$timeslice %in% calendar_timeslices(cal)))
  expect_silent(suppressWarnings(join_calendar(d, jan, timeframes = "MONTH")))
  expect_equal(tsl2hour(d$timeslice, jan), tsl2hour(d$timeslice, cal))
})

test_that("a scale_member column is read as plain labels", {
  bind <- .bind_scale()
  skip_if(is.null(bind), "the installed nestedscales has no bind_scale()")
  src <- calendar("m12_h24")
  tgt <- calendar("m12")
  jan <- filter_calendar(src, "MONTH", "m01")
  d <- data.frame(timeslice = calendar_timeslices(src),
                  load = seq_along(calendar_timeslices(src)))
  # the data column is `timeslice`; its codes are members of DAYHOUR
  b <- bind(d, src, c(timeslice = "DAYHOUR"))
  expect_s3_class(b$timeslice, "scale_member")

  # recast_calendar(): same result, plain character key
  plain <- recast_calendar(d, src, tgt, year = 2025, rule = "sum")
  out <- recast_calendar(b, src, tgt, year = 2025, rule = "sum")
  expect_identical(class(out$timeslice), "character")
  expect_identical(out$timeslice, plain$timeslice)
  expect_equal(out$load, plain$load)

  # join_calendar(): same result, plain character columns
  jp <- join_calendar(d, src, timeframes = "MONTH")
  jb <- join_calendar(b, src, timeframes = "MONTH")
  expect_identical(class(jb$timeslice), "character")
  expect_identical(class(jb$m12_h24), "character")
  expect_identical(jb, jp)
  # nothing to attach: the data comes back with a plain column
  same <- join_calendar(bind(data.frame(m12_h24 = d$timeslice, load = d$load),
                             src, c(m12_h24 = "DAYHOUR")), src)
  expect_identical(class(same$m12_h24), "character")

  # tsl2hour(): same values
  expect_identical(tsl2hour(b$timeslice, src), tsl2hour(d$timeslice, src))

  # data bound to one calendar, used with another that shares the labels
  dj <- d[d$timeslice %in% calendar_timeslices(jan), ]
  bj <- bind(dj, src, c(timeslice = "DAYHOUR"))
  expect_identical(join_calendar(bj, jan, timeframes = "MONTH"),
                   join_calendar(dj, jan, timeframes = "MONTH"))
  expect_identical(
    recast_calendar(bj, jan, "MONTH", year = 2025, rule = "sum"),
    recast_calendar(dj, jan, "MONTH", year = 2025, rule = "sum"))
  expect_identical(
    recast_to_datetime(bj, jan, year = 2025, rule = "sum"),
    recast_to_datetime(dj, jan, year = 2025, rule = "sum"))
  expect_identical(tsl2hour(bj$timeslice, jan), tsl2hour(dj$timeslice, jan))
  expect_identical(tsl2dtm(bj$timeslice[1:3], jan, year = 2025),
                   tsl2dtm(dj$timeslice[1:3], jan, year = 2025))

  # the input is not modified
  expect_s3_class(b$timeslice, "scale_member")
})

test_that("a scale_member column in a data.table is read as plain labels", {
  bind <- .bind_scale()
  skip_if(is.null(bind), "the installed nestedscales has no bind_scale()")
  skip_if_not_installed("data.table")
  src <- calendar("m12_h24")
  d <- data.table::data.table(
    timeslice = calendar_timeslices(src),
    load = seq_along(calendar_timeslices(src)))
  b <- bind(d, src, c(timeslice = "DAYHOUR"))
  plain <- recast_calendar(d, src, calendar("m12"), year = 2025, rule = "sum")
  out <- recast_calendar(b, src, calendar("m12"), year = 2025, rule = "sum")
  expect_identical(class(out$timeslice), "character")
  expect_equal(out$load, plain$load)
  expect_s3_class(b$timeslice, "scale_member")
})
