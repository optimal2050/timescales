# calendar_layout() — no ggplot2 required -------------------------------------

test_that("calendar_layout returns the contracted columns and geometry", {
  d <- calendar_layout(calendar("m12_h24"))
  expect_named(d, c("timeframe", "label", "timeslice", "rank", "xmin", "xmax",
                    "ymin", "ymax", "total", "share", "width", "weight",
                    "order", "within"))
  days <- c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
  # a segment is as long as the part of the year it stands for
  expect_equal(d$xmax - d$xmin, d$total)
  # the finest band shows its leaves: one hour, repeated on the days of the
  # month
  hr <- d[d$timeframe == "HOUR", ]
  expect_equal(hr$share, rep(1 / 8760, 288))
  expect_identical(hr$width, rep(1, 288))
  expect_equal(hr$weight, rep(days, each = 24))
  expect_equal(hr$total, hr$share * hr$width * hr$weight)
  # a coarser segment is the timeslice merged from its leaves: its own unit
  mo <- d[d$timeframe == "MONTH", ]
  expect_equal(mo$share, days / 365)
  expect_identical(mo$width, rep(1, 12))
  expect_identical(mo$weight, rep(1, 12))
  expect_equal(mo$total, days / 365)
  ann <- d[d$timeframe == "ANNUAL", ]
  expect_equal(c(ann$total, ann$share, ann$width, ann$weight), c(1, 1, 1, 1))
  # hour-type blocks: an hour, the hours of the block in a day, the days
  dp <- calendar_layout(calendar("s4_hp3"))
  bl <- dp[dp$timeframe == "HOUR", ]
  expect_identical(bl$width[1:3], c(11, 4, 9))
  expect_identical(bl$timeslice[1:3], c("WIN_DAY", "WIN_PEAK", "WIN_NIGHT"))
  expect_identical(bl$weight[1:3], c(90, 90, 90))
  expect_equal(bl$xmax - bl$xmin, bl$share * bl$width * bl$weight)
  expect_true(all(d$xmin >= 0 - 1e-12 & d$xmax <= 1 + 1e-12))
  expect_true(all(d$xmax > d$xmin))

  # Bands: ANNUAL rank 0 on top, then MONTH, HOUR
  expect_equal(unique(d$timeframe), c("ANNUAL", "MONTH", "HOUR"))
  expect_equal(unique(d$rank), 0:2)
  ann <- d[d$timeframe == "ANNUAL", ]
  expect_gt(ann$ymin, max(d$ymin[d$timeframe == "HOUR"]))

  # Segment counts: 1 / 12 / 288
  expect_equal(as.vector(table(d$timeframe)[c("ANNUAL", "MONTH", "HOUR")]),
               c(1L, 12L, 288L))

  # Every full-coverage row spans 0 -> 1 and its shares sum to 1
  for (tf in unique(d$timeframe)) {
    r <- d[d$timeframe == tf, ]
    expect_equal(min(r$xmin), 0, tolerance = 1e-12, info = tf)
    expect_equal(max(r$xmax), 1, tolerance = 1e-9, info = tf)
    expect_equal(sum(r$total), 1, tolerance = 1e-9, info = tf)
  }
})

test_that("calendar_layout `within` restarts per parent", {
  d <- calendar_layout(calendar("q4_h24"))
  hr <- d[d$timeframe == "HOUR", ]
  expect_equal(nrow(hr), 96L)
  expect_equal(hr$within, rep(1:24, 4))
  # month widths are day-weighted, not uniform
  mo <- calendar_layout(calendar("m12"))
  mw <- mo[mo$timeframe == "MONTH", ]
  expect_equal(mw$xmax - mw$xmin, c(31, 28, 31, 30, 31, 30,
                                    31, 31, 30, 31, 30, 31) / 365,
               tolerance = 1e-9)
})

test_that("calendar_layout handles irregular calendars and annual = FALSE", {
  d <- calendar_layout(calendar("m12_md365"))
  expect_equal(sum(d$timeframe == "MDAY"), 365L)
  expect_equal(sum(d$timeframe == "MONTH"), 12L)

  d2 <- calendar_layout(calendar("m12"), annual = FALSE)
  expect_false("ANNUAL" %in% d2$timeframe)
  expect_equal(max(d2$ymax), 0.9)
})

test_that("calendar_layout orders rows chronologically regardless of input
           row order", {
  df <- data.frame(
    MONTH = c("m03", "m01", "m02"),
    share = c(31, 31, 28) / 90
  )
  cal <- calendar_from_leaftable(df, timeframes = "MONTH",
                              members = list(MONTH = c("m01", "m02", "m03")))
  d <- calendar_layout(cal, annual = FALSE)
  expect_equal(d$label, c("m01", "m02", "m03"))
  expect_equal(d$xmin[1], 0, tolerance = 1e-12)
})

# Rendering — guarded ----------------------------------------------------------

test_that("gg_calendar and autoplot return the figure; plot draws it", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("q4_h24")
  expect_s3_class(gg_calendar(cal), "ggplot")
  expect_s3_class(ggplot2::autoplot(cal), "ggplot")
  # autoplot() forwards every argument
  a <- ggplot2::ggplot_build(ggplot2::autoplot(cal, type = "stack",
                                               view = "isometric"))$data
  b <- ggplot2::ggplot_build(gg_calendar(cal, type = "stack",
                                         view = "isometric"))$data
  expect_identical(a, b)
  # plot() prints and returns the figure invisibly
  pdf(NULL)
  on.exit(dev.off(), add = TRUE)
  r <- withVisible(plot(cal))
  expect_false(r$visible)
  expect_s3_class(r$value, "ggplot")
})

test_that("gg_calendar refuses arguments of another type and needs z", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("m12")
  expect_error(gg_calendar(cal, type = "heatmap", view = "isometric"),
               "does not apply")
  expect_error(gg_calendar(cal, type = "wall", max_segments = 10),
               "does not apply")
  x <- data.frame(timeslice = sprintf("m%02d", 1:12), load = 1:12)
  expect_error(gg_calendar(cal, type = "heatmap", data = x), "`z`")
  expect_error(gg_calendar(cal, data = x, year = 2021), "`z`")
})

test_that("reference draws a sampled calendar against its parent", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("q4_h24")
  sub <- filter_calendar(cal, "QUARTER", c("Q1", "Q2"))
  p <- gg_calendar(sub, reference = cal)
  q <- p$data[p$data$timeframe == "QUARTER", ]
  expect_equal(nrow(q), 4L)                  # the layout is the reference
  expect_true(all(is.na(q$.fill[q$label %in% c("Q3", "Q4")])))
  expect_true(all(!is.na(q$.fill[q$label %in% c("Q1", "Q2")])))
  expect_s3_class(gg_calendar(sub, reference = TRUE), "ggplot")
  expect_error(gg_calendar(sub, reference = calendar("m12")),
               "same timeframes")
})

test_that("a sample is drawn with its gaps by default, an average day fills", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("q4_h24")
  sub <- filter_calendar(cal, "QUARTER", c("Q1", "Q3"))
  # the recorded source is the layout: four quarters, two of them empty
  q <- gg_calendar(sub)$data
  q <- q[q$timeframe == "QUARTER", ]
  expect_equal(nrow(q), 4L)
  expect_identical(is.na(q$.fill), c(FALSE, TRUE, FALSE, TRUE))
  expect_equal(max(q$xmax), 1)
  # `reference = FALSE` closes the sample up
  q0 <- gg_calendar(sub, reference = FALSE)$data
  q0 <- q0[q0$timeframe == "QUARTER", ]
  expect_equal(nrow(q0), 2L)
  expect_equal(max(q0$xmax), 1)
  # a calendar that covers the year has no source and is drawn as before
  full <- gg_calendar(cal)$data
  expect_false(anyNA(full$.fill))
  expect_equal(sum(full$xmax[full$timeframe == "HOUR"] -
                     full$xmin[full$timeframe == "HOUR"]), 1)
  # the columns of the layout as fills
  # the columns of the layout as fills, each band on its own 0..1 scale
  w <- gg_calendar(cal, fill = "weight")$data
  h <- w$timeframe == "HOUR"
  expect_equal(range(w$.fill[h]), c(0, 1))
  expect_equal(w$.fill[h], (w$weight[h] - 90) / 2)
  # equal members have no range: the middle
  w <- gg_calendar(cal, fill = "width")$data
  expect_identical(unique(w$.fill), 0.5)
  w <- gg_calendar(cal, fill = "total")$data
  expect_equal(cor(w$.fill[h], (w$xmax - w$xmin)[h]), 1)
  expect_identical(w$.fill[w$timeframe == "ANNUAL"], 0.5)
  expect_error(gg_calendar(cal, fill = "occurrences"), "should be one of")
})

test_that("gg_calendar fill styles and binning work", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("m12_h24")
  for (f in c("order", "total", "share", "width", "weight")) {
    expect_s3_class(gg_calendar(cal, fill = f), "ggplot")
  }
  expect_s3_class(gg_calendar(cal, color_pattern = "global"), "ggplot")

  # d365_h24: the HOUR row (8760 segments) must be binned to <= max_segments
  p <- gg_calendar(calendar("d365_h24"), max_segments = 1000)
  hr <- p$data[p$data$timeframe == "HOUR", ]
  expect_lte(nrow(hr), 1000L)
  # binned rows carry no timeslice ids (mutes labels)
  expect_true(all(is.na(hr$timeslice)))
})

test_that("the heatmap renders with and without data", {
  skip_if_not_installed("ggplot2")
  expect_s3_class(gg_calendar(calendar("m12_h24"), type = "heatmap"),
                  "ggplot")

  cal <- calendar("m12")
  x <- data.frame(timeslice = sprintf("m%02d", 1:12), load = 1:12 * 1.0)
  p <- gg_calendar(cal, data = x, z = "load", type = "heatmap")
  expect_s3_class(p, "ggplot")

  # facet path: 3-level calendar puts the coarsest level in facets
  p3 <- gg_calendar(calendar("m12_md365_h24"), type = "heatmap")
  expect_s3_class(p3, "ggplot")
  expect_true(".facet" %in% names(p3$data))
})

test_that("the heatmap validates inputs", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("m12")
  expect_error(gg_calendar(cal, data = data.frame(a = 1), z = "a",
                           type = "heatmap"),
               "no column named")
  expect_error(
    gg_calendar(cal, data = data.frame(timeslice = "nope", v = 1), z = "v",
                type = "heatmap"),
    "matched"
  )
  expect_error(gg_calendar(cal, type = "heatmap", x_tf = "HOUR"),
               "not timeframes")
})

test_that("the stack view returns a ggplot with one plane per timeframe", {
  skip_if_not_installed("ggplot2")
  p <- gg_calendar(calendar("s4_hp3"), type = "stack")
  expect_s3_class(p, "ggplot")
  # ANNUAL + SEASON + HOUR planes; 1 + 4 + 12 segments
  expect_equal(length(unique(p$data$tf)), 3L)
  expect_equal(length(unique(p$data$id)), 1L + 4L + 12L)
  # annual = FALSE drops the root plane
  p2 <- gg_calendar(calendar("s4_hp3"), type = "stack",
                          annual = FALSE)
  expect_equal(length(unique(p2$data$tf)), 2L)
})

test_that("stack views, rotation and direction all render", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("s4_hp3")
  for (vw in c("top-down", "cabinet", "military", "isometric",
               "perspective", "pyramid")) {
    expect_s3_class(gg_calendar(cal, type = "stack", view = vw),
                    "ggplot")
  }
  # pyramid inverts perspective: same axes, reciprocal per-plane factor
  expect_equal(timescales:::.stack_view("pyramid")$scale,
               1 / timescales:::.stack_view("perspective")$scale)
  # one gap per pair of planes, top to bottom (ANNUAL + 2 timeframes = 3)
  expect_s3_class(gg_calendar(cal, type = "stack",
                                    gap = c(0.25, 0.3)), "ggplot")
  expect_error(gg_calendar(cal, type = "stack", gap = c(0.2, 0.3, 0.4)),
               "one per pair")
  p <- gg_calendar(cal, type = "stack", angle = 30, ratio = 0.4,
                         rotate = 15, direction = "down")
  expect_s3_class(p, "ggplot")
  # painter order: rows sorted by plane height (lower planes first)
  expect_true(!is.unsorted(p$data$z))
})

test_that("stack frames, connectors and border styling render", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("s4_hp3")
  base_n <- length(ggplot2::ggplot_build(
    gg_calendar(cal, type = "stack"))$plot$layers)
  # frame = one polygon per plane; connectors = one segment layer
  p <- gg_calendar(cal, type = "stack", frame = TRUE,
                         connectors = TRUE)
  expect_equal(length(ggplot2::ggplot_build(p)$plot$layers),
               base_n + 3 + 1)
  # per-plane border colours land on the polygon layers
  p2 <- gg_calendar(cal, type = "stack",
                          colour = c("grey20", "red", "white"))
  cols <- unlist(lapply(p2$layers, function(l) l$aes_params$colour))
  expect_true(all(c("grey20", "red", "white") %in% cols))
  expect_s3_class(gg_calendar(cal, type = "stack",
                                    frame = "steelblue"), "ggplot")
  # frame_fill alone activates the sheets
  p3 <- gg_calendar(cal, type = "stack", frame_fill = "#6FA8DC26")
  expect_equal(length(ggplot2::ggplot_build(p3)$plot$layers), base_n + 3)
})

test_that("stack value fill recasts data onto every plane", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("s4_hp3")
  ts <- calendar_timeslices(cal, "HOUR")
  x <- data.frame(timeslice = ts, v = 1)    # one unit per leaf timeslice
  p <- gg_calendar(cal, type = "stack", data = x, z = "v",
                         rule = "sum", year = 2019)
  expect_s3_class(p, "ggplot")
  d <- p$data
  expect_true(all(is.finite(d$.z)))
  # the ANNUAL plane carries the conserved total (12 leaves x 1)
  expect_equal(unique(d$.z[d$tf == "ANNUAL"]), 12)
  # the SEASON planes split it 3 hourtypes each
  seas <- unique(d[d$tf == "SEASON", c("timeslice", ".z")])
  expect_equal(sum(seas$.z), 12)
  expect_true(all(seas$.z == 3))
  # errors are explicit
  expect_error(gg_calendar(cal, type = "stack", data = x,
                                 rule = "sum", year = 2019),
               "`z` must name")
  expect_error(gg_calendar(cal, type = "stack", data = x, z = "v",
                                 rule = "sum"),
               "needs `year =`")
})

test_that("stack labels draw member names of chosen timeframes", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("s4_hp3")
  p <- gg_calendar(cal, type = "stack", labels = "SEASON")
  lyrs <- ggplot2::ggplot_build(p)$plot$layers
  txt <- NULL
  for (l in lyrs) if (".label" %in% names(l$data)) txt <- l$data
  expect_setequal(txt$.label, c("WIN", "SPR", "SUM", "FAL"))
  expect_error(gg_calendar(cal, type = "stack", labels = "nope"),
               "unknown")
})

test_that("stack palette = NA leaves the fill scale to the caller", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("s4_hp3")
  p <- gg_calendar(cal, type = "stack", palette = NA)
  expect_length(p$scales$scales, 0)
  p2 <- gg_calendar(cal, type = "stack")
  expect_length(p2$scales$scales, 1)
  p3 <- gg_calendar(cal, type = "stack", palette = NULL)  # the default
  expect_length(p3$scales$scales, 1)
})

test_that("icicle data fill recasts values onto every band", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("s4_hp3")
  ts <- calendar_timeslices(cal, "HOUR")
  x <- data.frame(timeslice = ts, v = 1)
  p <- gg_calendar(cal, data = x, z = "v", rule = "sum", year = 2019)
  expect_s3_class(p, "ggplot")
  d <- p$data
  expect_true(all(is.finite(d$.fill)))
  expect_equal(d$.fill[d$timeframe == "ANNUAL"], 12)
  expect_equal(sum(d$.fill[d$timeframe == "SEASON"]), 12)
  expect_error(gg_calendar(cal, data = x, z = "v", rule = "sum"),
               "needs `year =`")
})

test_that("the heatmap axes are token labels: months by hours of the day", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("m12_h24")
  x <- data.frame(timeslice = calendar_timeslices(cal), v = 1:288)
  p <- gg_calendar(cal, data = x, z = "v", type = "heatmap")
  expect_identical(nrow(p$data), 288L)
  expect_identical(levels(p$data$.x), sprintf("m%02d", 1:12))
  expect_identical(levels(p$data$.y), sprintf("h%02d", 0:23))
  expect_false(anyNA(p$data$.fill))
  b <- ggplot2::ggplot_build(
    ggplot2::ggplot(x) + geom_calendar_tile(calendar = cal, z = "v"))$data[[1]]
  expect_identical(nrow(b), 288L)
  expect_identical(length(unique(b$x)), 12L)
  expect_identical(length(unique(b$y)), 24L)
  # the layout labels are token labels, the timeslices members
  lay <- calendar_layout(cal)
  hr <- lay[lay$timeframe == "HOUR", ]
  expect_identical(hr$timeslice, calendar_timeslices(cal, "HOUR"))
  expect_identical(hr$label, rep(sprintf("h%02d", 0:23), 12))
  expect_identical(max(hr$within), 24L)
})

test_that("the icicle keeps a band whose edge rounds past the year", {
  skip_if_not_installed("ggplot2")
  cal <- calendar("w52_h168")
  expect_gt(max(calendar_layout(cal)$xmax), 1)
  b <- ggplot2::ggplot_build(gg_calendar(cal, labels = FALSE))$data[[1]]
  # no rectangle is removed by the x scale: ANNUAL is there, full width
  expect_false(anyNA(b$xmax))
  expect_equal(max(b$xmax - b$xmin), 1)
})

test_that("icicle labels fit their segment, turn upright or thin out", {
  fit <- timescales:::.cal_fit_labels(c("m01", "NIGHT", "LONGLABEL"),
                                      w = c(0.08, 0.03, 0.001), upright = 9L)
  expect_identical(fit$text, c("m01", "NIGHT", NA))
  expect_identical(fit$angle[1:2], c(0, 90))
  skip_if_not_installed("ggplot2")
  txt <- function(p) {
    unlist(lapply(ggplot2::ggplot_build(p)$data, function(d) d$label))
  }
  # 52 weeks do not fit side by side: every few are labelled, from the first
  wk <- grep("^w", txt(gg_calendar(calendar("w52_h24"))), value = TRUE)
  expect_true("w01" %in% wk)
  expect_lt(length(wk), 52L)
  expect_gt(length(wk), 5L)
  expect_null(txt(gg_calendar(calendar("m12_h24"), labels = FALSE)))
})

test_that("a band under many parents takes the colour of its parent", {
  skip_if_not_installed("ggplot2")
  # how often the gradient of the finest band starts again along the year:
  # each fill is placed on the palette, and a fall of a tenth is a restart
  ramp <- grDevices::col2rgb(ggplot2::scale_fill_viridis_c()$palette(
    seq(0, 1, length.out = 256)))
  restarts <- function(id) {
    b <- ggplot2::ggplot_build(
      gg_calendar(calendar(id), labels = FALSE))$data[[1]]
    h <- b[b$ymin == min(b$ymin), ]
    rgb <- grDevices::col2rgb(h$fill[order(h$xmin)])
    pos <- apply(rgb, 2, function(v) which.min(colSums((ramp - v)^2)))
    sum(diff(pos) < -25)
  }
  # 365 parents: one sweep; 12 parents: the gradient restarts in each
  expect_identical(restarts("d365_h24"), 0L)
  expect_identical(restarts("m12_h24"), 11L)
})

test_that("heat map and wall default to viridis; the heat map axis is flat", {
  skip_if_not_installed("ggplot2")
  x <- data.frame(timeslice = calendar_timeslices(calendar("d365")),
                  v = seq_len(365))
  p <- gg_calendar(calendar("d365"), data = x, z = "v", type = "heatmap")
  fills <- ggplot2::ggplot_build(p)$data[[1]]$fill
  expect_identical(fills[c(1, 365)],
                   ggplot2::scale_fill_viridis_c()$palette(c(0, 1)))
  expect_null(p$theme$axis.text.x$angle)
  brk <- ggplot2::ggplot_build(p)$layout$panel_params[[1]]$x$get_labels()
  expect_identical(brk[1], "d001")
  expect_lt(length(brk), 30L)
  w <- gg_calendar(calendar("d365"), data = x, z = "v", type = "wall",
                   year = 2021)
  expect_identical(w$labels$fill, "v")
  wb <- ggplot2::ggplot_build(w)$data
  expect_true(all(c("white", "grey15") %in% wb[[2]]$colour))
})

test_that("the stack drops borders on planes of many segments", {
  skip_if_not_installed("ggplot2")
  b <- ggplot2::ggplot_build(gg_calendar(calendar("d365_h24"),
                                         type = "stack"))$data
  cols <- vapply(b, function(d) {
    if ("colour" %in% names(d) && "fill" %in% names(d)) {
      paste(unique(d$colour), collapse = "")
    } else "-"
  }, character(1))
  expect_true("NA" %in% cols)
  expect_true("grey35" %in% cols)
})

test_that("a layout column fills each band on its own scale", {
  skip_if_not_installed("ggplot2")
  b <- ggplot2::ggplot_build(
    gg_calendar(calendar("m12"), fill = "total", labels = FALSE))$data[[1]]
  ends <- ggplot2::scale_fill_viridis_c()$palette(c(0, 0.5, 1))
  month <- b[b$ymin == min(b$ymin), ]
  month <- month[order(month$xmin), ]
  # February is the shortest month, January one of the longest
  expect_identical(month$fill[2], ends[1])
  expect_identical(month$fill[1], ends[3])
  # the single ANNUAL segment has no range: the middle colour
  expect_identical(b$fill[b$ymin == max(b$ymin)], ends[2])
})
