# =============================================================================
# The data link -- which Calendar a column of timeslices is on
# =============================================================================
# Timeslice labels do not say which calendar they come from: `d001_h00` is a
# timeslice of every calendar built on YDAY and HOUR, full or sampled. The
# link, kept in `nestedscales` (0.3.0 on), records the calendar on the column
# itself. This file is the temporal front end, and the bridge that lets the
# verbs here read the link when the installed `nestedscales` has it and behave
# as before when it does not.
# =============================================================================

#' A function of `nestedscales`, or NULL when the installed version lacks it
#' @noRd
.ns_fun <- function(name) {
  get0(name, envir = asNamespace("nestedscales"), inherits = FALSE)
}

#' Read the link of a table keyed by timeslice
#' @noRd
.ts_link_enter <- function(x, calendar, key = NULL) {
  f <- .ns_fun("scale_link_enter")
  if (is.null(f)) return(list(data = x, key = key, tags = NULL))
  f(x, calendar, key = key, source = "timeslice")
}

#' @noRd
.ts_link_exit <- function(out, link, calendar = NULL, column = "timeslice") {
  f <- .ns_fun("scale_link_exit")
  if (is.null(f) || is.null(link$tags)) return(out)
  new <- if (is.null(calendar)) {
    list()
  } else {
    stats::setNames(list(list(scale = calendar, frame = "timeslice")), column)
  }
  f(out, link, new)
}

#' Stop when a vector of timeslices is bound to another calendar
#' @noRd
.ts_check_unit <- function(tsl, calendar) {
  if (!inherits(tsl, "scale_unit")) return(invisible())
  f <- .ns_fun("scale_id")
  if (is.null(f)) return(invisible())
  id <- f(.as_calendar(calendar))
  hash <- function(z) sub("^.*@", "", z)
  if (!identical(hash(attr(tsl, "id")), hash(id))) {
    .stop("the timeslices are bound to calendar %s, not to %s",
          attr(tsl, "id"), id)
  }
  invisible()
}

#' Bind a table to a Calendar
#'
#' Records, on the timeslice column itself, which [`Calendar`] its labels
#' belong to. The labels alone cannot say that: `d001_h00` is a timeslice of
#' every calendar built on days and hours, whether a full year or a sample
#' of it. A bound column still behaves as a character vector and keeps the
#' link through row subsetting, `mutate()`, grouping, joins and row binding.
#' [`recast_calendar()`], [`recast_to_timebase()`], [`join_calendar()`] and
#' the `tsl2*()` conversions then stop when the data is bound to a different
#' calendar than the one they are given, and `recast_calendar()` binds its
#' result to the target calendar. Data that was never bound is handled as
#' before.
#'
#' Every label is checked when binding; one that is not a timeslice of the
#' calendar is an error. `calendar_link()` reports what a table is bound to,
#' and `calendar_id()` gives the identity the link stores: the calendar's
#' name and a hash of its structure (timeframes and timeslices, not shares
#' or weights). `nestedscales::unbind_scale()` returns the columns to plain
#' character.
#'
#' The link needs `nestedscales` 0.3.0 or later.
#'
#' @param data A `data.frame`, tibble or `data.table`.
#' @param calendar The [`Calendar`] the labels belong to.
#' @param cols Which columns to bind. `NULL` (default) binds the `timeslice`
#'   column and any column named after a timeframe. Otherwise a character
#'   vector of `"timeslice"` or timeframe names, named by column where the
#'   column is called something else: `c(slice = "timeslice")`.
#'
#' @return `bind_calendar()` returns `data`; `calendar_link()` a
#'   `data.frame` with one row per bound column (`column`, `scale`, `frame`,
#'   `id`); `calendar_id()` a single string.
#'
#' @examplesIf exists("bind_scale", asNamespace("nestedscales"))
#' cal <- calendar("m12_h24")
#' calendar_id(cal)
#' d <- data.frame(timeslice = calendar_timeslices(cal)[1:3], load = 1:3)
#' b <- bind_calendar(d, cal)
#' calendar_link(b)
#' # the same labels, another calendar: refused
#' other <- filter_calendar(cal, "MONTH", "m01")
#' try(join_calendar(b, other, timeframes = "MONTH"))
#' @export
bind_calendar <- function(data, calendar, cols = NULL) {
  .check_calendar(calendar)
  f <- .ns_fun("bind_scale")
  if (is.null(f)) .stop("bind_calendar() needs nestedscales >= 0.3.0")
  f(data, calendar, cols = cols)
}

#' @rdname bind_calendar
#' @export
calendar_link <- function(data) {
  f <- .ns_fun("scale_link")
  if (is.null(f)) {
    return(data.frame(column = character(), scale = character(),
                      frame = character(), id = character(),
                      stringsAsFactors = FALSE))
  }
  f(data)
}

#' @rdname bind_calendar
#' @export
calendar_id <- function(calendar) {
  .check_calendar(calendar)
  f <- .ns_fun("scale_id")
  if (is.null(f)) .stop("calendar_id() needs nestedscales >= 0.3.0")
  f(calendar)
}
