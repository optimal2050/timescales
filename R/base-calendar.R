# =============================================================================
# Base calendar — the datetime grid under every calendar
# =============================================================================
# The analogue of geoscales' leaf rows in `@leaftable`: real POSIXct instants,
# multi-year (so leap years are representable), generated on demand and
# cached rather than stored on any object. Every `recast_calendar()` routes
# through this grid; `base_calendar()` exposes it directly for converting
# data from/to date-time form.
# =============================================================================

#' @noRd
.BASE_CACHE <- new.env(parent = emptyenv())

#' Enumerate the base instant grid for one or more years
#'
#' Returns the multi-year grid of real date-time instants that conversions
#' route through — the 1:1 correspondence between the package's calendars and
#' `POSIXct`. Each instant represents the interval `[t, t + step)`; a leap
#' year at `by = "hour"` has 8784 rows. Results are cached per
#' `(years, by, tz)`.
#'
#' @param years Integer vector of Gregorian years.
#' @param by Grid step, passed to `seq.POSIXt` (`"hour"`, `"day"`,
#'   `"15 min"`, ...). Default `"hour"`.
#' @param tz Time zone of the grid. Default `"UTC"`.
#'
#' @return A `data.frame` with columns `datetime` (POSIXct) and `year`
#'   (integer, the Gregorian year the instant belongs to).
#'
#' @examples
#' nrow(base_calendar(2020))            # 8784 (leap year)
#' nrow(base_calendar(2021))            # 8760
#' nrow(base_calendar(2019:2020, by = "day"))  # 365 + 366
#' @export
base_calendar <- function(years, by = "hour", tz = "UTC") {
  years <- as.integer(years)
  if (length(years) == 0L || anyNA(years)) {
    stop("`years` must be one or more integers", call. = FALSE)
  }
  key <- paste(paste(years, collapse = ","), by, tz, sep = "|")
  if (exists(key, envir = .BASE_CACHE, inherits = FALSE)) {
    return(get(key, envir = .BASE_CACHE, inherits = FALSE))
  }

  chunks <- lapply(years, function(y) {
    start <- as.POSIXct(sprintf("%04d-01-01 00:00:00", y), tz = tz)
    end   <- as.POSIXct(sprintf("%04d-01-01 00:00:00", y + 1L), tz = tz)
    dtm   <- seq(start, end, by = by)
    dtm   <- dtm[dtm < end]
    data.frame(datetime = dtm, year = y)
  })
  out <- do.call(rbind, chunks)
  rownames(out) <- NULL

  assign(key, out, envir = .BASE_CACHE)
  out
}

# =============================================================================
# Within-calendar aggregation and the ANNUAL root
# =============================================================================

#' Derive a coarser calendar by truncating the hierarchy at a timeframe
#'
#' Aggregates a calendar to one of its own timeframes: leaves are
#' grouped by their member at `timeframe`, and the parts of the year they
#' stand for (`total`) are summed. The members of `timeframe` become the
#' leaf timeslices of the result. A merged timeslice is its own unit: its
#' `share` is the part of the year it stands for, with `width` 1 and
#' `weight` 1 (a month of `m12_h24` is 31 days long, once). Where the
#' timeframe has a declared unit (see [`Calendar`]) the share is that unit,
#' the width the length of one cycle of the merged timeslices in units and
#' the weight the number of times it repeats. A member whose timeslices are
#' all left out (weight 0) keeps weight 0; timeslices left out take no part
#' in the sums.
#' `timeframe = "ANNUAL"` returns the implicit
#' whole-year root — a one-timeslice calendar (the root is named `ANNUAL`, never
#' `YEAR`, which is reserved for the Gregorian-year axis).
#'
#' Together with [`recast_calendar()`]'s acceptance of a timeframe name for
#' `target=`, this covers within-calendar aggregation (e.g. `q4_h24 -> q4`)
#' without constructing a second calendar by hand.
#'
#' @param x A [`Calendar`].
#' @param timeframe One of `calendar`'s timeframes, or `"ANNUAL"` for the
#'   whole-year root.
#'
#' @return A [`Calendar`] whose hierarchy stops at `timeframe`. A coarser
#'   timeframe that `timeframe` does not nest in (a cross-cutting grouping)
#'   is dropped.
#'
#' @examples
#' cal <- calendar_build("q4", "h24")
#' prune_calendar(cal, "QUARTER")   # 4 timeslices, shares summed over hours
#' prune_calendar(cal, "ANNUAL")    # 1 timeslice covering the year
#' @export
prune_calendar <- function(x, timeframe) {
  x <- .check_calendar(x, "x")
  if (!is.character(timeframe) || length(timeframe) != 1L) {
    stop("`timeframe` must be a single character string", call. = FALSE)
  }

  leaves <- S7::prop(x, "leaftable")
  tfs    <- S7::prop(x, "timeframes")
  levels <- S7::prop(x, "members")
  meta   <- S7::prop(x, "meta")

  base_name <- meta$name %||% ""

  if (timeframe == "ANNUAL") {
    root <- data.frame(
      ANNUAL = "ANNUAL",
      share  = sum(leaves$total),
      stringsAsFactors = FALSE
    )
    meta_out <- meta
    meta_out$year_fraction <- root$share
    meta_out$units <- NULL
    meta_out$hour_blocks <- NULL
    meta_out$name <- if (nzchar(base_name)) paste0(base_name, "@ANNUAL")
                     else "ANNUAL"
    if (nzchar(base_name)) meta_out$parent_name <- base_name
    meta_out$tokens <- NULL
    meta_out$alignment <- NULL
    meta_out$member_labels <- NULL
    return(Calendar(
      leaftable  = root,
      timeframes = "ANNUAL",
      members    = list(ANNUAL = "ANNUAL"),
      meta       = meta_out
    ))
  }

  pos <- match(timeframe, tfs)
  if (is.na(pos)) {
    stop("`timeframe` must be \"ANNUAL\" or one of the x's ",
         "timeframes: ", paste(tfs, collapse = ", "), call. = FALSE)
  }
  # The members of `timeframe` are the groups. A coarser timeframe stays
  # when `timeframe` nests in it: each group then has one member of it.
  grp_key <- as.character(leaves[[timeframe]])
  first_i <- !duplicated(grp_key)
  keep <- Filter(function(tf) {
    if (identical(tf, timeframe)) return(TRUE)
    pair <- paste(grp_key, as.character(leaves[[tf]]), sep = "\r")
    !anyDuplicated(grp_key[!duplicated(pair)])
  }, tfs[seq_len(pos)])
  agg <- leaves[first_i, keep, drop = FALSE]
  # the part of the year of each member, and the length of one cycle of it
  by_group <- function(v) {
    as.numeric(tapply(v, grp_key, sum)[grp_key[first_i]])
  }
  units <- .calendar_units(meta, tfs)
  len <- .merged_lengths(by_group(leaves$total),
                         by_group(leaves$share * leaves$width),
                         if (timeframe %in% names(units)) units[[timeframe]],
                         .year_hours(leaves, tfs, units))
  agg$share  <- len$share
  agg$width  <- len$width
  agg$weight <- len$weight

  # Rows in member order, coarsest timeframe first
  agg <- agg[.nested_row_order(agg, keep, levels), , drop = FALSE]
  rownames(agg) <- NULL

  meta_out <- meta
  meta_out$name <- if (nzchar(base_name)) paste0(base_name, "@", timeframe)
                   else timeframe
  if (nzchar(base_name)) meta_out$parent_name <- base_name
  # timeslices left out take their part of the year with them
  meta_out$year_fraction <- max(sum(leaves$total),
                                if (any(len$weight <= 0)) meta$year_fraction)
  if (!is.null(meta$tokens)) {
    meta_out$tokens <- meta$tokens[intersect(names(meta$tokens), keep)]
  }
  if (!"HOUR" %in% keep) meta_out$hour_blocks <- NULL
  if (!is.null(meta$units)) {
    meta_out$units <- unlist(meta$units)[intersect(names(meta$units), keep)]
    if (length(meta_out$units) == 0L) meta_out$units <- NULL
  }
  if (!is.null(meta$alignment)) {
    meta_out$alignment <- meta$alignment[intersect(names(meta$alignment),
                                                   keep)]
    if (length(meta_out$alignment) == 0L) meta_out$alignment <- NULL
  }
  if (!is.null(meta$member_labels)) {
    meta_out$member_labels <- meta$member_labels[
      intersect(names(meta$member_labels), keep)]
    if (length(meta_out$member_labels) == 0L) meta_out$member_labels <- NULL
  }

  Calendar(
    leaftable  = agg,
    timeframes = keep,
    members    = levels[keep],
    meta       = meta_out
  )
}
