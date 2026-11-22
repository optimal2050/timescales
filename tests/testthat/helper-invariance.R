# =========================================================================== #
# The results of a catalog calendar that must not depend on how the leaftable
# stores the length of a timeslice: coverage, normalised shares, the icicle
# extents, crosswalks, datetime matching and recasts. `fx_invariance()`
# computes them for one calendar; the fixture `invariance-catalog.rds` holds
# them as captured before the columns `share`, `width` and `weight` took
# their present meaning.
# =========================================================================== #

# the timeframe of the hours of an average day was once named DAYHOUR
.inv_tf <- function(v) {
  v <- as.character(v)
  v[v == "DAYHOUR"] <- "HOUR"
  v
}

.inv_names <- function(d) {
  d <- as.data.frame(d)
  names(d) <- sub("DAYHOUR", "HOUR", names(d), fixed = TRUE)
  for (nm in intersect(c("timeframe", "parent_timeframe", "child_timeframe"),
                       names(d))) {
    d[[nm]] <- .inv_tf(d[[nm]])
  }
  rownames(d) <- NULL
  d
}

# rows of a result in a fixed order, whatever order the function gives
.inv_sorted <- function(d) {
  d <- .inv_names(d)
  key <- d[vapply(d, function(v) is.character(v) || is.factor(v), logical(1))]
  key[] <- lapply(key, as.character)
  if (ncol(key) > 0L) {
    d <- d[do.call(order, unname(as.list(key))), , drop = FALSE]
  }
  rownames(d) <- NULL
  d
}

fx_invariance <- function(id, year = 2021L) {
  cal <- calendar(id)
  tfs <- calendar_timeframes(cal)
  finest <- tfs[length(tfs)]
  ts <- calendar_timeslices(cal)
  out <- list(timeframes = .inv_tf(tfs), n = length(ts))
  out$coverage <- unname(calendar_coverage(cal, "share"))
  out$year_fraction <- summary(cal)$year_fraction

  # the part of the year each timeslice stands for, at every timeframe
  out$share <- lapply(stats::setNames(tfs, .inv_tf(tfs)), function(tf) {
    .inv_sorted(calendar_share(cal, tf))
  })
  if (length(tfs) > 1L) {
    out$share_within <- .inv_sorted(calendar_share(cal, finest,
                                                   within = tfs[1L]))
    out$map <- .inv_sorted(calendar_map(cal, finest, tfs[1L]))
  }

  # the icicle: where each segment sits on the year
  lay <- calendar_layout(cal)
  out$layout <- .inv_sorted(lay[c("timeframe", "timeslice", "xmin", "xmax")])

  # coarser calendars: the part of the year of each member
  out$prune <- lapply(stats::setNames(c(tfs, "ANNUAL"),
                                      .inv_tf(c(tfs, "ANNUAL"))),
                      function(tf) {
    p <- prune_calendar(cal, tf)
    ptf <- calendar_timeframes(p)
    .inv_sorted(calendar_share(p, ptf[length(ptf)]))
  })

  # a subset: the first member of the coarsest timeframe
  first <- calendar_timeslices(cal, tfs[1L])[1L]
  sub <- filter_calendar(cal, tfs[1L], first)
  out$subset <- list(n = length(calendar_timeslices(sub)),
                     coverage = unname(calendar_coverage(sub, "share")),
                     year_fraction = summary(sub)$year_fraction)

  # datetimes onto timeslices, and back
  dtm <- seq(as.POSIXct(sprintf("%d-01-01 00:00:00", year), tz = "UTC"),
             by = "37 hours", length.out = 230L)
  out$dtm2tsl <- dtm2tsl(dtm, cal)

  # recasts of one value per timeslice
  x <- data.frame(timeslice = ts, v = sin(seq_along(ts)) + 2,
                  stringsAsFactors = FALSE)
  out$recast <- list()
  for (rule in c("weighted_mean", "mean", "sum")) {
    out$recast[[rule]] <- .inv_sorted(
      recast_calendar(x, cal, tfs[1L], year = year, key = "timeslice",
                      rule = rule))
    out$recast[[paste0(rule, "_annual")]] <- .inv_sorted(
      recast_calendar(x, cal, "ANNUAL", year = year, key = "timeslice",
                      rule = rule))
  }
  # onto the hours of the year, and an hourly series back
  hr <- as.data.frame(recast_to_datetime(x, cal, year = year,
                                         key = "timeslice", rule = "copy"))
  hr <- hr[order(hr$datetime), , drop = FALSE]
  out$to_datetime <- list(n = nrow(hr), sum_v = sum(hr$v),
                          sum_w = sum(hr$weight),
                          sum_vw = sum(hr$v * hr$weight),
                          head = utils::head(hr$v, 30L))
  series <- data.frame(
    datetime = seq(as.POSIXct(sprintf("%d-01-01 00:00:00", year), tz = "UTC"),
                   by = "hour", length.out = 8760L))
  series$v <- cos(seq_len(8760L) / 50) + 2
  for (rule in c("mean", "sum")) {
    out$from_datetime[[rule]] <- .inv_sorted(
      recast_from_datetime(series, cal, year = year, key = "datetime",
                           values = "v", rule = rule))
  }
  out
}

# recasts between two calendars of the catalog
fx_invariance_pair <- function(from, to, year = 2021L) {
  a <- calendar(from)
  b <- calendar(to)
  ts <- calendar_timeslices(a)
  x <- data.frame(timeslice = ts, v = sin(seq_along(ts)) + 2,
                  stringsAsFactors = FALSE)
  out <- list()
  for (rule in c("weighted_mean", "mean", "sum")) {
    out[[rule]] <- .inv_sorted(
      recast_calendar(x, a, b, year = year, key = "timeslice", rule = rule))
  }
  out
}

.invariance_pairs <- list(c("d365_h24", "m12_h24"), c("m12_h24", "q4"),
                          c("m12_h24", "s4_h24"), c("s4_h24", "d365_h24"),
                          c("d365_h24", "s4_hp3"), c("s4_hp3", "s4"),
                          c("wd7_h24", "wk2_h24"), c("m12", "q4_h24"),
                          c("d365_hp3", "m12a_hp3"), c("w52_h24", "m12"))

fx_invariance_stored <- function() {
  readRDS(test_path("fixtures", "invariance-catalog.rds"))
}
