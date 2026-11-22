# =============================================================================
# TIMEFRAME EXTRACTION FROM DATETIME VECTORS
# =============================================================================
# Extract individual timeframe components (YEAR, MONTH, HOUR, ...) from
# datetime vectors using standard `lubridate` conventions. When a `Calendar`
# is involved (later layers), calendar-specific conventions can override
# these defaults.
# =============================================================================

#' Core timeframe identifiers
#'
#' Standard timeframe names used for datetime component extraction.
#' These correspond to hierarchical time divisions from years down to seconds,
#' plus week-related axes. `HOUR` is the hour of the day (0-23); as a
#' timeframe of a calendar the share of its timeslices is one hour, in a
#' calendar of dated hours and in one of average days alike; a timeslice of
#' it may be a block several hours wide, as the day, night and peak blocks
#' of the token `hp3` are (see [`calendar_build()`]).
#'
#' @format Character vector of timeframe names.
#' @returns A character vector of the core timeframe names.
#' @examples
#' CORE_TIMEFRAMES
#' @export
CORE_TIMEFRAMES <- c(
  "YEAR",    # Calendar year (e.g. 2020, 2021)
  "QUARTER", # Quarter of year (1-4)
  "MONTH",   # Month of year (1-12)
  "MDAY",    # Day of month (1-31)
  "YDAY",    # Day of year (1-366)
  "HOUR",    # Hour of day (0-23); in a calendar, a timeslice one hour long
  "MINUTE",  # Minute of hour (0-59)
  "SECOND",  # Second of minute (0-59)
  "WDAY",    # Day of week (1-7; numbering depends on `week_start`)
  "WHOUR",   # Hour of week (0-167, Monday-first ISO)
  "MWEEK",   # Week of month (1-5, calendar-grid aligned to WDAY)
  "WEEK",    # Week of year (1-53)
  "SEASON",  # Meteorological season (1-4: WIN=Dec-Feb, SPR, SUM, FAL)
  "DAYTYPE"  # Day type (1-2: WORKDAY=Mon-Fri, WEEKEND)
)

# Enum label sets for the derived type axes. The numeric codes returned by
# the extractors index these vectors, so token vocabularies in this order
# work with the positional fallback in datetime_to_timeslice().
.SEASON_LABELS   <- c("WIN", "SPR", "SUM", "FAL")
.DAYTYPE_LABELS  <- c("WORKDAY", "WEEKEND")
# The blocks of hours of the token `hp3`, timeslices of the timeframe HOUR
# several hours wide, in their order within a day: DAY = h06-h16, PEAK =
# h17-h20, NIGHT = h21-h05 (numbered 1-3). In the tables below their entry
# is keyed "HOURTYPE": the key of an HOUR timeframe whose labels are these
# blocks (`.tf_key()`), not a timeframe of its own.
.HOUR_BLOCKS <- list(DAY = 6:16, PEAK = 17:20, NIGHT = c(21:23, 0:5))
.HOURTYPE_LABELS <- names(.HOUR_BLOCKS)
# The hours of the blocks as calendars built before held them: hour 21 was
# part of DAY, and the blocks followed in the order DAY, NIGHT, PEAK. A
# stored calendar of that time keeps this assignment in `meta$hour_blocks`.
.HOUR_BLOCKS_EARLIER <- list(DAY = c(6:16, 21L), NIGHT = c(22:23, 0:5),
                             PEAK = 17:20)

# Internal: lubridate-based extractors -----------------------------------------
.TIMEFRAME_EXTRACTORS <- list(
  YEAR    = lubridate::year,
  QUARTER = lubridate::quarter,
  MONTH   = lubridate::month,
  MDAY    = lubridate::mday,
  YDAY    = lubridate::yday,
  HOUR    = lubridate::hour,
  MINUTE  = lubridate::minute,
  SECOND  = lubridate::second,
  WDAY    = function(x, week_start = NULL, ...) {
    if (is.null(week_start)) lubridate::wday(x)
    else lubridate::wday(x, week_start = week_start)
  },
  WEEK    = lubridate::week,
  WHOUR   = function(x, ...) {
    # Hour of week, Monday-first ISO: Mon 00:00 -> 0, Sun 23:00 -> 167.
    (lubridate::wday(x, week_start = 1) - 1L) * 24L + lubridate::hour(x)
  },
  SEASON  = function(x, ...) {
    # Meteorological seasons: WIN = Dec-Feb, SPR = Mar-May, ...
    c(1L, 1L, 2L, 2L, 2L, 3L, 3L, 3L, 4L, 4L, 4L, 1L)[lubridate::month(x)]
  },
  DAYTYPE = function(x, ...) {
    ifelse(lubridate::wday(x, week_start = 1) <= 5L, 1L, 2L)
  },
  HOURTYPE = function(x, ...) {
    # DAY = 1 (h06-h16), PEAK = 2 (h17-h20), NIGHT = 3 (h21-h05)
    match(.hour_block(lubridate::hour(x)), .HOURTYPE_LABELS)
  },
  MWEEK   = function(x, week_start = NULL, ...) {
    # Calendar-grid week-of-month, aligned to WDAY:
    #   MWEEK = floor((MDAY + WDAY(first_of_month) - 2) / 7) + 1
    d <- lubridate::mday(x)
    first <- lubridate::floor_date(x, unit = "month")
    w1 <- if (is.null(week_start)) lubridate::wday(first)
          else lubridate::wday(first, week_start = week_start)
    ((d + w1 - 2) %/% 7) + 1
  }
)

# Internal: token formatters (aligned with timeslices/templates.yml) -----------
.TIMEFRAME_FORMATTERS <- list(
  YEAR    = function(x) sprintf("y%04d", x),
  QUARTER = function(x) sprintf("Q%01d", x),
  MONTH   = function(x) sprintf("m%02d", x),
  MDAY    = function(x) sprintf("d%02d", x),
  YDAY    = function(x) sprintf("d%03d", x),
  HOUR    = function(x) sprintf("h%02d", x),
  MINUTE  = function(x) sprintf("min%02d", x),
  SECOND  = function(x) sprintf("sec%02d", as.integer(x)),
  WDAY    = function(x) c("SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT")[x],
  WHOUR   = function(x) sprintf("h%03d", x),
  SEASON  = function(x) .SEASON_LABELS[x],
  DAYTYPE = function(x) .DAYTYPE_LABELS[x],
  HOURTYPE = function(x) .HOURTYPE_LABELS[x],
  MWEEK   = function(x) sprintf("mw%02d", x),
  WEEK    = function(x) sprintf("w%02d", x)
)

# Internal: first integer of each timeframe's vocabulary ----------------------
# A timeframe's token labels have a vocabulary order, so a label's ordinal
# position plus this origin is its numeric value. `NA` marks
# a timeframe whose values are absolute, not ordinal: there is no such mapping.
#
# WDAY's vocabulary is ISO (Monday first) -- `week_start = 1` on the datetime
# path, NOT lubridate's Sunday-first default that .TIMEFRAME_FORMATTERS
# follows. The two conventions differ by one.
.TIMEFRAME_ORIGIN <- c(
  YEAR     = NA_integer_,
  QUARTER  = 1L,
  MONTH    = 1L,
  MDAY     = 1L,
  YDAY     = 1L,
  HOUR     = 0L,
  MINUTE   = 0L,
  SECOND   = 0L,
  WDAY     = 1L,
  WHOUR    = 0L,
  MWEEK    = 1L,
  WEEK     = 1L,
  SEASON   = 1L,
  DAYTYPE  = 1L,
  HOURTYPE = 1L
)

#' Extract timeframe values from datetime vectors
#'
#' Extracts a single timeframe component (`YEAR`, `MONTH`, `HOUR`, ...) from a
#' `Date`, `POSIXct`, or `POSIXlt` vector, optionally formatted as a token
#' string.
#'
#' @param x A datetime vector (`Date`, `POSIXct`, or `POSIXlt`).
#' @param timeframe Character scalar naming the timeframe to extract;
#'   one of [`CORE_TIMEFRAMES`].
#' @param format `"numeric"` (default) for raw integer values, or `"token"`
#'   for formatted strings (`"m01"`, `"h00"`, `"d365"`, `"MON"`, ...).
#' @param ... Currently `week_start` is forwarded to `lubridate::wday()` for
#'   `WDAY` and `MWEEK`. Token vocabularies such as `wd7` are ISO (Monday
#'   first), so pair them with `week_start = 1`; the default is lubridate's
#'   (Sunday first) and differs from those vocabularies by one.
#'
#' @return Integer/numeric vector for `format = "numeric"`, character vector
#'   for `format = "token"`. Preserves `NA` positions.
#'
#' @details
#' For datetime input (no calendar), `lubridate` defaults apply:
#' * `WDAY` uses `getOption("lubridate.week.start", 7)` (1 = Sunday).
#' * `MONTH`: 1 = January, 12 = December.
#' * `HOUR`: 0-23, the hour of the day.
#' * `MWEEK`: calendar-grid week-of-month aligned to `WDAY`.
#'
#' @examples
#' library(lubridate)
#' dtm <- ymd_h("2020-03-15 14", tz = "UTC")
#' as_timeframe(dtm, "MONTH")                   # 3
#' as_timeframe(dtm, "YDAY", format = "token")  # "d075"
#' @export
as_timeframe <- function(x, timeframe,
                         format = c("numeric", "token"), ...) {
  UseMethod("as_timeframe")
}

#' @rdname as_timeframe
#' @export
as_timeframe.POSIXt <- function(x, timeframe,
                                format = c("numeric", "token"), ...) {
  format <- match.arg(format)
  timeframe <- toupper(timeframe)
  if (identical(timeframe, "HOURTYPE")) .deprecate_hourtype()

  if (!timeframe %in% c(CORE_TIMEFRAMES, "HOURTYPE")) {
    stop("Unsupported timeframe: '", timeframe, "'. Must be one of: ",
         paste(CORE_TIMEFRAMES, collapse = ", "), call. = FALSE)
  }

  dots <- list(...)
  week_start <- dots$week_start

  na_mask <- is.na(x)

  extractor <- .TIMEFRAME_EXTRACTORS[[timeframe]]
  numeric_value <- tryCatch(
    if (!is.null(week_start) && timeframe %in% c("WDAY", "MWEEK")) {
      extractor(x, week_start = week_start)
    } else {
      extractor(x)
    },
    error = function(e) extractor(x)
  )

  if (any(na_mask)) numeric_value[na_mask] <- NA_integer_

  if (format == "numeric") return(numeric_value)

  # token format
  if (timeframe == "WDAY") {
    lbl <- if (is.null(week_start)) {
      lubridate::wday(x, label = TRUE, abbr = TRUE)
    } else {
      lubridate::wday(x, label = TRUE, abbr = TRUE, week_start = week_start)
    }
    tok <- toupper(as.character(lbl))
    if (any(na_mask)) tok[na_mask] <- NA_character_
    return(tok)
  }

  formatter <- .TIMEFRAME_FORMATTERS[[timeframe]]
  tok <- formatter(numeric_value)
  if (any(na_mask)) tok[na_mask] <- NA_character_
  tok
}

#' @rdname as_timeframe
#' @export
as_timeframe.Date <- function(x, timeframe,
                              format = c("numeric", "token"), ...) {
  as_timeframe.POSIXt(as.POSIXct(x, tz = "UTC"), timeframe, format, ...)
}

#' @rdname as_timeframe
#' @export
as_timeframe.numeric <- function(x, timeframe,
                                 format = c("numeric", "token"),
                                 calendar = NULL, ...) {
  format <- match.arg(format)
  timeframe <- .match_timeframe(timeframe)
  if (format == "numeric") return(x)
  na_mask <- is.na(x)
  # A calendar's own vocabulary wins over the canonical formatter: `m12a`
  # spells March "MAR", `wd7` is Monday-first, and the formatters are not.
  tok <- if (!is.null(calendar) && identical(timeframe, "HOUR") &&
             .calendar_hour_blocks(.check_calendar(calendar, "calendar"))) {
    # an hour of the day falls in one of the calendar's blocks
    .hour_block(as.integer(x), .calendar_block_hours(calendar))
  } else if (!is.null(calendar)) {
    .value_vocab(x, .timeframe_vocab(calendar, timeframe), timeframe)
  } else {
    .TIMEFRAME_FORMATTERS[[timeframe]](x)
  }
  if (any(na_mask)) tok[na_mask] <- NA_character_
  tok
}

#' @rdname as_timeframe
#' @export
as_timeframe.default <- function(x, timeframe,
                                 format = c("numeric", "token"), ...) {
  stop("as_timeframe() is not implemented for class '",
       class(x)[1], "'. Supported classes: Date, POSIXct, POSIXlt.",
       call. = FALSE)
}

# -----------------------------------------------------------------------------
# Internal helpers
# -----------------------------------------------------------------------------

#' @noRd
.is_valid_timeframe <- function(timeframe) {
  toupper(timeframe) %in% CORE_TIMEFRAMES
}

#' Normalise and validate a timeframe name
#' @noRd
.match_timeframe <- function(timeframe, arg = "timeframe") {
  if (!is.character(timeframe) || length(timeframe) != 1L) {
    .stop("`%s` must be a single character string", arg)
  }
  tf <- toupper(timeframe)
  if (identical(tf, "HOURTYPE")) {
    .deprecate_hourtype()
    return(tf)
  }
  if (!tf %in% CORE_TIMEFRAMES) {
    .stop("unsupported %s: \"%s\". Must be one of: %s",
          arg, timeframe, paste(CORE_TIMEFRAMES, collapse = ", "))
  }
  tf
}

#' Signal that `"HOURTYPE"` is asked for by its earlier name
#'
#' The hour types are timeslices of the timeframe `HOUR` now. As a request
#' to `as_timeframe()` the name still gives the block (1-3, or its label).
#' @noRd
.deprecate_hourtype <- function() {
  lifecycle::deprecate_soft(
    "0.8.0", I("as_timeframe(timeframe = \"HOURTYPE\")"),
    details = paste0("The hour types are timeslices of `HOUR`; the block of ",
                     "a datetime is `dtm2tsl(x, \"hp3\")`."))
}

#' The label of the block an hour of the day (0-23) falls in
#'
#' `blocks` is a named list of the hours of each block (`.HOUR_BLOCKS`, or
#' the assignment a calendar carries in `meta$hour_blocks`). `NA` for an
#' hour no block holds.
#' @noRd
.hour_block <- function(h, blocks = .HOUR_BLOCKS) {
  of_hour <- rep(NA_character_, 24L)
  for (nm in names(blocks)) of_hour[as.integer(blocks[[nm]]) + 1L] <- nm
  h <- as.integer(h)
  h[!is.na(h) & (h < 0L | h > 23L)] <- NA_integer_
  of_hour[h + 1L]
}

#' The hours of the blocks of a calendar whose `HOUR` holds blocks
#'
#' The assignment the calendar carries (`meta$hour_blocks`, kept by a
#' calendar stored before the blocks were redrawn), or the present one.
#' @noRd
.calendar_block_hours <- function(calendar) {
  own <- S7::prop(calendar, "meta")[["hour_blocks"]]
  if (is.null(own)) return(.HOUR_BLOCKS)
  lapply(own, function(v) as.integer(unlist(v)))
}

#' Whether the token labels of an `HOUR` timeframe are hour-type blocks
#'
#' A timeslice of `HOUR` is a single hour (`h00` ... `h23`) or a block of
#' several hours (`DAY`, `NIGHT`, `PEAK`). The labels tell which.
#' @noRd
.is_hour_block <- function(labels) {
  labels <- labels[!is.na(labels)]
  length(labels) > 0L && all(labels %in% .HOURTYPE_LABELS)
}

#' The key of a timeframe in the extractor, formatter and origin tables
#'
#' `HOUR` whose labels are blocks is keyed `"HOURTYPE"`: its number is the
#' block of the hour, not the hour.
#' @noRd
.tf_key <- function(timeframe, labels) {
  if (identical(timeframe, "HOUR") && .is_hour_block(labels)) {
    return("HOURTYPE")
  }
  timeframe
}

#' Whether the `HOUR` timeframe of a calendar holds blocks of hours
#' @noRd
.calendar_hour_blocks <- function(calendar) {
  "HOUR" %in% S7::prop(calendar, "timeframes") &&
    .is_hour_block(.token_labels(calendar, "HOUR"))
}

#' The number of a timeframe (by its key) for a datetime vector
#' @noRd
.timeframe_number <- function(x, key) {
  if (identical(key, "HOURTYPE")) {
    return(.TIMEFRAME_EXTRACTORS[["HOURTYPE"]](x))
  }
  as_timeframe(x, key, format = "numeric")
}

#' Ordinal position of labels within a vocabulary, as timeframe values
#'
#' `vocab` is the timeframe's token labels in vocabulary order. Unmatched
#' labels give `NA`. Errors for a timeframe whose values are
#' absolute rather than ordinal (see `.TIMEFRAME_ORIGIN`).
#' @noRd
.vocab_value <- function(labels, vocab, timeframe) {
  origin <- .TIMEFRAME_ORIGIN[[timeframe]]
  if (is.na(origin)) {
    .stop(paste0("%s values are absolute rather than ordinal, so a label ",
                 "carries no position in a vocabulary"), timeframe)
  }
  match(labels, vocab) - 1L + origin
}

#' A timeframe's label vocabulary, in order, from a calendar
#'
#' The token labels of the timeframe in vocabulary order, which is what
#' makes an ordinal position meaningful. Errors when the calendar has no
#' such timeframe.
#' @noRd
.timeframe_vocab <- function(calendar, timeframe) {
  calendar <- .check_calendar(calendar, "calendar")
  tfs <- S7::prop(calendar, "timeframes")
  # the blocks of hours, asked for by their earlier name
  if (identical(timeframe, "HOURTYPE") && .calendar_hour_blocks(calendar)) {
    timeframe <- "HOUR"
  }
  if (!timeframe %in% tfs) {
    .stop(paste0("calendar \"%s\" has no %s timeframe; it holds: %s"),
          .calendar_name(calendar, require = FALSE), timeframe,
          paste(tfs, collapse = ", "))
  }
  .token_vocab(calendar, timeframe)
}

#' Labels for timeframe values, the inverse of `.vocab_value()`
#' @noRd
.value_vocab <- function(values, vocab, timeframe) {
  origin <- .TIMEFRAME_ORIGIN[[timeframe]]
  if (is.na(origin)) {
    .stop(paste0("%s values are absolute rather than ordinal, so they carry ",
                 "no position in a vocabulary"), timeframe)
  }
  idx <- as.integer(values) - origin + 1L
  idx[idx < 1L | idx > length(vocab)] <- NA_integer_
  vocab[idx]
}

# -----------------------------------------------------------------------------
# Share, width, weight: how a leaftable states the length of a timeslice
# -----------------------------------------------------------------------------
# `share`  -- one unit of the timeslice's timeframe, as a fraction of the year
# `width`  -- the length of the timeslice on the time axis, in those units
# `weight` -- how many times the timeslice repeats; 0 leaves it out
# `total`  -- share x width x weight, the part of the year the timeslice
#             stands for; derived, and the weight the shared engine works with
#
# A timeframe may declare its unit in hours (`meta$units`): the share of its
# timeslices is then that unit and `width` counts it. `HOUR` always has the
# unit of one hour. A timeframe without a unit is its own unit: the share of
# a timeslice is its own length.

# Day counts of the year lengths a calendar of dated days can have
.YEAR_DAYS <- 360:366

# The columns of the leaftable that state the length of a timeslice
.LENGTH_COLS <- c("share", "width", "weight", "total")

# Relative tolerance of the checks on `share` and `total`
.LENGTH_TOL <- 1e-9

# Hours of the period the members of a typological timeframe tile
.CYCLE_HOURS <- c(YDAY = 24, WEEK = 168)

#' The day count of the year that equal values are one day or one hour of
#'
#' `NA` unless all values of `share` are equal and one of them is `1 / D`
#' (when `day`) or `1 / (24 * D)` for a year of `D` days (`.YEAR_DAYS`).
#' @noRd
.share_year_days <- function(share, day = TRUE) {
  if (!is.numeric(share) || length(share) == 0L || anyNA(share)) {
    return(NA_integer_)
  }
  rng <- range(share)
  if (rng[1L] <= 0 || rng[2L] - rng[1L] > 1e-9 * rng[2L]) return(NA_integer_)
  for (per_day in c(24, if (day) 1)) {
    d <- 1 / (per_day * rng[1L])
    if (abs(d - round(d)) < 1e-6 && round(d) %in% .YEAR_DAYS) {
      return(as.integer(round(d)))
    }
  }
  NA_integer_
}

#' The length of one cycle of each member of a timeframe: share x width
#'
#' For the finest timeframe, of each row; for a coarser one, summed over the
#' rows of each member. The weight is left out: it repeats the cycle.
#' @noRd
.member_spans <- function(leaftable, timeframe, finest) {
  span <- leaftable$share * (leaftable[["width"]] %||% 1)
  if (identical(timeframe, finest)) return(span)
  as.numeric(rowsum(span, as.character(leaftable[[timeframe]]),
                    reorder = FALSE))
}

#' The declared units of a calendar, in hours, by timeframe
#'
#' `meta$units` as a named numeric vector, with `HOUR = 1` added when the
#' calendar holds that timeframe: an hour is one hour, declared or not.
#' @noRd
.calendar_units <- function(meta, timeframes) {
  u <- meta[["units"]]
  u <- if (length(u) == 0L) numeric() else unlist(u)
  if ("HOUR" %in% timeframes && !"HOUR" %in% names(u)) u[["HOUR"]] <- 1
  u
}

#' The hours of the year a leaftable partitions
#'
#' `24 * D` for a year of `D` days, read from the shares: the finest
#' timeframe with a unit gives `unit / share`; otherwise a timeframe, finest
#' first, whose members are each one day or one hour of the year
#' (`d366`: 8784, `m12_md360`: 8640, `w52_h168`: 8736). 8760 when the table
#' does not tell.
#' @noRd
.year_hours <- function(leaftable, timeframes, units = NULL) {
  finest <- timeframes[length(timeframes)]
  u <- units[finest]
  if (length(u) == 1L && !is.na(u)) {
    d <- .share_year_days(leaftable$share / u, day = FALSE)
    if (!is.na(d)) return(24 * d)
  }
  for (tf in rev(timeframes)) {
    d <- .share_year_days(.member_spans(leaftable, tf, finest))
    if (!is.na(d)) return(24 * d)
  }
  8760
}

#' The timeframes of a chain of tokens, coarse first
#' @noRd
.chain_timeframes <- function(defs) {
  vapply(defs, `[[`, character(1), "timeframe", USE.NAMES = FALSE)
}

#' The hours of the year a chain of tokens enumerates
#'
#' `24 * D` when the leading tokens have equal shares and their product
#' counts the days or the hours of a year of `D` days (`d366` then `h24`:
#' 8784; `w52` then `h168`: 8736); 8760 otherwise.
#' @noRd
.chain_year_hours <- function(defs) {
  n <- 1
  for (d in defs) {
    e <- d$expand()
    if (diff(range(e$share)) > 1e-12) break
    n <- n * nrow(e)
    if (n %in% .YEAR_DAYS) return(24 * n)
    if (n %% 24 == 0 && (n / 24) %in% .YEAR_DAYS) return(n)
  }
  8760
}

#' Share, width and weight of timeslices of a given part of the year
#'
#' `total` is the part of the year each timeslice stands for and `year_hours`
#' the hours of the year. Without `unit` and `cycle` a timeslice is its own
#' unit: `share = total`, width 1, weight 1. With `unit` (hours) the share is
#' the unit. With `cycle` (the period the members of the timeframe tile, see
#' `.CYCLE_HOURS`) the timeslice is `piece` of every cycle (`piece` is the
#' share of its label within the cycle): its length there is the width, in
#' units, or the share itself when there is no unit. The weight is what
#' remains: the times the unit, or the piece, repeats.
#' @noRd
.arrange_lengths <- function(total, year_hours, unit = NULL, cycle = NULL,
                             piece = NULL) {
  n <- length(total)
  if (is.null(unit) && (is.null(cycle) || is.null(piece))) {
    return(list(share = total, width = rep(1, n), weight = rep(1, n)))
  }
  len <- if (!is.null(cycle) && !is.null(piece)) {
    piece * .CYCLE_HOURS[[cycle]]
  } else {
    rep(unit, n)
  }
  snap <- function(v) {
    near <- abs(v - round(v)) < 1e-9
    v[near] <- round(v[near])
    v
  }
  if (is.null(unit)) {
    share <- len / year_hours
    width <- rep(1, n)
  } else {
    share <- rep(unit / year_hours, n)
    width <- snap(len / unit)
  }
  list(share = share, width = width,
       weight = snap(total / (share * width)))
}

#' Share, width and weight of timeslices finer than single hours
#'
#' `hour` is the member of the timeframe `HOUR` each timeslice belongs to.
#' An hour is one hour long, so a timeslice is its part of that hour, as the
#' share, and the times the hour repeats are its weight: a minute of an
#' average day of a week (`wd7_h24_min60`) is one minute, 52.14 times. Under
#' dated hours the weight is 1 and the share the whole of the timeslice.
#' @noRd
.arrange_under_hour <- function(total, hour, year_hours) {
  per_hour <- as.numeric(stats::ave(total, hour, FUN = sum))
  weight <- per_hour * year_hours
  near <- abs(weight - round(weight)) < 1e-9
  weight[near] <- round(weight[near])
  list(share = total / weight, width = rep(1, length(total)),
       weight = weight)
}

#' Whether a leaftable and its timeframes can be given the length columns
#' @noRd
.length_ready <- function(leaftable, timeframes) {
  is.data.frame(leaftable) && is.numeric(leaftable[["share"]]) &&
    is.character(timeframes) && length(timeframes) > 0L &&
    !anyNA(timeframes) && all(timeframes %in% names(leaftable))
}

#' A leaftable with `width`, `weight` and `total`
#'
#' `width` and `weight` are 1 where the table does not give them; `total` is
#' always computed from the three. The four columns follow the timeframe
#' columns in the order of `.LENGTH_COLS`. A table that cannot be given them
#' (no numeric `share`, a timeframe column missing, a column that is not
#' numeric) is returned as it is, for the validator to report.
#' @noRd
.with_lengths <- function(leaftable, timeframes) {
  if (!.length_ready(leaftable, timeframes)) return(leaftable)
  n <- nrow(leaftable)
  for (nm in c("width", "weight")) {
    if (!nm %in% names(leaftable)) leaftable[[nm]] <- rep(1, n)
    if (!is.numeric(leaftable[[nm]])) return(leaftable)
  }
  leaftable$total <- leaftable$share * leaftable$width * leaftable$weight
  rest <- setdiff(names(leaftable), c(timeframes, .LENGTH_COLS))
  leaftable[c(timeframes, .LENGTH_COLS, rest)]
}

#' Timeslices to name in a message, by a logical index of the leaf rows
#' @noRd
.leaf_preview <- function(leaftable, timeframes, hit) {
  .preview(as.character(leaftable[[timeframes[length(timeframes)]]])[hit])
}

#' The validator's messages on `width`, `weight`, `total` and the units
#'
#' * `width` finite and above 0; `weight` finite and not below 0;
#' * `total` equal to `share x width x weight`;
#' * `meta$units`: positive hours, named by timeframes of the calendar;
#' * the share of every timeslice of a finest timeframe with a unit is that
#'   unit: equal over the rows and `unit / (24 * D)` hours of a year of `D`
#'   days;
#' * the members of a timeframe `HOUR` that is not the finest one are each
#'   one hour long.
#' @noRd
.length_errors <- function(leaftable, timeframes, meta) {
  errs <- character()
  for (nm in c("width", "weight", "total")) {
    v <- leaftable[[nm]]
    if (!is.numeric(v) || any(!is.finite(v))) {
      return(sprintf("`leaftable$%s` must be finite numeric values", nm))
    }
  }
  bad <- leaftable$width <= 0
  if (any(bad)) {
    errs <- c(errs, sprintf(
      paste0("`leaftable$width` must be > 0 (timeframe units); not so for ",
             "timeslice(s): %s"), .leaf_preview(leaftable, timeframes, bad)))
  }
  bad <- leaftable$weight < 0
  if (any(bad)) {
    errs <- c(errs, sprintf(
      paste0("`leaftable$weight` must be >= 0 (0 leaves a timeslice out); ",
             "not so for timeslice(s): %s"),
      .leaf_preview(leaftable, timeframes, bad)))
  }
  if (length(errs) > 0L) return(errs)
  mass <- leaftable$share * leaftable$width * leaftable$weight
  bad <- abs(leaftable$total - mass) > .LENGTH_TOL * pmax(mass, 1e-12)
  if (any(bad)) {
    errs <- c(errs, sprintf(
      paste0("`leaftable$total` must equal share x width x weight; not so ",
             "for timeslice(s): %s"),
      .leaf_preview(leaftable, timeframes, bad)))
  }

  u <- meta[["units"]]
  if (length(u) > 0L) {
    uv <- suppressWarnings(as.numeric(unlist(u)))
    if (is.null(names(u)) || any(!nzchar(names(u))) || anyNA(uv) ||
        any(!is.finite(uv)) || any(uv <= 0) || anyDuplicated(names(u))) {
      return(c(errs, paste0("`meta$units` must be positive numbers (hours) ",
                            "named by timeframe")))
    }
    stray <- setdiff(names(u), timeframes)
    if (length(stray) > 0L) {
      return(c(errs, sprintf(
        "`meta$units` names timeframes the calendar does not hold: %s",
        .preview(stray))))
    }
  }
  units <- .calendar_units(meta, timeframes)
  finest <- timeframes[length(timeframes)]
  if (finest %in% names(units)) {
    unit <- units[[finest]]
    sh <- leaftable$share
    ok <- !is.na(.share_year_days(sh / unit, day = FALSE))
    if (!ok) {
      # the rows that are not the unit of the year the others agree on
      d <- unit / (24 * sh)
      good <- abs(d - round(d)) < 1e-6 & round(d) %in% .YEAR_DAYS
      if (any(good)) {
        ref <- as.numeric(names(which.max(table(round(d[good])))))
        good <- good & round(d) == ref
      }
      errs <- c(errs, sprintf(
        paste0("the share of a timeslice of timeframe `%s` must be one unit ",
               "of it: %g hour(s) of the year (%g/8760 in a 365-day year); ",
               "the hours a timeslice spans are its width and the times it ",
               "repeats its weight. Not so for timeslice(s): %s"),
        finest, unit, unit, .leaf_preview(leaftable, timeframes, !good)))
    }
  }
  if ("HOUR" %in% timeframes && !identical(finest, "HOUR") &&
      "HOUR" %in% names(leaftable)) {
    # single hours above a finer timeframe are one hour long together; a
    # block of hours (`DAY`, `NIGHT`, `PEAK`) is as long as its hours
    labs <- sub("^.*_", "", as.character(leaftable[["HOUR"]]))
    span <- .member_spans(leaftable, "HOUR", finest)
    if (!.is_hour_block(labs) &&
        is.na(.share_year_days(span, day = FALSE))) {
      errs <- c(errs, paste0(
        "the members of timeframe `HOUR` must each be one hour long ",
        "(share x width summed to 1/8760 of a 365-day year)"))
    }
  }
  errs
}
