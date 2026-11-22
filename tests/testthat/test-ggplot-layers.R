# join_calendar (no ggplot2 needed; full coverage lives in test-join.R) -------

test_that("join_calendar attaches the calendar-named label + prefixed cols", {
  cal <- calendar("m12_h24")
  x <- data.frame(timeslice = calendar_timeslices(cal), v = 1)
  j <- join_calendar(x, cal, timeframes = TRUE, meta = TRUE)
  expect_named(j, c("timeslice", "v", "m12_h24",
                    "m12_h24.MONTH", "m12_h24.HOUR",
                    "m12_h24.share", "m12_h24.width", "m12_h24.weight",
                    "m12_h24.total"))
  expect_true(is.factor(j$m12_h24.MONTH))
  expect_equal(levels(j$m12_h24.MONTH), sprintf("m%02d", 1:12))
  expect_equal(sum(j$m12_h24.total), 1, tolerance = 1e-9)
})

test_that("join_calendar warns on unknown keys and errors on no match", {
  cal <- calendar("m12")
  x <- data.frame(timeslice = c("m01", "nope"), v = 1:2)
  expect_warning(j <- join_calendar(x, cal, timeframes = "MONTH"),
                 "not timeslices")
  expect_true(is.na(j$m12.MONTH[2]))
  expect_error(join_calendar(data.frame(timeslice = "zzz", v = 1), cal),
               "no rows")
})

test_that("join_calendar subsets timeframes and validates names", {
  cal <- calendar("m12_h24")
  x <- data.frame(timeslice = calendar_timeslices(cal), v = 1)
  j <- join_calendar(x, cal, timeframes = "MONTH")
  expect_false("m12_h24.HOUR" %in% names(j))
  expect_error(join_calendar(x, cal, timeframes = "YDAY"),
               "not timeframes")
})

# geoms ------------------------------------------------------------------------

test_that("geom_calendar aggregates datetime data into tiles", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("m12_h24")
  t <- seq(as.POSIXct("2021-01-01", tz = "UTC"),
           as.POSIXct("2021-12-31 23:00", tz = "UTC"), by = "hour")
  x <- data.frame(t = t, v = 1)
  p <- ggplot2::ggplot(x) +
    geom_calendar(calendar = cal, datetime = "t", z = "v")
  b <- ggplot2::ggplot_build(p)
  expect_equal(nrow(b$data[[1]]), 288L)
})

test_that("geom_calendar_tile works with explicit and plot data", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("q4_h24")
  y <- data.frame(timeslice = calendar_timeslices(cal), v = 1:96)
  p1 <- ggplot2::ggplot(y) + geom_calendar_tile(calendar = cal, z = "v")
  p2 <- ggplot2::ggplot() +
    geom_calendar_tile(calendar = cal, z = "v", data = y)
  expect_equal(nrow(ggplot2::ggplot_build(p1)$data[[1]]), 96L)
  expect_equal(nrow(ggplot2::ggplot_build(p2)$data[[1]]), 96L)
})

test_that("by= preserves facet carriers through aggregation", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("m12")
  y <- rbind(
    data.frame(timeslice = sprintf("m%02d", 1:12), v = 1, g = "A"),
    data.frame(timeslice = sprintf("m%02d", 1:12), v = 2, g = "B")
  )
  p <- ggplot2::ggplot(y) +
    geom_calendar_tile(calendar = cal, z = "v", by = "g") +
    ggplot2::facet_wrap(~g)
  b <- ggplot2::ggplot_build(p)
  expect_equal(nrow(b$data[[1]]), 24L)
  expect_equal(length(unique(b$data[[1]]$PANEL)), 2L)
})

test_that("geoms validate their column arguments", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("m12")
  x <- data.frame(timeslice = sprintf("m%02d", 1:12), v = 1)
  p <- ggplot2::ggplot(x) +
    geom_calendar(calendar = cal, datetime = "nope", z = "v")
  expect_error(ggplot2::ggplot_build(p), "not found")
  p2 <- ggplot2::ggplot(x) +
    geom_calendar(calendar = cal, datetime = "timeslice", z = "v")
  expect_error(ggplot2::ggplot_build(p2), "POSIXct")
})

test_that("theme_calendar returns a theme", {
  skip_if_not_installed("ggplot2")
  expect_s3_class(theme_calendar(), "theme")
})
