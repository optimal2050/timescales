# =============================================================================
# Members of a timeframe, their token labels, and the earlier layout
# =============================================================================
# A member of a timeframe is a NODE of the hierarchy: `m01` at MONTH,
# `m01_h00` at HOUR. Each timeframe column of the leaftable holds the node of
# its row, so the finest column identifies the rows and is the leaf column.
#
# A token label (`h00`, `d015`, `m01`) is the name a token gives a member
# inside its parent. It is not stored: `.token_labels()` reads it off the
# member names, and everything that works with bare labels -- datetime
# matching, the numeric conversions, plot axes -- goes through it.
# =============================================================================

#' The leaf ids of a calendar, one per leaftable row
#' @noRd
.leaf_ids <- function(calendar) {
  tfs <- S7::prop(calendar, "timeframes")
  S7::prop(calendar, "leaftable")[[tfs[length(tfs)]]]
}

#' The token a timeframe was built from, or NULL
#' @noRd
.meta_token <- function(calendar, timeframe) {
  tk <- S7::prop(calendar, "meta")[["tokens"]]
  if (is.null(tk) || !timeframe %in% names(tk)) return(NULL)
  tk[[timeframe]]
}

#' The timeframe whose member names prefix those of `timeframe`
#'
#' The nearest coarser timeframe `f` such that every member of `timeframe`
#' is named `<member of f>_<label>`. `NA` for the first timeframe of a chain
#' and for a timeframe whose codes cross-cut the chain.
#' @noRd
.token_parent <- function(calendar, timeframe) {
  tfs <- S7::prop(calendar, "timeframes")
  i <- match(timeframe, tfs)
  if (is.na(i) || i == 1L) return(NA_character_)
  lt <- S7::prop(calendar, "leaftable")
  col <- as.character(lt[[timeframe]])
  for (f in rev(tfs[seq_len(i - 1L)])) {
    if (isTRUE(all(startsWith(col, paste0(as.character(lt[[f]]), "_"))))) {
      return(f)
    }
  }
  NA_character_
}

#' Token labels of a timeframe
#'
#' The label of every leaftable row at `timeframe`, or of the given
#' `members` of it. A member of the first timeframe is its own label; a
#' later one is named `<parent member>_<label>`, and the label is what is
#' left after the parent's name and the separator. A timeframe with no such
#' parent has its members as labels. Labels recorded in
#' `meta$member_labels` (members whose names do not follow the pattern) win
#' over the derived ones.
#' @noRd
.token_labels <- function(calendar, timeframe, members = NULL) {
  lt <- S7::prop(calendar, "leaftable")
  col <- as.character(lt[[timeframe]])
  parent <- .token_parent(calendar, timeframe)
  lab <- if (is.na(parent)) {
    col
  } else {
    substring(col, nchar(as.character(lt[[parent]])) + 2L)
  }
  stored <- S7::prop(calendar, "meta")[["member_labels"]][[timeframe]]
  if (!is.null(stored)) {
    hit <- match(col, names(stored))
    lab[!is.na(hit)] <- unname(stored)[hit[!is.na(hit)]]
  }
  if (is.null(members)) return(lab)
  lab[match(as.character(members), col)]
}

#' Whether a timeframe is part of the nested chain
#'
#' `FALSE` for a timeframe whose codes cross-cut a coarser one (a grouping
#' added on top of the chain): its members have no parent to be labelled
#' inside, so it has no token labels and takes no part in datetime matching.
#' @noRd
.has_token <- function(calendar, timeframe) {
  tfs <- S7::prop(calendar, "timeframes")
  i <- match(timeframe, tfs)
  if (i == 1L || !is.na(.token_parent(calendar, timeframe)) ||
      !is.null(S7::prop(calendar, "meta")[["member_labels"]][[timeframe]]) ||
      !is.null(.meta_token(calendar, timeframe))) {
    return(TRUE)
  }
  lt <- S7::prop(calendar, "leaftable")
  col <- as.character(lt[[timeframe]])
  all(vapply(tfs[seq_len(i - 1L)], function(f) {
    pair <- paste(col, as.character(lt[[f]]), sep = "\r")
    !anyDuplicated(col[!duplicated(pair)])
  }, logical(1)))
}

#' The token labels a timeframe uses, in vocabulary order
#'
#' The distinct labels of `timeframe`. They follow the order of the
#' registered token's vocabulary (rotated to the fiscal anchor, as
#' `calendar_build()` rotates it) when one covers them, and the order of
#' first appearance otherwise.
#' @noRd
.token_vocab <- function(calendar, timeframe) {
  members <- S7::prop(calendar, "members")[[timeframe]]
  labs <- unique(.token_labels(calendar, timeframe, members))
  labs <- labs[!is.na(labs)]
  tok <- .meta_token(calendar, timeframe)
  if (is.null(tok) || !tok %in% list_calendar_tokens()) {
    tok <- .infer_token(labs, timeframe)
  }
  if (is.na(tok)) return(labs)
  full <- get_calendar_token(tok)$expand()
  ys <- S7::prop(calendar, "meta")$year_start
  if (.nontrivial_year_start(ys)) full <- .rotate_fiscal(full, timeframe, ys)
  if (!all(labs %in% full$label)) return(labs)
  full$label[full$label %in% labs]
}

#' Members of a timeframe selected by name or by token label
#'
#' The shared resolver of the `timeslice =` / `token =` argument pair.
#' Returns the selected members of `timeframe`, in member order.
#' @noRd
.select_members <- function(calendar, timeframe, timeslice = NULL,
                            token = NULL) {
  if (!is.null(timeslice) && !is.null(token)) {
    .stop("pass `timeslice` or `token`, not both")
  }
  if (is.null(timeslice) && is.null(token)) {
    .stop("one of `timeslice` or `token` is required")
  }
  members <- S7::prop(calendar, "members")[[timeframe]]
  if (!is.null(token)) {
    if (!.has_token(calendar, timeframe)) {
      .stop(paste0("timeframe '%s' has no token, so its members cannot be ",
                   "selected with `token`; pass `timeslice`"), timeframe)
    }
    labs <- .token_labels(calendar, timeframe, members)
    unknown <- setdiff(as.character(token), labs)
    if (length(unknown) > 0L) {
      .stop("unknown token label(s) at timeframe '%s': %s", timeframe,
            .preview(unknown))
    }
    return(members[labs %in% as.character(token)])
  }
  timeslice <- as.character(timeslice)
  unknown <- setdiff(timeslice, members)
  if (length(unknown) > 0L) {
    hint <- ""
    labs <- .token_labels(calendar, timeframe, members)
    if (all(unknown %in% labs) && !all(unknown %in% members)) {
      hint <- "; these are token labels, pass them as `token`"
    }
    .stop("unknown timeslice(s) at timeframe '%s': %s%s", timeframe,
          .preview(unknown), hint)
  }
  members[members %in% timeslice]
}

# -----------------------------------------------------------------------------
# From bare labels to nested members
# -----------------------------------------------------------------------------

#' Compose nested members from a table of bare labels
#'
#' `leaftable` holds one bare label per timeframe and row. The member of a
#' row at a timeframe is the `_`-joined path of its labels down to that
#' timeframe. `leaf_ids`, when given, are the names of the finest members;
#' where they differ from the composed path the bare labels of the finest
#' timeframe are returned in `member_labels`, since they can no longer be
#' read off the names. `members` gives the order of the bare labels per
#' timeframe (first appearance when absent), which fixes the member order.
#' @noRd
.nested_from_bare <- function(leaftable, timeframes, members = NULL,
                              leaf_ids = NULL) {
  n <- length(timeframes)
  bare <- lapply(stats::setNames(timeframes, timeframes), function(tf) {
    as.character(leaftable[[tf]])
  })
  ids <- bare
  for (i in seq_len(n)[-1L]) {
    ids[[i]] <- paste(ids[[i - 1L]], bare[[i]], sep = "_")
  }
  member_labels <- NULL
  if (!is.null(leaf_ids)) {
    leaf_ids <- as.character(leaf_ids)
    if (!identical(leaf_ids, ids[[n]])) {
      ids[[n]] <- leaf_ids
      member_labels <- stats::setNames(
        list(stats::setNames(bare[[n]], leaf_ids)), timeframes[n])
    }
  }
  order_of <- lapply(stats::setNames(timeframes, timeframes), function(tf) {
    members[[tf]] %||% unique(bare[[tf]])
  })
  ord <- .nested_row_order(leaftable, timeframes, order_of)
  out <- leaftable
  for (tf in timeframes) out[[tf]] <- ids[[tf]]
  out$timeslice <- NULL
  list(
    leaftable = out,
    members = lapply(ids, function(v) unique(v[ord])),
    member_labels = member_labels
  )
}

# -----------------------------------------------------------------------------
# The earlier layout
# -----------------------------------------------------------------------------

#' Whether a calendar is stored in the earlier layout
#'
#' There the timeframe columns held bare labels and a separate `timeslice`
#' column identified the rows. Read with `attr()`: the object may carry an
#' earlier class definition, where the leaf column is the property `key`.
#' @noRd
.is_old_layout <- function(x) {
  leaf <- attr(x, "leaf", exact = TRUE) %||% attr(x, "key", exact = TRUE)
  identical(leaf, "timeslice")
}

#' Re-key a member table of the earlier layout to nested members
#'
#' A row at `(frame, bare label)` becomes one row per member of `frame`
#' carrying that label.
#' @noRd
.rekey_member_table <- function(tab, bare, nested) {
  if (is.null(tab) || nrow(tab) == 0L) return(NULL)
  col <- if ("member" %in% names(tab)) "member" else "unit"
  if (!all(c("frame", col) %in% names(tab))) return(NULL)
  parts <- lapply(seq_len(nrow(tab)), function(i) {
    f <- as.character(tab$frame[[i]])
    if (!f %in% names(bare)) return(NULL)
    hit <- unique(nested[[f]][bare[[f]] == as.character(tab[[col]][[i]])])
    if (length(hit) == 0L) return(NULL)
    row <- tab[rep(i, length(hit)), , drop = FALSE]
    row[[col]] <- hit
    row
  })
  out <- do.call(rbind, parts)
  if (is.null(out)) return(NULL)
  names(out)[names(out) == "unit"] <- "member"
  rownames(out) <- NULL
  out
}

#' The parts of a stored calendar, read without its class
#'
#' Read with `attr()`: the object may carry an earlier class definition.
#' The member tables are kept as stored.
#' @noRd
.calendar_raw <- function(x) {
  tabs <- list()
  for (nm in c("attributes", "aliases", "labels")) {
    tab <- attr(x, nm, exact = TRUE)
    if (is.data.frame(tab) && nrow(tab) > 0L) tabs[[nm]] <- tab
  }
  list(lt = as.data.frame(attr(x, "leaftable", exact = TRUE)),
       tfs = attr(x, "frames", exact = TRUE),
       members = attr(x, "members", exact = TRUE),
       meta = attr(x, "meta", exact = TRUE),
       tabs = tabs)
}

#' A Calendar from its parts
#' @noRd
.calendar_from_raw <- function(p) {
  out <- Calendar(leaftable = p$lt, timeframes = p$tfs, members = p$members,
                  meta = p$meta)
  if (length(p$tabs) > 0L) out <- do.call(S7::set_props, c(list(out), p$tabs))
  out
}

#' Whether a stored calendar is in an earlier form
#' @noRd
.needs_upgrade <- function(x) {
  lt <- attr(x, "leaftable", exact = TRUE)
  .is_old_layout(x) ||
    any(c("DAYHOUR", "HOURTYPE") %in% attr(x, "frames", exact = TRUE)) ||
    (is.data.frame(lt) && !"total" %in% names(lt)) ||
    identical(attr(x, "meta", exact = TRUE)[["coverage_class"]],
              "representative")
}

#' Bring a calendar to the current form (identity for a current one)
#'
#' Four conversions, in this order, made on the parts of the object, which
#' is built once at the end: the earlier layout (bare labels and a
#' `timeslice` column) to nested members; the timeframes `DAYHOUR` and
#' `HOURTYPE` to `HOUR`;
#' a leaftable of the earlier arrangement (no `total`: `share` held the part
#' of the year a timeslice stands for) to share, width and weight; and the
#' coverage class `representative` to `averaged`.
#' @noRd
.upgrade_calendar <- function(x) {
  if (!.needs_upgrade(x)) return(x)
  p <- .calendar_raw(x)
  if (.is_old_layout(x)) p <- .raw_nested(p)
  p <- .raw_rename_frame(p, "DAYHOUR", "HOUR")
  p <- .raw_rename_frame(p, "HOURTYPE", "HOUR")
  if (!"total" %in% names(p$lt)) p <- .raw_arrange(p)
  if (identical(p$meta[["coverage_class"]], "representative")) {
    p$meta$coverage_class <- "averaged"
  }
  .calendar_from_raw(p)
}

#' Rename a timeframe in the parts of a calendar
#'
#' The column of the leaftable, the timeframe, the member list, the
#' per-timeframe metadata and the `frame` column of the member tables are
#' renamed; members and the rest of `meta` are kept.
#' @noRd
.raw_rename_frame <- function(p, from, to) {
  if (!from %in% p$tfs || to %in% p$tfs) return(p)
  ren <- function(v) {
    v[v == from] <- to
    v
  }
  names(p$lt) <- ren(names(p$lt))
  p$tfs <- ren(p$tfs)
  names(p$members) <- ren(names(p$members))
  for (nm in c("tokens", "alignment", "cycle", "member_labels", "units")) {
    if (!is.null(names(p$meta[[nm]]))) {
      names(p$meta[[nm]]) <- ren(names(p$meta[[nm]]))
    }
  }
  p$tabs <- lapply(p$tabs, function(tab) {
    if ("frame" %in% names(tab)) tab$frame <- ren(as.character(tab$frame))
    tab
  })
  p
}

#' The parts of a calendar of the earlier layout, with nested members
#' @noRd
.raw_nested <- function(p) {
  lt <- p$lt
  tfs <- p$tfs
  bare <- lapply(stats::setNames(tfs, tfs),
                 function(tf) as.character(lt[[tf]]))
  res <- .nested_from_bare(lt, tfs, p$members, leaf_ids = lt$timeslice)
  if (!is.null(res$member_labels)) {
    p$meta$member_labels <- res$member_labels
  }
  nested <- lapply(stats::setNames(tfs, tfs),
                   function(tf) res$leaftable[[tf]])
  tabs <- list()
  for (nm in names(p$tabs)) {
    tab <- .rekey_member_table(p$tabs[[nm]], bare, nested)
    if (!is.null(tab)) tabs[[nm]] <- tab
  }
  p$lt <- res$leaftable
  p$members <- res$members
  p$tabs <- tabs
  p
}

#' The hours of the year, read from the part of the year of each member
#'
#' For a table of the earlier arrangement, where `share` is that part.
#' @noRd
.mass_year_hours <- function(lt, tfs, mass) {
  for (tf in rev(tfs)) {
    m <- if (identical(tf, tfs[length(tfs)])) {
      mass
    } else {
      as.numeric(rowsum(mass, as.character(lt[[tf]]), reorder = FALSE))
    }
    d <- .share_year_days(m)
    if (!is.na(d)) return(24 * d)
  }
  8760
}

#' The parts of a calendar of the earlier arrangement, in the present one
#'
#' There `share` was the part of the year a timeslice stands for, `weight`
#' that part in hours (0 for a timeslice left out) and `width`, when stored,
#' a length whose meaning changed between versions; it is not read. The part
#' of the year is kept and stated anew: by the unit and the cycle of the
#' token of the finest timeframe when the calendar records one, with one
#' hour as the unit of `HOUR`. The coverage of a subset is re-keyed to
#' `total`, and the units used are recorded.
#' @noRd
.raw_arrange <- function(p) {
  lt <- p$lt
  tfs <- p$tfs
  meta <- p$meta
  finest <- tfs[length(tfs)]
  mass <- as.numeric(lt$share)
  left_out <- is.numeric(lt[["weight"]]) & (lt[["weight"]] %||% 1) <= 0

  tok <- meta[["tokens"]]
  tok <- if (finest %in% names(tok)) tok[[finest]] else NULL
  def <- if (!is.null(tok) && tok %in% list_calendar_tokens()) {
    get_calendar_token(tok)
  } else if (identical(finest, "HOUR") &&
             .is_hour_block(sub("^.*_", "", as.character(lt[[finest]])))) {
    # blocks of hours without a recorded token are those of `hp3`
    get_calendar_token("hp3")
  }
  units <- unlist(meta[["units"]]) %||% numeric()
  unit <- if (finest %in% names(units)) units[[finest]] else def[["unit"]]
  if (identical(finest, "HOUR")) unit <- 1
  cycle <- def[["cycle"]]
  piece <- NULL
  if (!is.null(cycle)) {
    ids <- as.character(lt[[finest]])
    lab <- sub("^.*_", "", ids)
    stored <- meta[["member_labels"]][[finest]]
    if (!is.null(stored)) {
      hit <- match(ids, names(stored))
      lab[!is.na(hit)] <- unname(unlist(stored))[hit[!is.na(hit)]]
    }
    e <- def$expand()
    piece <- e$share[match(lab, e$label)]
    if (identical(finest, "HOUR") && .is_hour_block(lab)) {
      # blocks of hours keep the hours they were stored with: the part of
      # its parent each block stands for, and the assignment of that time
      parent <- if (length(tfs) > 1L) {
        do.call(paste, c(unname(lt[tfs[-length(tfs)]]), sep = "\r"))
      } else {
        rep("", nrow(lt))
      }
      piece <- mass / stats::ave(mass, parent, FUN = sum)
      if (is.null(meta[["hour_blocks"]])) {
        meta$hour_blocks <- .HOUR_BLOCKS_EARLIER
      }
    }
    if (anyNA(piece)) {
      cycle <- piece <- NULL
      if (!identical(finest, "HOUR")) unit <- NULL
    }
  }
  len <- .arrange_lengths(mass, .mass_year_hours(lt, tfs, mass), unit = unit,
                          cycle = cycle, piece = piece)
  # timeslices finer than single hours take the repetition of their hour
  if ("HOUR" %in% tfs && !identical(finest, "HOUR") && is.null(unit) &&
      is.null(cycle) &&
      !.is_hour_block(sub("^.*_", "", as.character(lt[["HOUR"]])))) {
    len <- .arrange_under_hour(mass, as.character(lt[["HOUR"]]),
                               .mass_year_hours(lt, tfs, mass))
  }
  lt$share <- len$share
  lt$width <- len$width
  lt$weight <- len$weight
  lt$weight[left_out] <- 0
  lt$total <- lt$share * lt$width * lt$weight

  if (!is.null(unit)) units[finest] <- unit
  if ("HOUR" %in% tfs) units["HOUR"] <- 1
  if (length(units) > 0L) meta$units <- units

  # a subset: the coverage and the parent's total are those of the part of
  # the year, which the earlier form kept under `share`
  pt <- meta[["parent_totals"]]
  if (!is.null(meta[["coverage"]]) && !"total" %in% names(meta[["coverage"]])) {
    if (!is.null(pt) && "share" %in% names(pt)) {
      meta$parent_totals <- c(total = pt[["share"]])
      meta$coverage <- c(total = sum(lt$total) / pt[["share"]])
    } else {
      meta$coverage <- c(total = unname(meta[["coverage"]])[[1L]])
      meta$parent_totals <- NULL
    }
  }
  p$lt <- lt
  p$meta <- meta
  p
}

#' Bring a Calendar to the current form
#'
#' Converts a calendar saved by an earlier version of the package. Four
#' things are converted; a calendar that needs none is returned as is.
#'
#' * **The earlier layout.** Such a calendar stores bare labels in its
#'   timeframe columns (`h00`) and identifies its rows by a separate
#'   `timeslice` column. The result holds the members of each timeframe in
#'   its column (`m01_h00`), with the finest timeframe as the leaf column.
#'   The leaf ids are the former `timeslice` values, row for row.
#' * **The timeframes `DAYHOUR` and `HOURTYPE`.** The hours of an average
#'   day were held as `DAYHOUR` for a time, and the hour-type blocks of
#'   `hp3` as `HOURTYPE`; both are `HOUR`, in the leaftable, the members,
#'   the tokens and the other per-timeframe metadata. Member names stay as
#'   they are. A calendar of hour-type blocks stored in an earlier form
#'   keeps the hours its blocks had then (`DAY` h06-h16 and h21, `NIGHT`
#'   h22-h05, `PEAK` h17-h20: 12, 8 and 4 hours) and their order; the
#'   assignment is recorded in `meta$hour_blocks`, and datetimes are matched
#'   by it. Only a freshly built design has the present blocks.
#' * **Share, width and weight.** A leaftable without the column `total` is
#'   in the earlier arrangement, where `share` was the part of the year a
#'   timeslice stands for and `weight` that part in hours. The part of the
#'   year is kept and stated as `share` (one unit), `width` and `weight`
#'   (see [`Calendar`]): an hour of an average day becomes one hour with the
#'   days it stands for as its weight, a block of `hp3` one hour times its
#'   hours per day times its days, and any other timeslice its own unit. A
#'   timeslice stored with weight 0 keeps it. A stored `width` is not read:
#'   its meaning changed between versions. The units used are recorded in
#'   `meta$units`, and the coverage of a subset is re-keyed to `total`.
#' * **The coverage class.** `representative` is `averaged`.
#'
#' The time every timeslice stands for and the rest of the metadata are
#' unchanged. A stored subset that carries no record of its source (see
#' [`calendar_source()`]) is left without one; the record it has is carried
#' over.
#'
#' The functions of the package apply the same conversion to their calendar
#' argument, so an old object keeps working without an explicit call;
#' `upgrade_calendar()` is for converting a stored object once and saving
#' it again.
#'
#' Where the old `timeslice` values are not the `_`-joined labels of the
#' row, the labels of the finest timeframe cannot be read off the new
#' member names; they are kept in `meta$member_labels`.
#'
#' @param calendar A [`Calendar`], in the current or an earlier form.
#' @return A [`Calendar`] in the current form.
#' @seealso [`calendar_from_leaftable()`], which accepts a table of bare
#'   labels.
#' @examples
#' cal <- calendar("m12_h24")
#' identical(upgrade_calendar(cal), cal)
#' @export
upgrade_calendar <- function(calendar) {
  .check_calendar(calendar)
}

# -----------------------------------------------------------------------------
# The shared engine's subset and collapse
# -----------------------------------------------------------------------------

#' Keep `year_fraction` on the surviving part of the year after a row subset
#'
#' `nestedscales::filter_scale()` keeps a subset of the leaves; a calendar's
#' `meta$year_fraction` is the part of the year its timeslices stand for.
#' @noRd
.calendar_slice <- function(x, i, ...) {
  meta <- S7::prop(x, "meta")
  meta$year_fraction <- sum(S7::prop(x, "leaftable")$total)
  # a subset is classed as one, whatever the class of the design it is from
  if (!is.null(meta[["coverage"]])) meta$coverage_class <- "sampled"
  S7::set_props(x, meta = meta, .check = FALSE)
}

#' Share, width and weight of timeslices merged from finer ones
#'
#' `total` is the part of the year of each merged timeslice, `span` the
#' length of one cycle of its finer timeslices (the sum of their
#' `share x width`), `unit` the declared unit of the timeframe in hours (or
#' `NULL`) and `year_hours` the hours of the year. Without a unit a merged
#' timeslice is its own unit: its share is its part of the year, width 1,
#' weight 1; one whose finer timeslices are all left out keeps its span as
#' the share, with weight 0. With a unit the share is the unit, the width
#' the span in units and the weight what repeats the span.
#' @noRd
.merged_lengths <- function(total, span, unit, year_hours) {
  n <- length(total)
  kept <- total > 0
  if (is.null(unit)) {
    return(list(share = ifelse(kept, total, span), width = rep(1, n),
                weight = as.numeric(kept)))
  }
  share <- rep(unit / year_hours, n)
  width <- span / share
  list(share = share, width = width, weight = total / (share * width))
}

#' Keep the leaf column on the finest timeframe after a collapse
#'
#' `nestedscales::prune_scale()` makes a coarser frame the leaf layer and
#' fills the former leaf column with its codes. For a calendar the leaf
#' column IS the finest timeframe, so the leaf moves to the new finest
#' timeframe, the former column goes, and the per-timeframe metadata is cut
#' to the timeframes that remain. The engine sums `total` and drops the
#' other columns: the merged timeslices get share, width and weight anew.
#' The finer rows are not at hand here, so the cycle of a merged timeslice
#' is taken to be its whole part of the year (weight 1).
#' @noRd
.calendar_collapse <- function(x, map, ...) {
  frames <- S7::prop(x, "frames")
  finest <- frames[length(frames)]
  leaf <- S7::prop(x, "leaf")
  lt <- S7::prop(x, "leaftable")
  if (!identical(leaf, finest)) lt[[leaf]] <- NULL
  meta <- S7::prop(x, "meta")
  for (nm in c("tokens", "alignment", "cycle", "member_labels", "units")) {
    if (is.null(meta[[nm]])) next
    kept <- meta[[nm]][intersect(names(meta[[nm]]), frames)]
    meta[[nm]] <- if (length(kept) > 0L) kept else NULL
  }
  if (!"HOUR" %in% frames) meta$hour_blocks <- NULL
  if (!all(c("share", "width", "weight") %in% names(lt))) {
    if (any(lt$total <= 0)) {
      .stop(paste0("a timeslice merged from timeslices that are all left ",
                   "out (weight 0) has no length here; use prune_calendar()"))
    }
    units <- .calendar_units(meta, frames)
    unit <- if (finest %in% names(units)) units[[finest]]
    lt$share <- lt$total
    lt$width <- 1
    len <- .merged_lengths(lt$total, lt$total, unit,
                           .year_hours(lt, frames))
    lt$share <- len$share
    lt$width <- len$width
    lt$weight <- len$weight
    lt <- .with_lengths(lt, frames)
  }
  S7::set_props(x, leaftable = lt, leaf = finest, meta = meta,
                .check = FALSE)
}

#' Register the subset and the collapse where `nestedscales` has the hooks
#' @noRd
.register_calendar_collapse <- function() {
  gen <- .ns_fun("scale_payload_collapse")
  if (!is.null(gen)) S7::method(gen, Calendar) <- .calendar_collapse
  gen <- .ns_fun("scale_payload_slice")
  if (!is.null(gen)) S7::method(gen, Calendar) <- .calendar_slice
  invisible(TRUE)
}

# -----------------------------------------------------------------------------
# Definition files
# -----------------------------------------------------------------------------

#' A Calendar from the core scale `nestedscales::read_scale()` rebuilds
#'
#' The class is registered with `nestedscales`, so a definition written from
#' a calendar reads back as one. A header carries a nested named vector as a
#' list, so `meta$member_labels` is restored to named character vectors and
#' `meta$units` to a named numeric vector. A definition written in an
#' earlier form (the timeframes `DAYHOUR` or `HOURTYPE`, a leaftable without
#' `total`) is
#' converted as `upgrade_calendar()` converts a stored object.
#' The record of a subset's source (`meta$sampled_from`, a name and an
#' identity) is plain text and comes back as it was written. A calendar held
#' in the record is written by `nestedscales` as a reference, not as an
#' object, so it does not come back: the `calendar` entry is dropped, the
#' name and identity are kept, and the record is marked `rebuild = FALSE`.
#' @noRd
.calendar_read_payload <- function(x, dir, header, ...) {
  p <- .calendar_raw(x)
  meta <- p$meta
  if (is.list(meta[["member_labels"]])) {
    meta$member_labels <- lapply(meta[["member_labels"]], function(v) {
      if (is.list(v)) unlist(v) else v
    })
  }
  if (!is.null(meta[["units"]])) {
    u <- unlist(meta[["units"]])
    meta$units <- stats::setNames(as.numeric(u), names(u))
  }
  for (nm in c("coverage", "parent_totals")) {
    if (is.list(meta[[nm]])) meta[[nm]] <- unlist(meta[[nm]])
  }
  if (!is.null(meta[["hour_blocks"]])) {
    meta$hour_blocks <- lapply(meta[["hour_blocks"]],
                               function(v) as.integer(unlist(v)))
  }
  rec <- meta[["sampled_from"]]
  if (is.list(rec) && !.is_calendar(rec) && !is.null(rec[["calendar"]]) &&
      !.is_calendar(rec[["calendar"]])) {
    # the calendar was kept because the catalog does not reproduce the
    # source, so a catalog calendar of that name and identity (the same
    # structure built with other options) is not it: `rebuild = FALSE`
    # keeps `calendar_source()` from returning that one
    rec$calendar <- NULL
    rec$rebuild <- FALSE
    meta$sampled_from <- rec
  }
  p$meta <- meta
  p <- .raw_rename_frame(p, "DAYHOUR", "HOUR")
  p <- .raw_rename_frame(p, "HOURTYPE", "HOUR")
  if (!"total" %in% names(p$lt)) p <- .raw_arrange(p)
  .calendar_from_raw(p)
}

#' Register the class and its reader with `nestedscales`
#' @noRd
.register_calendar_definition <- function() {
  reg <- .ns_fun("register_scale_class")
  gen <- .ns_fun("scale_read_payload")
  if (is.null(reg) || is.null(gen)) return(invisible(FALSE))
  S7::method(gen, Calendar) <- .calendar_read_payload
  reg(Calendar)
  invisible(TRUE)
}
