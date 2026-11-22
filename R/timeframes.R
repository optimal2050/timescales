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
#' plus week-related axes. `HOUR` and `DAYHOUR` are both the hour of the day
#' (0-23); as timeframes of a calendar, `HOUR` holds real hours of the year
#' and `DAYHOUR` the hours of an average day (see [`calendar_build()`]).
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
  "HOUR",    # Hour of day (0-23); in a calendar, one real hour of the year
  "DAYHOUR", # Hour of an average day (0-23); in a calendar, a group of hours
  "MINUTE",  # Minute of hour (0-59)
  "SECOND",  # Second of minute (0-59)
  "WDAY",    # Day of week (1-7; numbering depends on `week_start`)
  "WHOUR",   # Hour of week (0-167, Monday-first ISO)
  "MWEEK",   # Week of month (1-5, calendar-grid aligned to WDAY)
  "WEEK",    # Week of year (1-53)
  "SEASON",  # Meteorological season (1-4: WIN=Dec-Feb, SPR, SUM, FAL)
  "DAYTYPE", # Day type (1-2: WORKDAY=Mon-Fri, WEEKEND)
  "HOURTYPE" # Hour type (1-3: DAY, NIGHT=h22-h05, PEAK=h17-h20)
)

# Enum label sets for the derived type axes. The numeric codes returned by
# the extractors index these vectors, so token vocabularies in this order
# work with the positional fallback in datetime_to_timeslice().
.SEASON_LABELS   <- c("WIN", "SPR", "SUM", "FAL")
.DAYTYPE_LABELS  <- c("WORKDAY", "WEEKEND")
.HOURTYPE_LABELS <- c("DAY", "NIGHT", "PEAK")

# Internal: lubridate-based extractors -----------------------------------------
.TIMEFRAME_EXTRACTORS <- list(
  YEAR    = lubridate::year,
  QUARTER = lubridate::quarter,
  MONTH   = lubridate::month,
  MDAY    = lubridate::mday,
  YDAY    = lubridate::yday,
  HOUR    = lubridate::hour,
  DAYHOUR = lubridate::hour,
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
    # DAY = 1 (default), NIGHT = 2 (h22-h05), PEAK = 3 (h17-h20)
    h <- lubridate::hour(x)
    ifelse(h >= 17L & h <= 20L, 3L, ifelse(h >= 22L | h <= 5L, 2L, 1L))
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
  DAYHOUR = function(x) sprintf("h%02d", x),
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
  DAYHOUR  = 0L,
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
#' string. With a calendar, `HOUR` and `DAYHOUR` both ask for the hour of the
#' day and are read from whichever of the two timeframes the calendar holds.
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
#' * `HOUR` and `DAYHOUR`: 0-23, the hour of the day. The two names differ
#'   only as timeframes of a calendar (see [`calendar_build()`]).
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

  if (!timeframe %in% CORE_TIMEFRAMES) {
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
  tok <- if (!is.null(calendar)) {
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
  if (!tf %in% CORE_TIMEFRAMES) {
    .stop("unsupported %s: \"%s\". Must be one of: %s",
          arg, timeframe, paste(CORE_TIMEFRAMES, collapse = ", "))
  }
  tf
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
  timeframe <- .own_hour_timeframe(tfs, timeframe)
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
# HOUR and DAYHOUR
# -----------------------------------------------------------------------------
# Both are the hour of the day, labelled h00..h23. In a calendar `HOUR` is one
# real hour of the year: its members are dated hours, each 1/8760 of a 365-day
# year. `DAYHOUR` is the hour of an average day, a member that stands for that
# hour on every day of its parent (a month, a season, a weekday).

.HOUR_TIMEFRAMES <- c("HOUR", "DAYHOUR")

# Day counts of the year lengths a calendar of dated days can have
.YEAR_DAYS <- 360:366

#' The registry name of a timeframe: `DAYHOUR` is `HOUR` there
#' @noRd
.canonical_timeframe <- function(timeframe) {
  timeframe[timeframe == "DAYHOUR"] <- "HOUR"
  timeframe
}

#' The hour-of-day timeframe a calendar holds, for a request of either name
#'
#' `timeframe` is returned unchanged unless it is one of the two hour-of-day
#' names and `tfs` holds only the other one.
#' @noRd
.own_hour_timeframe <- function(tfs, timeframe) {
  if (!timeframe %in% .HOUR_TIMEFRAMES || timeframe %in% tfs) {
    return(timeframe)
  }
  other <- setdiff(.HOUR_TIMEFRAMES, timeframe)
  if (other %in% tfs) other else timeframe
}

#' Whether shares are each one hour of a year
#'
#' `TRUE` when all `share` values are equal and one of them is `1 / (24 * D)`
#' for a year of `D` days (`.YEAR_DAYS`). A calendar built with a
#' `year_fraction` other than 1 scales its shares, so the share relative to
#' `year_fraction` is accepted as well.
#' @noRd
.is_year_hour <- function(share, year_fraction = 1) {
  if (!is.numeric(share) || length(share) == 0L || anyNA(share)) {
    return(FALSE)
  }
  rng <- range(share)
  if (rng[1L] <= 0 || rng[2L] - rng[1L] > 1e-9 * rng[2L]) return(FALSE)
  one <- function(s) {
    d <- 1 / (24 * s)
    abs(d - round(d)) < 1e-6 && round(d) %in% .YEAR_DAYS
  }
  if (one(rng[1L])) return(TRUE)
  yf <- year_fraction %||% 1
  is.numeric(yf) && length(yf) == 1L && is.finite(yf) && yf > 0 &&
    yf != 1 && one(rng[1L] / yf)
}

#' The shares of the members of a timeframe column of a leaftable
#' @noRd
.member_shares <- function(leaftable, timeframe, finest) {
  if (identical(timeframe, finest)) return(leaftable$share)
  as.numeric(rowsum(leaftable$share, as.character(leaftable[[timeframe]]),
                    reorder = FALSE))
}

#' Whether a table holds a timeframe `HOUR` that is not one of real hours
#'
#' `TRUE` when `timeframes` holds `HOUR` and the shares of its members are
#' not each one hour of a year: the hours of an average day, which belong to
#' the timeframe `DAYHOUR`.
#' @noRd
.hour_is_dayhour <- function(leaftable, timeframes, year_fraction = 1) {
  if (!"HOUR" %in% timeframes || !is.data.frame(leaftable) ||
      !all(c("HOUR", "share") %in% names(leaftable)) ||
      !is.numeric(leaftable$share)) {
    return(FALSE)
  }
  sh <- .member_shares(leaftable, "HOUR", timeframes[length(timeframes)])
  !.is_year_hour(sh, year_fraction)
}

#' Whether the tokens of a chain enumerate the hours of a year
#'
#' `defs` are the token definitions up to and including an hourly token.
#' `TRUE` when every one of them has equal shares and their product has
#' `24 * D` members for a year of `D` days: a token of dated days (`d365`)
#' followed by `h24`.
#' @noRd
.tokens_enumerate_hours <- function(defs) {
  n <- 1
  for (d in defs) {
    e <- d$expand()
    if (diff(range(e$share)) > 1e-12) return(FALSE)
    n <- n * nrow(e)
  }
  n %% 24 == 0 && (n / 24) %in% .YEAR_DAYS
}

#' The timeframes of a chain of tokens, coarse first
#'
#' Each token gives the timeframe it is registered with, except an hourly
#' token (registered as `HOUR`): it gives `HOUR` when the chain down to it
#' enumerates the hours of a year and `DAYHOUR` otherwise.
#' @noRd
.chain_timeframes <- function(defs) {
  tfs <- vapply(defs, `[[`, character(1), "timeframe", USE.NAMES = FALSE)
  i <- match("HOUR", tfs)
  if (!is.na(i) && !.tokens_enumerate_hours(defs[seq_len(i)])) {
    tfs[i] <- "DAYHOUR"
  }
  tfs
}

# -----------------------------------------------------------------------------
# Width: the length of one occurrence of a timeslice, in hours
# -----------------------------------------------------------------------------
# `share` times the hours of the year is everything a timeslice stands for.
# `width` is one occurrence of it: a `DAYHOUR` member of `s4_h24` stands for
# 90 hours and is one hour wide. The number of occurrences is the ratio.

# Relative tolerance of the upper bound of `width`
.WIDTH_TOL <- 1e-8

#' The day count of the year that equal shares are one day or one hour of
#'
#' `NA` unless all `share` values are equal and one of them is `1 / D` or
#' `1 / (24 * D)` for a year of `D` days (`.YEAR_DAYS`). As in
#' `.is_year_hour()`, the share relative to `year_fraction` is tried as well.
#' @noRd
.share_year_days <- function(share, year_fraction = 1) {
  if (!is.numeric(share) || length(share) == 0L || anyNA(share)) {
    return(NA_integer_)
  }
  rng <- range(share)
  if (rng[1L] <= 0 || rng[2L] - rng[1L] > 1e-9 * rng[2L]) return(NA_integer_)
  yf <- year_fraction %||% 1
  scaled <- is.numeric(yf) && length(yf) == 1L && is.finite(yf) && yf > 0 &&
    yf != 1
  for (k in c(1, if (scaled) yf)) {
    for (per_day in c(24, 1)) {
      d <- k / (per_day * rng[1L])
      if (abs(d - round(d)) < 1e-6 && round(d) %in% .YEAR_DAYS) {
        return(as.integer(round(d)))
      }
    }
  }
  NA_integer_
}

#' The hours of the year a leaftable partitions
#'
#' `24 * D` when the members of a timeframe, finest first, are each one day
#' or one hour of a year of `D` days (`d366_h24`: 8784, `m12_md360`: 8640,
#' `w52_h168`: 8736); 8760 otherwise.
#' @noRd
.year_hours <- function(leaftable, timeframes, year_fraction = 1) {
  finest <- timeframes[length(timeframes)]
  for (tf in rev(timeframes)) {
    d <- .share_year_days(.member_shares(leaftable, tf, finest),
                          year_fraction)
    if (!is.na(d)) return(24 * d)
  }
  8760
}

#' Whether a leaftable and its timeframes can be given a width
#' @noRd
.width_ready <- function(leaftable, timeframes) {
  is.data.frame(leaftable) && is.numeric(leaftable[["share"]]) &&
    is.character(timeframes) && length(timeframes) > 0L &&
    !anyNA(timeframes) && all(timeframes %in% names(leaftable))
}

#' The hours every leaf timeslice stands for: share times the year hours
#' @noRd
.leaf_hours <- function(leaftable, timeframes, year_fraction = 1) {
  leaftable$share * .year_hours(leaftable, timeframes, year_fraction)
}

#' The width of a leaf timeslice when none is declared
#'
#' One occurrence: all the hours the timeslice stands for. The hours of a
#' average day (finest timeframe `DAYHOUR`) are one hour wide, or as wide as
#' the hours they stand for when that is less.
#' @noRd
.default_width <- function(leaftable, timeframes, year_fraction = 1) {
  full <- .leaf_hours(leaftable, timeframes, year_fraction)
  if (identical(timeframes[length(timeframes)], "DAYHOUR")) {
    return(pmin(1, full))
  }
  full
}

#' A leaftable with its `width` column, filled by the default when absent
#'
#' The column is placed after `weight`. A table that cannot be given a width
#' (no numeric `share`, a timeframe column missing) is returned as it is.
#' @noRd
.with_width <- function(leaftable, timeframes, year_fraction = 1) {
  if (!.width_ready(leaftable, timeframes) ||
      "width" %in% names(leaftable) || anyNA(leaftable$share)) {
    return(leaftable)
  }
  width <- .default_width(leaftable, timeframes, year_fraction)
  at <- match("weight", names(leaftable))
  if (is.na(at)) at <- match("share", names(leaftable))
  cols <- names(leaftable)
  leaftable$width <- width
  leaftable[c(cols[seq_len(at)], "width", cols[-seq_len(at)])]
}

#' The validator's messages on the `width` column, or `character()`
#'
#' `0 < width <= share * year hours`, the upper bound with the relative
#' tolerance `.WIDTH_TOL`.
#' @noRd
.width_errors <- function(leaftable, timeframes, year_fraction = 1) {
  w <- leaftable$width
  if (!is.numeric(w) || any(!is.finite(w))) {
    return("`leaftable$width` must be finite numeric values (hours)")
  }
  full <- .leaf_hours(leaftable, timeframes, year_fraction)
  ids <- as.character(leaftable[[timeframes[length(timeframes)]]])
  errs <- character()
  low <- w <= 0
  if (any(low)) {
    errs <- c(errs, sprintf(
      "`leaftable$width` must be > 0 hours; not so for timeslice(s): %s",
      .preview(ids[low])))
  }
  high <- w > full * (1 + .WIDTH_TOL)
  if (any(high)) {
    i <- which(high)[1L]
    errs <- c(errs, sprintf(
      paste0("`leaftable$width` must not exceed the hours a timeslice ",
             "stands for (share x %g hours of the year); it does for ",
             "timeslice(s): %s (%s: width %g, %g hours)"),
      .year_hours(leaftable, timeframes, year_fraction),
      .preview(ids[high]), ids[i], w[i], full[i]))
  }
  errs
}

#' The `year_fraction` the shares of a calendar may be scaled by
#'
#' A calendar built with `year_fraction` scales its shares; a subset keeps
#' the shares of its source and only records their sum, so for a subset the
#' shares are read as they are.
#' @noRd
.share_scale <- function(meta) {
  if (!is.list(meta) || !is.null(meta[["coverage"]])) return(1)
  meta[["year_fraction"]] %||% 1
}
