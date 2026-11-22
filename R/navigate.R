# =============================================================================
# Navigation, queries and subsetting on a Calendar
# =============================================================================
# The mirror of geoscales' navigation family (geoscale_children(),
# geoscale_family(), filter_geoscale(), ...) on the time hierarchy.
# Timeframes nest strictly — every finer timeframe partitions the
# coarser one — so everything here is a closure over `@leaftable`:
# each timeframe column holds the member (node) of its row, member
# relationships are read off the leaf table, canonical order comes from
# `@members`.
#
# Naming: properties/queries are calendar_*(); object transforms are
# verb_calendar() (filter_calendar, prune_calendar in base-calendar.R).
# =============================================================================

#' Calendar hierarchy queries
#'
#' Read-only queries on the timeframe hierarchy of a [Calendar] —
#' the time-side mirror of `geoscales::geoscale_geoframes()` and friends.
#'
#' * `calendar_timeframes()` — hierarchy names, coarsest first.
#' * `calendar_rank()` — position of a timeframe (1 = coarsest);
#'   `NA` for unknown names.
#' * `calendar_timeslices()` — with a `timeframe`, its members in
#'   canonical order: the nodes of the hierarchy at that timeframe (`m01`
#'   at `MONTH`, `m01_h00` at `HOUR`), which are the leaf timeslices of
#'   `prune_calendar(x, timeframe)`. Without, the leaf timeslices.
#' * `names()` on a Calendar returns the timeframe names (identical to
#'   `calendar_timeframes()`), NOT the leaftable column names.
#'
#' @param x A [Calendar].
#' @param timeframe A timeframe name (see `calendar_timeframes()`).
#' @param finest `calendar_timeframes()` only: return just the finest
#'   timeframe (the leaf layer) instead of the full ordered vector — the
#'   twin of `geoscales::geoscale_geoframes(x, finest = TRUE)`.
#' @return `calendar_timeframes()` and `calendar_timeslices()` return a
#'   character vector; `calendar_rank()` an integer.
#' @examples
#' cal <- calendar("q4_h24")
#' calendar_timeframes(cal)
#' calendar_rank(cal, "HOUR")
#' calendar_timeslices(cal, "QUARTER")
#' head(calendar_timeslices(cal, "HOUR"))
#' @name calendar_queries
NULL

#' @rdname calendar_queries
#' @export
calendar_timeframes <- function(x, finest = FALSE) {
  x <- .check_calendar(x)
  nestedscales::scale_frames(x, finest = finest)
}

#' @rdname calendar_queries
#' @export
calendar_rank <- function(x, timeframe) {
  x <- .check_calendar(x)
  nestedscales::scale_rank(x, timeframe)
}

#' @rdname calendar_queries
#' @export
calendar_timeslices <- function(x, timeframe = NULL) {
  x <- .check_calendar(x)
  if (is.null(timeframe)) {
    return(.leaf_ids(x))
  }
  .check_leaf_timeframe(x, timeframe)
  # the validator guarantees members[[tf]] == values present, so the
  # member set IS the canonical ordered node set
  S7::prop(x, "members")[[timeframe]]
}

#' The leaftable of a Calendar
#'
#' The one-row-per-timeslice table the calendar is built on, as a plain
#' `data.frame` — the exported accessor to prefer over reaching for
#' `x@leaftable` (the twin of `geoscales::geoscale_leaftable()`).
#' `as.data.frame()` and `ggplot2::fortify()` on a Calendar are
#' equivalent, so `ggplot(cal) + geom_*()` pipelines work directly.
#'
#' @param x A [Calendar].
#' @param row.names,optional Ignored (S3 signature compatibility).
#' @param model A [Calendar] (the `fortify()` generic's argument name).
#' @param data Ignored (S3 signature compatibility).
#' @param ... Ignored.
#' @return A `data.frame`: one row per timeslice, with the timeframe
#'   columns plus `share` and `weight`. Each timeframe column holds the
#'   member of the row at that timeframe; the finest one holds the leaf
#'   timeslices.
#' @examples
#' head(calendar_leaftable(calendar("m12")))
#' head(as.data.frame(calendar("m12")))
#' @export
calendar_leaftable <- function(x) {
  x <- .check_calendar(x)
  nestedscales::scale_leaftable(x)
}

#' @rdname calendar_leaftable
#' @export
#' @method as.data.frame Calendar
as.data.frame.Calendar <- function(x, row.names = NULL, optional = FALSE,
                                   ...) {
  calendar_leaftable(x)
}

S7::method(as.data.frame, Calendar) <- as.data.frame.Calendar

#' @rdname calendar_leaftable
#' @export
`as.data.frame.timescales::Calendar` <- as.data.frame.Calendar

#' All ancestor-descendant pairs of a Calendar hierarchy
#'
#' One row per (ancestor member, descendant member) pair across
#' EVERY ordered timeframe pair — not just adjacent ones. The time-side
#' twin of `geoscales::geoscale_ancestry()`; [calendar_family()] is the
#' adjacent-pairs-only view.
#'
#' @param x A [Calendar].
#' @return `data.frame(parent_timeframe, parent, child_timeframe, child)`.
#' @examples
#' head(calendar_ancestry(calendar("q4_h24")))
#' @export
calendar_ancestry <- function(x) {
  x <- .check_calendar(x)
  out <- .timeframe_cols(nestedscales::scale_ancestry(x))
  out <- out[order(out$parent_timeframe, out$parent,
                   out$child_timeframe, out$child), , drop = FALSE]
  rownames(out) <- NULL
  out
}

# nestedscales names the frame columns `parent_frame`/`child_frame`.
#' @noRd
.timeframe_cols <- function(d) {
  names(d) <- sub("_frame$", "_timeframe", names(d))
  d
}

#' Immediate parent-child pairs of a Calendar hierarchy
#'
#' One row per (parent member, child member) pair between each
#' consecutive timeframe pair — the time-side mirror of
#' `geoscales::geoscale_family()`. Members are nodes of the hierarchy, so
#' every child has exactly one parent: the parent of `m01_h00` at `MONTH`
#' is `m01`.
#'
#' @param x A [Calendar].
#' @param parent,child Optional timeframe names restricting the output
#'   to one hierarchy step.
#' @return `data.frame(parent_timeframe, parent, child_timeframe, child)`.
#' @examples
#' calendar_family(calendar("q4_h24"))
#' @export
calendar_family <- function(x, parent = NULL, child = NULL) {
  x <- .check_calendar(x)
  tfs <- S7::prop(x, "timeframes")
  if (length(tfs) < 2L) {
    return(data.frame(parent_timeframe = character(), parent = character(),
                      child_timeframe = character(), child = character(),
                      stringsAsFactors = FALSE))
  }
  pairs <- Map(c, tfs[-length(tfs)], tfs[-1L])
  if (!is.null(parent)) {
    .check_leaf_timeframe(x, parent, arg = "parent")
    pairs <- Filter(function(p) p[1] == parent, pairs)
  }
  if (!is.null(child)) {
    .check_leaf_timeframe(x, child, arg = "child")
    pairs <- Filter(function(p) p[2] == child, pairs)
  }
  if (length(pairs) == 0L) {
    return(data.frame(parent_timeframe = character(), parent = character(),
                      child_timeframe = character(), child = character(),
                      stringsAsFactors = FALSE))
  }
  # Kept local rather than delegated: pairs come out in leaftable order,
  # which nestedscales::scale_family() (sorted by code) does not reproduce.
  leaves <- S7::prop(x, "leaftable")
  out <- lapply(pairs, function(p) {
    u <- unique(leaves[, p, drop = FALSE])
    data.frame(parent_timeframe = p[1], parent = as.character(u[[1]]),
               child_timeframe = p[2], child = as.character(u[[2]]),
               stringsAsFactors = FALSE)
  })
  do.call(rbind, c(out, list(make.row.names = FALSE)))
}

# A timeframe that exists as a leaves column ("ANNUAL" passes
# .check_timeframe but is the implicit root and has no labels).
#' @noRd
.check_leaf_timeframe <- function(calendar, timeframe, arg = "timeframe") {
  .check_timeframe(calendar, timeframe, arg)
  if (!all(timeframe %in% S7::prop(calendar, "timeframes"))) {
    .stop(paste0("`%s` must be one of the calendar's timeframes; the ",
                 "ANNUAL root has no labels"), arg)
  }
  invisible(timeframe)
}

# Shared engine for the four navigation verbs: members at `to` related to
# the selected members of `timeframe`, in canonical order.
#' @noRd
.calendar_related <- function(calendar, timeframe, timeslice, token, to) {
  calendar <- .check_calendar(calendar)
  .check_leaf_timeframe(calendar, timeframe)
  .check_leaf_timeframe(calendar, to, arg = "to")
  sel <- .select_members(calendar, timeframe, timeslice, token)
  # With an explicit `to`, scale_children() is the plain related-members
  # query and works in either direction.
  nestedscales::scale_children(calendar, timeframe, sel, target = to)
}

#' Navigate a Calendar hierarchy
#'
#' Members related to the selected members across timeframes — the
#' time-side mirror of `geoscales::geoscale_children()` and friends.
#' Members are nodes of the hierarchy (`m01` at `MONTH`, `m01_h00` at
#' `HOUR`), so these are exact partitions: the parent of `m01_h00` at
#' `MONTH` is `m01`, and the children of `m01` at `HOUR` are its 24 hours.
#'
#' * `calendar_children()` — one step finer (or at `target`).
#' * `calendar_parents()` — one step coarser (or at `target`).
#' * `calendar_descendants()` — all finer timeframes (down to `target`).
#' * `calendar_ancestors()` — all coarser timeframes (up to `target`).
#'
#' @param x A [Calendar].
#' @param timeframe The timeframe the selected members live at.
#' @param timeslice One or more members of `timeframe`, by name.
#' @param token One or more token labels of `timeframe` (`"h00"`); selects
#'   every member carrying one of them (hour 0 of every month). Give
#'   `timeslice` or `token`, not both; `token` on a timeframe without a
#'   token is an error.
#' @param to Deprecated name of `target`.
#' @param target Optional target timeframe; defaults to the adjacent one
#'   (children/parents) or the full transitive range
#'   (descendants/ancestors).
#' @return `calendar_children()` / `calendar_parents()` return a
#'   character vector of members; `calendar_descendants()` /
#'   `calendar_ancestors()` a `data.frame(timeframe, timeslice)`.
#' @examples
#' cal <- calendar("q4_h24")
#' calendar_children(cal, "QUARTER", "Q1")
#' calendar_parents(cal, "HOUR", "Q1_h00")
#' calendar_parents(cal, "HOUR", token = "h00")
#' @name calendar_navigate
NULL

#' @rdname calendar_navigate
#' @export
calendar_children <- function(x, timeframe, timeslice = NULL,
                              target = NULL, token = NULL,
                              to = lifecycle::deprecated()) {
  if (lifecycle::is_present(to)) {
    .arg_renamed("calendar_children", "to", "target", !missing(target))
    target <- to
  }
  to <- target
  x <- .check_calendar(x)
  tfs <- calendar_timeframes(x)
  i <- match(timeframe, tfs)
  if (is.na(i)) .check_leaf_timeframe(x, timeframe)
  if (is.null(to)) {
    if (i == length(tfs)) {
      .stop("'%s' is the finest timeframe; it has no children", timeframe)
    }
    to <- tfs[i + 1L]
  }
  .calendar_related(x, timeframe, timeslice, token, to)
}

#' @rdname calendar_navigate
#' @export
calendar_parents <- function(x, timeframe, timeslice = NULL,
                             target = NULL, token = NULL,
                             to = lifecycle::deprecated()) {
  if (lifecycle::is_present(to)) {
    .arg_renamed("calendar_parents", "to", "target", !missing(target))
    target <- to
  }
  to <- target
  x <- .check_calendar(x)
  tfs <- calendar_timeframes(x)
  i <- match(timeframe, tfs)
  if (is.na(i)) .check_leaf_timeframe(x, timeframe)
  if (is.null(to)) {
    if (i == 1L) {
      .stop("'%s' is the coarsest timeframe; it has no parents", timeframe)
    }
    to <- tfs[i - 1L]
  }
  .calendar_related(x, timeframe, timeslice, token, to)
}

#' @rdname calendar_navigate
#' @export
calendar_descendants <- function(x, timeframe, timeslice = NULL,
                                 target = NULL, token = NULL,
                                 to = lifecycle::deprecated()) {
  if (lifecycle::is_present(to)) {
    .arg_renamed("calendar_descendants", "to", "target", !missing(target))
    target <- to
  }
  to <- target
  x <- .check_calendar(x)
  tfs <- calendar_timeframes(x)
  i <- match(timeframe, tfs)
  if (is.na(i)) .check_leaf_timeframe(x, timeframe)
  j <- if (is.null(to)) length(tfs) else match(to, tfs)
  if (is.na(j)) .check_leaf_timeframe(x, to, arg = "target")
  if (j <= i) .stop("`target` must be finer than '%s'", timeframe)
  out <- lapply(tfs[seq(i + 1L, j)], function(tf) {
    data.frame(timeframe = tf,
               timeslice = .calendar_related(x, timeframe, timeslice,
                                             token, tf),
               stringsAsFactors = FALSE)
  })
  do.call(rbind, c(out, list(make.row.names = FALSE)))
}

#' @rdname calendar_navigate
#' @export
calendar_ancestors <- function(x, timeframe, timeslice = NULL,
                               target = NULL, token = NULL,
                               to = lifecycle::deprecated()) {
  if (lifecycle::is_present(to)) {
    .arg_renamed("calendar_ancestors", "to", "target", !missing(target))
    target <- to
  }
  to <- target
  x <- .check_calendar(x)
  tfs <- calendar_timeframes(x)
  i <- match(timeframe, tfs)
  if (is.na(i)) .check_leaf_timeframe(x, timeframe)
  j <- if (is.null(to)) 1L else match(to, tfs)
  if (is.na(j)) .check_leaf_timeframe(x, to, arg = "target")
  if (j >= i) .stop("`target` must be coarser than '%s'", timeframe)
  out <- lapply(tfs[seq(j, i - 1L)], function(tf) {
    data.frame(timeframe = tf,
               timeslice = .calendar_related(x, timeframe, timeslice,
                                             token, tf),
               stringsAsFactors = FALSE)
  })
  do.call(rbind, c(out, list(make.row.names = FALSE)))
}

#' Duration shares at a timeframe
#'
#' Leaf shares summed to the members of a timeframe and normalized — the
#' time-side mirror of `geoscales::geoscale_share()`. One row per member
#' (`m01_h00` at `HOUR`). Without `within`, shares sum to 1 over the whole
#' calendar; with `within` (a coarser timeframe), they sum to 1 inside each
#' parent member.
#'
#' @param x A [Calendar].
#' @param timeframe Timeframe to aggregate the shares at.
#' @param within Optional coarser timeframe to normalize within.
#' @return A `data.frame` with the `timeframe` column (and the `within`
#'   column when given) plus `share`.
#' @examples
#' calendar_share(calendar("m12"), "MONTH")
#' calendar_share(calendar("q4_h24"), "HOUR", within = "QUARTER")
#' @export
calendar_share <- function(x, timeframe, within = NULL) {
  x <- .check_calendar(x)
  .check_leaf_timeframe(x, timeframe)
  if (is.null(within)) {
    return(nestedscales::scale_share(x, timeframe, weight = "share"))
  }
  .check_leaf_timeframe(x, within, arg = "within")
  tfs <- S7::prop(x, "timeframes")
  if (match(within, tfs) >= match(timeframe, tfs)) {
    .stop("`within` ('%s') must be coarser than `timeframe` ('%s')",
          within, timeframe)
  }
  out <- nestedscales::scale_share(x, timeframe, weight = "share",
                                  within = within)
  levels <- S7::prop(x, "members")
  out <- out[order(match(out[[within]], levels[[within]]),
                   match(out[[timeframe]], levels[[timeframe]])),
             c(within, timeframe, "share"), drop = FALSE]
  rownames(out) <- NULL
  out
}

#' Filter a Calendar to selected members
#'
#' Keep only the leaf timeslices under the selected members of `timeframe`
#' — the time-side mirror of `geoscales::filter_geoscale()`. Members are
#' selected by name (`timeslice = "m01_h00"`) or by token label
#' (`token = "h00"`, hour 0 of every month). Shares are
#' NOT renormalized: the result is a partial-year calendar whose
#' `meta$year_fraction` is set to the surviving `sum(share)` (use
#' [calendar_share()] when normalized shares are needed). The members of
#' every timeframe are subset to the surviving ones.
#'
#' A real sample (fewer leaves than the parent) is book-kept exactly like
#' a geoscales sample: the result is renamed
#' `"base[timeframe:selection-or-hash]"` (so two different samples of one
#' parent never collide in registries or joins), the root parent's name
#' and totals are recorded in `meta$parent_name`/`meta$parent_totals`,
#' and `meta$coverage` holds the surviving fraction of `share` and
#' `weight` (read it with [calendar_coverage()]). Filter-of-filter
#' composes against the root parent. A filter that keeps everything is a
#' true no-op: the calendar is returned unchanged.
#'
#' There is no `drop_empty_timeframes=` twin of the geoscales argument:
#' a calendar leaftable is total (no `NA` memberships), so no timeframe
#' can empty out under filtering.
#'
#' `cal[timeframe, timeslice]` is subsetting sugar for the selection by
#' name.
#'
#' @param x A [Calendar].
#' @param timeframe Timeframe the selected members live at.
#' @param timeslice Members of `timeframe` to keep, by name.
#' @param token Token labels of `timeframe` to keep (`"h00"`): every member
#'   carrying one of them is kept. Give `timeslice` or `token`, not both;
#'   `token` on a timeframe without a token is an error.
#' @return A [Calendar] covering the selected part of the year.
#' @examples
#' win <- filter_calendar(calendar("s4_h24"), "SEASON", "WIN")
#' win <- calendar("s4_h24")["SEASON", "WIN"]   # same
#' calendar_coverage(win)
#'
#' # by token label: the first hour of every season
#' h00 <- filter_calendar(calendar("s4_h24"), "HOUR", token = "h00")
#' calendar_timeslices(h00)
#' @export
filter_calendar <- function(x, timeframe, timeslice = NULL, token = NULL) {
  x <- .check_calendar(x)
  .check_leaf_timeframe(x, timeframe)
  levels <- S7::prop(x, "members")
  labels <- .select_members(x, timeframe, timeslice, token)
  leaves <- S7::prop(x, "leaftable")
  keep <- as.character(leaves[[timeframe]]) %in% labels
  if (!any(keep)) {
    .stop("no timeslices left after filtering '%s' to %s", timeframe,
          .preview(labels))
  }
  if (all(keep)) return(x)                    # a true no-op, not a resample
  lf <- leaves[keep, , drop = FALSE]
  rownames(lf) <- NULL
  tfs <- S7::prop(x, "timeframes")
  lv <- lapply(stats::setNames(tfs, tfs), function(tf) {
    levels[[tf]][levels[[tf]] %in% unique(as.character(lf[[tf]]))]
  })
  # a selection by token label is named by the labels, one by name by the
  # members
  codes <- if (is.null(token)) {
    unique(as.character(lf[[timeframe]]))
  } else {
    intersect(.token_vocab(x, timeframe), as.character(token))
  }
  # the tag must IDENTIFY the sample, not just count it -- two different
  # single-season samples may not share a name (geoscales convention)
  id <- if (sum(nchar(codes)) + length(codes) <= 24L) {
    paste(codes, collapse = "+")
  } else {
    paste0(length(codes), "~", substr(rlang::hash(sort(codes)), 1, 8))
  }
  meta <- .calendar_sample_meta(x, kept = lf,
                                tag = sprintf("[%s:%s]", timeframe, id))
  meta$year_fraction <- sum(lf$share)
  Calendar(leaftable = lf, timeframes = tfs, members = lv, meta = meta)
}

# Sample bookkeeping: coverage / parent_totals / parent_name / name.
# Coverage is always a fraction of the ROOT parent (an existing
# `parent_totals` is reused, so filter-of-filter composes), and the
# mangled name is built from the root parent's name plus `tag`.
# The calendar's "weights" are its two built-in numeric columns.
#' @noRd
.calendar_sample_meta <- function(x, kept, tag) {
  wts <- c("share", "weight")
  leaves <- S7::prop(x, "leaftable")
  meta <- S7::prop(x, "meta")
  totals <- meta[["parent_totals"]]        # [[ ]]: `$` would partial-match
  if (is.null(totals)) {
    totals <- vapply(wts, function(w) sum(leaves[[w]], na.rm = TRUE),
                     numeric(1))
    names(totals) <- wts
  }
  cov <- vapply(wts, function(w) sum(kept[[w]], na.rm = TRUE) / totals[[w]],
                numeric(1))
  names(cov) <- wts
  base <- meta[["parent_name"]] %||% meta[["name"]] %||% ""
  meta$parent_totals <- totals
  meta$coverage      <- cov
  meta$parent_name   <- base
  meta$name          <- paste0(base, tag)
  meta
}

#' Coverage of a sampled Calendar
#'
#' The fraction of the ROOT parent calendar that a [filter_calendar()]
#' sample retains, per built-in weight column (`share`, `weight`) — the
#' time-side mirror of `geoscales::geoscale_coverage()`. A calendar that
#' was never sampled reports 1 for both.
#'
#' @param x A [Calendar].
#' @param weight `"share"`, `"weight"`, or `NULL` (default) for the named
#'   vector over both.
#' @return A named numeric vector, or a single value with `weight=`.
#' @examples
#' calendar_coverage(filter_calendar(calendar("s4_h24"), "SEASON", "WIN"))
#' @export
calendar_coverage <- function(x, weight = NULL) {
  x <- .check_calendar(x)
  if (!is.null(weight) && !weight %in% c("share", "weight")) {
    .stop("unknown weight `%s`; use \"share\" or \"weight\"", weight)
  }
  nestedscales::scale_coverage(x, weight)
}

#' @rdname filter_calendar
#' @param x A [Calendar] (the `[` method's object).
#' @param i,j `x[i, j]` is
#'   `filter_calendar(x, timeframe = i, timeslice = j)`.
#' @param ... Ignored (S3 signature compatibility).
#' @export
#' @method [ Calendar
`[.Calendar` <- function(x, i, j, ...) {
  filter_calendar(x, i, j)
}

# S7 objects carry the package-qualified class string first, so base-R
# S3 dispatch needs this spelling too (see print.timescales::Calendar).
#' @rdname filter_calendar
#' @export
`[.timescales::Calendar` <- `[.Calendar`

# =============================================================================
# Successors — what follows what in time
# =============================================================================
# A calendar is a hierarchy, and the queries above read it as one: parents,
# children, ancestors. But time also has an ORDER the hierarchy does not
# express, and two things need it. Storage carries a level from one timeslice
# into the next, so its balance equation needs each slice's successor;
# ramping limits the change between consecutive slices and needs the same.
# `nestedscales::cluster_contiguous(adjacency = "order")` presumes the
# ordering exists as well.
#
# Chronological order is already a contract of the leaftable's row order, so
# this reads it rather than deriving it from labels, which cannot be parsed
# (see the stack's rule against parsing timeslice labels).
# =============================================================================

#' The timeslice that follows each timeslice
#'
#' The successor chain at a timeframe: for every timeslice, the one that comes
#' next. Used wherever a quantity is carried from one slice into the next — a
#' storage level, a ramping limit — and by order-constrained clustering.
#'
#' @param x A [Calendar].
#' @param timeframe Timeframe whose timeslices are chained. Defaults to the
#'   finest.
#' @param within Optional coarser timeframe whose boundaries the chain stays
#'   inside: the successor of the last slice of a day is the first slice of
#'   that same day, not of the next one. `NULL` (default) chains the whole
#'   timeframe as one sequence, and `"ANNUAL"` says the same thing explicitly
#'   -- the root is the whole year, so a chain confined to it is not confined
#'   at all.
#' @param wrap `TRUE` (default) closes each chain into a cycle, so the last
#'   slice's successor is the first of its group. `FALSE` gives `NA` there,
#'   leaving the sequence open.
#'
#' @return A `data.frame` with one row per timeslice at `timeframe`, in
#'   chronological order: `timeslice` and `next_timeslice`, both members of
#'   `timeframe` as [`calendar_timeslices()`] returns them. With
#'   `wrap = FALSE`, `next_timeslice` is `NA` on the last row of each group.
#'
#' @details
#' A cycle is the default because an energy-system calendar represents a
#' *typical* period rather than a one-off interval: a storage level that must
#' return to where it started makes the period repeatable, and an open chain
#' lets the model empty the store for free on the last slice.
#'
#' Grouping under `within` is by the member of `within` each timeslice
#' belongs to, so the hours of every day chain separately.
#'
#' @seealso [`calendar_children()`], [`calendar_timeslices()`]
#'
#' @examples
#' cal <- calendar("d365_h24")
#' head(calendar_next(cal))                             # all 8760, cyclic
#' head(calendar_next(cal, within = "YDAY"))            # 365 cycles of 24
#' head(calendar_next(cal, within = "YDAY", wrap = FALSE))
#' @export
calendar_next <- function(x, timeframe = NULL, within = NULL, wrap = TRUE) {
  x <- .check_calendar(x)
  tfs <- calendar_timeframes(x)
  timeframe <- timeframe %||% tfs[length(tfs)]
  .check_leaf_timeframe(x, timeframe)
  # the ANNUAL root IS the whole year, so confining a chain to it confines
  # nothing; `.check_leaf_timeframe()` would reject it for having no labels,
  # which is true but beside the point here
  if (identical(within, "ANNUAL")) within <- NULL
  if (!is.null(within)) {
    .check_leaf_timeframe(x, within, arg = "within")
    if (match(within, tfs) >= match(timeframe, tfs)) {
      .stop(paste0("`within` = '%s' must be COARSER than `timeframe` = ",
                   "'%s'; it names the frame the chain stays inside."),
            within, timeframe)
    }
  }

  # the pruned leaftable: one row per node at `timeframe`, in chronological
  # order, with a column per coarser frame
  lt <- calendar_leaftable(prune_calendar(x, timeframe))
  ids <- as.character(lt[[timeframe]])
  n <- length(ids)
  if (n == 0L) {
    return(data.frame(timeslice = character(), next_timeslice = character(),
                      stringsAsFactors = FALSE))
  }

  grp <- if (is.null(within)) {
    rep(1L, n)
  } else {
    # the member of `within` each node belongs to
    if (!within %in% names(lt)) {
      .stop("timeframe '%s' does not nest in `within` = '%s'", timeframe,
            within)
    }
    key <- as.character(lt[[within]])
    match(key, unique(key))
  }

  nxt <- rep(NA_character_, n)
  for (g in unique(grp)) {
    i <- which(grp == g)
    if (length(i) > 1L) nxt[i[-length(i)]] <- ids[i[-1L]]
    if (isTRUE(wrap)) nxt[i[length(i)]] <- ids[i[1L]]
  }
  data.frame(timeslice = ids, next_timeslice = nxt,
             stringsAsFactors = FALSE)
}
