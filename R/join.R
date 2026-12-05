# =============================================================================
# join_calendar() -- attach a calendar to a dataset
# =============================================================================
# The attachment step: adds a timeslice-label column NAMED AFTER THE CALENDAR
# (meta$name), so several calendars can live side by side on one dataset --
# and the pair of label columns is itself a direct conversion route between
# those calendars. Works from either end of the base route:
#
#   * datetime-keyed data  -> labels computed on the base grid
#   * timeslice-keyed data -> labels validated against the calendar
#
# Optional timeframe / share / weight columns come prefixed "<name>." so a
# second calendar never collides with the first. Runs as a dplyr join
# against a small in-memory frame, so any supported backend works
# (see R/backend.R).
# =============================================================================

#' Attach a calendar to a dataset
#'
#' Adds a timeslice column named after the calendar (its
#' `meta$name`), plus optionally the calendar's timeframe columns, their
#' token labels and the four length columns, all prefixed `"<name>."`. A
#' timeframe
#' column holds the member of the row at that timeframe (`m01_h00` at
#' `HOUR`); `tokens = TRUE` adds the token label (`h00`) beside it, which is
#' what an hour-of-day or month axis needs. Because every calendar attaches
#' under its own name, several calendars can be joined to the same dataset
#' -- and a dataset carrying two label columns is a direct crosswalk
#' between those calendars.
#'
#' The key is auto-detected: an existing column named like the calendar is
#' used as-is; else a `timeslice` column (labels validated against the
#' calendar, with a warning for unknown codes); else a `datetime` column
#' (labels computed on the base grid via [`datetime_to_timeslice()`] --
#' this is how a calendar is attached to raw datetime observations).
#' Existing columns are never overwritten; the join errors instead.
#'
#' @param data The dataset, in any supported backend (see
#'   [`recast_calendar()`]'s Backends section).
#' @param calendar A named [`Calendar`].
#' @param key Key column of `data`: a timeslice-label column, or a POSIXct
#'   datetime column. `NULL` (default) auto-detects as described above.
#' @param timeframes Character vector of the calendar's timeframes to
#'   attach as `"<name>.<TIMEFRAME>"` columns (default: none). `TRUE`
#'   attaches all of them. The columns hold members.
#' @param tokens Also attach the token label of each attached timeframe as
#'   `"<name>.token.<TIMEFRAME>"` (default `FALSE`): `h00` for the member
#'   `m01_h00`. With `as_factor`, an ordered factor in vocabulary order.
#' @param meta Attach the length columns of the leaftable as
#'   `"<name>.share"`, `"<name>.width"`, `"<name>.weight"` and
#'   `"<name>.total"` (default `FALSE`). The part of the year a timeslice
#'   stands for is `"<name>.total"` (see [`Calendar`]).
#' @param as_factor Attach timeframe columns as vocabulary-ordered factors
#'   (default `TRUE`) or plain character. (Lazy backends store them as
#'   dictionary/character columns.)
#' @param year Model year(s) for the base grid when attaching by datetime.
#'   Default: the span of years observed in the data, padded one year each
#'   side; missing datetimes take no part in the span, and a table without
#'   any datetime (zero rows included) needs no year.
#' @param by,tz Base-grid resolution and time zone for the datetime route,
#'   as in [`expand_calendar()`].
#' @param collect For lazy inputs: materialise (`TRUE`) or return the
#'   query (default).
#'
#' @return `data` with the new column(s) appended, in the input's class
#'   (lazy in, lazy out). Rows keep their order and the columns of `data`
#'   theirs; the new columns follow in a fixed order: the calendar column
#'   `"<name>"` (absent when `data` already has it and it is the key), the
#'   `"<name>.<TIMEFRAME>"` columns in the order of `timeframes`, the
#'   `"<name>.token.<TIMEFRAME>"` columns in the same order, then
#'   `"<name>.share"`, `"<name>.width"`, `"<name>.weight"` and
#'   `"<name>.total"`. A zero-row `data` returns zero rows with the same
#'   columns.
#'
#' @examples
#' cal <- calendar("m12_h24")
#' x <- data.frame(timeslice = calendar_timeslices(cal), load = 1)
#' head(join_calendar(x, cal))                    # adds `m12_h24`
#' head(join_calendar(x, cal, timeframes = TRUE)) # + m12_h24.MONTH, ...
#' # ... and the token labels: m12_h24.token.HOUR is the hour of the day
#' head(join_calendar(x, cal, timeframes = "HOUR", tokens = TRUE))
#'
#' # two calendars on one dataset = a direct crosswalk between them
#' xt <- data.frame(datetime = seq(as.POSIXct("2021-01-01", tz = "UTC"),
#'                                 by = "hour", length.out = 48), v = 1)
#' xt <- join_calendar(xt, calendar("m12_h24"))
#' xt <- join_calendar(xt, calendar("q4_h24"))
#' head(xt)
#' @export
join_calendar <- function(data, calendar, key = NULL, timeframes = NULL,
                          meta = FALSE, as_factor = TRUE,
                          year = NULL, by = NULL, tz = "UTC",
                          collect = NULL, tokens = FALSE) {
  calendar <- .check_calendar(calendar)
  data <- .ts_plain(data)
  backend <- .ts_backend(data)
  if (is.na(backend)) {
    .stop(paste0("`data` must be a data.frame, tibble, data.table, or an ",
                 "arrow table/dataset/query"))
  }
  cal_nm <- .calendar_name(calendar)
  schema <- .ts_schema(data)

  leaves <- S7::prop(calendar, "leaftable")
  leaf_ids <- .leaf_ids(calendar)
  tfs    <- S7::prop(calendar, "timeframes")
  levels <- S7::prop(calendar, "members")

  # -- resolve the key and the attach mode ------------------------------------
  if (is.null(key)) {
    key <- if (cal_nm %in% names(schema)) cal_nm
           else if ("timeslice" %in% names(schema)) "timeslice"
           else if ("datetime" %in% names(schema)) "datetime"
           else .stop(paste0("`data` has no `%s`, `timeslice`, or `datetime` ",
                             "column; pass `key=`"), cal_nm)
  }
  if (!key %in% names(schema)) {
    .stop("`data` has no column named `%s`; pass `key=`", key)
  }
  dtm_route <- inherits(schema[[key]], c("POSIXct", "POSIXt", "Date"))

  # -- what gets attached -----------------------------------------------------
  if (isTRUE(timeframes)) timeframes <- tfs
  if (!is.null(timeframes) && !isFALSE(timeframes)) {
    bad <- setdiff(timeframes, tfs)
    if (length(bad) > 0L) {
      .stop("not timeframes of this calendar: %s", .preview(bad))
    }
  } else {
    timeframes <- character(0)
  }
  new_cols <- c(if (key != cal_nm) cal_nm,
                paste0(cal_nm, ".", timeframes),
                if (isTRUE(tokens)) paste0(cal_nm, ".token.", timeframes),
                if (isTRUE(meta)) paste0(cal_nm, ".", .LENGTH_COLS))
  clash <- intersect(new_cols, names(schema))
  if (length(clash) > 0L) {
    .stop(paste0("attaching calendar \"%s\" would overwrite existing ",
                 "column(s): %s"), cal_nm, .preview(clash))
  }
  if (length(new_cols) == 0L) {
    return(data)   # label column already there, nothing else requested
  }

  # -- the in-memory attach frame ---------------------------------------------
  attach_df <- data.frame(.ts_label = leaf_ids,
                          stringsAsFactors = FALSE)
  for (tf in timeframes) {
    col <- leaves[[tf]]
    attach_df[[paste0(cal_nm, ".", tf)]] <-
      if (as_factor) factor(col, levels = levels[[tf]]) else col
  }
  if (isTRUE(tokens)) {
    for (tf in timeframes) {
      lab <- .token_labels(calendar, tf)
      attach_df[[paste0(cal_nm, ".token.", tf)]] <- if (as_factor) {
        factor(lab, levels = .token_vocab(calendar, tf), ordered = TRUE)
      } else {
        lab
      }
    }
  }
  if (isTRUE(meta)) {
    for (cc in .LENGTH_COLS) {
      attach_df[[paste0(cal_nm, ".", cc)]] <- leaves[[cc]]
    }
  }

  xq <- .ts_lazy(data, backend)

  if (dtm_route) {
    # datetime -> label via the base grid
    grid <- .ts_datetime_grid(xq, key, calendar, year, by, tz)
    grid <- grid[, c("datetime", "timeslice")]
    names(grid) <- c(key, ".ts_label")
    out <- dplyr::left_join(xq, grid, by = key, na_matches = "na")
  } else {
    # label-keyed: validate and (if needed) copy under the calendar's name
    keys <- .ts_pull(
      dplyr::distinct(dplyr::select(xq, dplyr::all_of(key))))[[key]]
    keys <- unique(stats::na.omit(as.character(keys)))
    if (!any(keys %in% leaf_ids)) {
      .stop("no rows of `data` matched the calendar's timeslices; check `key=`")
    }
    unknown <- setdiff(keys, leaf_ids)
    if (length(unknown) > 0L) {
      .warn("%d code(s) in `data$%s` are not timeslices of the calendar: %s",
            length(unknown), key, .preview(unknown))
    }
    lab_map <- data.frame(k = leaf_ids, .ts_label = leaf_ids,
                          stringsAsFactors = FALSE)
    names(lab_map)[1] <- key
    out <- dplyr::left_join(xq, lab_map, by = key, na_matches = "na")
  }

  if (ncol(attach_df) > 1L) {
    out <- dplyr::left_join(out, attach_df, by = ".ts_label",
                            na_matches = "na")
  }
  if (key != cal_nm) {
    out <- dplyr::rename(out, !!rlang::sym(cal_nm) := !!rlang::sym(".ts_label"))
  } else {
    out <- dplyr::select(out, -dplyr::all_of(".ts_label"))
  }
  .ts_restore(out, backend, collect = collect)
}
