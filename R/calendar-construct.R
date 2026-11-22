# =============================================================================
# Calendar constructors
# =============================================================================
# `calendar_from_leaftable()` is the layer-3 escape hatch: full flexibility,
# no token catalog, no name-based shortcut. Anything expressible as a
# weighted leaf table with a hierarchy is a valid calendar.
#
# Higher-level constructors (`calendar()` by name, `calendar_build()` by
# tokens) will be layered on top of this in Phase 1.2.
# =============================================================================

#' Build a Calendar from a flat table of leaf timeslices
#'
#' This is the most general way to construct a [`Calendar`]: provide the leaf
#' timeslices directly as a `data.frame`, name the timeframe columns, and
#' optionally pin down the per-timeframe vocabulary and model-level metadata.
#'
#' @section Two forms of the table:
#' The timeframe columns are read in one of two forms.
#'
#' * **Members** (`layout = "nested"`). Each timeframe column holds the member
#'   of its row at that timeframe: `MONTH` = `m01`, `DAYHOUR` = `m01_h00`. The
#'   finest column identifies the rows. This is the layout a [`Calendar`]
#'   stores, and what [`calendar_leaftable()`] returns. A column whose codes
#'   cross-cut the others (a grouping added on top) is kept as given.
#' * **Bare labels** (`layout = "bare"`). Each timeframe column holds the
#'   label of its row inside the parent: `MONTH` = `m01`, `DAYHOUR` = `h00`,
#'   repeated under every month. The members are composed from them as the
#'   `_`-joined path of the row (`m01_h00`). A `timeslice` column, when
#'   present, names the leaf timeslices instead; the labels of the finest
#'   timeframe are then kept in `meta$member_labels`, since they cannot be
#'   read off those names.
#'
#' `layout = "auto"` (default) reads the table as bare labels when it has a
#' `timeslice` column or when the finest timeframe column does not identify
#' the rows, and as members otherwise. A table of bare labels whose finest
#' column happens to be unique (quarters and months, say) is therefore taken
#' as members unless `layout = "bare"` is given.
#'
#' @section HOUR and DAYHOUR:
#' A timeframe may be given any name, with one rule for the two names of the
#' hour of the day. `HOUR` is a real hour: every member of it must hold one
#' hour of the year (share 1/8760 in a 365-day year; a subset of such a
#' calendar keeps those shares). The hours of an average day, which stand for
#' several days each, are named `DAYHOUR`. A table that names them `HOUR`
#' is an error. See the section of the same name in [`calendar_build()`].
#'
#' @param leaftable A `data.frame` with one row per leaf timeslice. Must
#'   contain:
#'   * one column per timeframe named in `timeframes`, in either form
#'     described below
#'   * `share` — numeric > 0; sums to `year_fraction`
#'   * `weight` — numeric >= 0; user-defined importance weight; 0 marks a
#'     timeslice that is kept in the calendar and left out of the sample
#'   * (optional) `width` — numeric > 0, the length of the timeslice on
#'     the time axis in units of its timeframe; when absent it is 1, and
#'     the hours the timeslice holds for a finest timeframe `DAYHOUR` (see
#'     the section on the three numbers in [`Calendar`])
#'   * (optional, bare labels only) `timeslice` — unique character ID of
#'     each leaf
#' @param timeframes Ordered character vector of timeframe names (coarsest
#'   first). Each must appear as a column in `leaftable`.
#' @param members Optional named list giving the full ordered set of values
#'   per timeframe column (members, or bare labels in that form); it fixes
#'   the member order. If `NULL`, derived from `unique(leaftable[[tf]])` in
#'   first-appearance order.
#' @param layout How the timeframe columns are read: `"auto"` (default),
#'   `"nested"` or `"bare"`; see the section below.
#' @param name,desc Calendar name and free-text description.
#' @param year_start `list(month = , day = )`; defaults to January 1.
#' @param utc_offset_minutes Integer minutes; model-local time = UTC + offset.
#' @param year_fraction Fraction of a year covered by `sum(leaftable$share)`.
#'   Defaults to `1`.
#' @param row_order `"nested"` (default) sorts the rows by timeframe, coarsest
#'   first, each in its member order (for a calendar, chronological order);
#'   `"given"` keeps the rows as supplied.
#' @param ... Additional named entries appended to `meta` (free-form).
#'
#' @return A [`Calendar`] object.
#'
#' @examples
#' # A trivial monthly calendar with weights = days in month (non-leap year)
#' df <- data.frame(
#'   MONTH  = sprintf("m%02d", 1:12),
#'   share  = c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31) / 365,
#'   weight = c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
#' )
#' cal <- calendar_from_leaftable(df, timeframes = "MONTH", name = "m12")
#' cal
#'
#' # Bare labels: two seasons by day and night
#' bare <- data.frame(
#'   SEASON = rep(c("WIN", "SUM"), each = 2),
#'   PART   = rep(c("DAY", "NIGHT"), 2),
#'   share  = 0.25
#' )
#' sn <- calendar_from_leaftable(bare, c("SEASON", "PART"), name = "s2_p2")
#' calendar_timeslices(sn)
#'
#' # A declared width: 90 quarter-hour peaks, 22.5 hours in all
#' pk <- data.frame(
#'   PART  = c("PEAK", "REST"),
#'   share = c(22.5, 8737.5) / 8760,
#'   width = c(90, 1)
#' )
#' calendar_width(calendar_from_leaftable(pk, "PART", name = "peak"))
#'
#' # The same calendar from its members
#' identical(
#'   calendar_timeslices(calendar_from_leaftable(
#'     calendar_leaftable(sn), c("SEASON", "PART"), name = "s2_p2")),
#'   calendar_timeslices(sn)
#' )
#' @export
calendar_from_leaftable <- function(leaftable,
                                 timeframes,
                                 members = NULL,
                                 name = "",
                                 desc = "",
                                 year_start = list(month = 1L, day = 1L),
                                 utc_offset_minutes = 0L,
                                 year_fraction = 1,
                                 row_order = c("nested", "given"),
                                 layout = c("auto", "nested", "bare"),
                                 ...) {
  row_order <- match.arg(row_order)
  layout <- match.arg(layout)
  if (!is.data.frame(leaftable)) {
    stop("`leaftable` must be a data.frame", call. = FALSE)
  }
  if (!is.character(timeframes) || length(timeframes) == 0L) {
    stop("`timeframes` must be a non-empty character vector", call. = FALSE)
  }
  missing_cols <- setdiff(timeframes, names(leaftable))
  if (length(missing_cols) > 0L) {
    stop("`leaftable` is missing timeframe columns: ",
         paste(missing_cols, collapse = ", "), call. = FALSE)
  }

  # Coerce timeframe columns to character (tokens are character by convention)
  for (tf in timeframes) {
    leaftable[[tf]] <- as.character(leaftable[[tf]])
  }

  if (!is.null(members) && (!is.list(members) || is.null(names(members)))) {
    stop("`members` must be a named list (one entry per timeframe)",
         call. = FALSE)
  }

  # Bare labels are composed into nested members; a table of members is
  # taken as given
  finest <- leaftable[[timeframes[length(timeframes)]]]
  if (layout == "auto") {
    layout <- if ("timeslice" %in% names(leaftable) ||
                  anyDuplicated(finest) > 0L) "bare" else "nested"
  }
  member_labels <- NULL
  if (layout == "bare") {
    for (tf in intersect(timeframes, names(members))) {
      if (!setequal(as.character(members[[tf]]), unique(leaftable[[tf]]))) {
        stop(sprintf(paste0("`members[[\"%s\"]]` must contain exactly the ",
                            "values present in `leaftable$%s`"), tf, tf),
             call. = FALSE)
      }
    }
    ids <- leaftable[["timeslice"]]
    if (!is.null(ids) && (anyNA(ids) || anyDuplicated(ids) > 0L)) {
      stop("`leaftable$timeslice` must be unique and not missing",
           call. = FALSE)
    }
    res <- .nested_from_bare(leaftable, timeframes, members,
                             leaf_ids = leaftable[["timeslice"]])
    leaftable <- res$leaftable
    members <- res$members
    member_labels <- res$member_labels
  } else if ("timeslice" %in% names(leaftable)) {
    stop("`layout = \"nested\"` takes no `timeslice` column: the finest ",
         "timeframe column names the leaf timeslices", call. = FALSE)
  }

  if (!"share" %in% names(leaftable)) {
    stop("`leaftable` is missing required column `share`", call. = FALSE)
  }
  if (!"weight" %in% names(leaftable)) {
    # default: hours per year
    leaftable$weight <- as.numeric(leaftable$share) * 8760
  }

  # Build members in first-appearance order if not supplied
  if (is.null(members)) {
    members <- lapply(stats::setNames(timeframes, timeframes),
                     function(tf) unique(leaftable[[tf]]))
  } else {
    # Fill in any missing timeframes from the data
    for (tf in setdiff(timeframes, names(members))) {
      members[[tf]] <- unique(leaftable[[tf]])
    }
  }

  if (row_order == "nested") {
    leaftable <- leaftable[.nested_row_order(leaftable, timeframes, members), ,
                           drop = FALSE]
    rownames(leaftable) <- NULL
  }

  extra_names <- names(list(...))
  if (any(c("leaves", "levels") %in% extra_names)) {
    stop("arguments `leaves`/`levels` were renamed `leaftable`/`members` ",
         "(2026-08 lattice); update the call", call. = FALSE)
  }
  meta <- list(
    name               = as.character(name),
    desc               = as.character(desc),
    year_start         = year_start,
    utc_offset_minutes = as.integer(utc_offset_minutes),
    year_fraction      = as.numeric(year_fraction)
  )
  extra <- list(...)
  if (length(extra) > 0L) meta <- utils::modifyList(meta, extra)
  if (!is.null(member_labels)) meta$member_labels <- member_labels

  Calendar(
    leaftable     = leaftable,
    timeframes = timeframes,
    members     = members,
    meta       = meta
  )
}

#' Row order of a leaftable: by each frame, coarsest first, in member order
#'
#' Unassigned (`NA`) codes sort last; ties keep their given order.
#' @noRd
.nested_row_order <- function(leaftable, frames, members) {
  keys <- lapply(frames, function(f) {
    match(as.character(leaftable[[f]]), as.character(members[[f]]))
  })
  do.call(order, c(keys, list(na.last = TRUE, method = "radix")))
}
