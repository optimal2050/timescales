# =============================================================================
# Members of a timeframe, their token labels, and the earlier layout
# =============================================================================
# A member of a timeframe is a NODE of the hierarchy: `m01` at MONTH,
# `m01_h00` at DAYHOUR. Each timeframe column of the leaftable holds the node of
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

#' Bring a calendar to the current form (identity for a current one)
#'
#' Four conversions, in this order: the earlier layout (bare labels and a
#' `timeslice` column) to nested members, a timeframe `HOUR` that holds the
#' hours of an average day to `DAYHOUR`, a leaftable without `width` to
#' one with the default, and the coverage class `representative` to
#' `averaged`.
#' @noRd
.upgrade_calendar <- function(x) {
  if (.is_old_layout(x)) x <- .upgrade_layout(x)
  if (.has_typical_hour(x)) x <- .rename_hour_timeframe(x)
  if (.lacks_width(x)) x <- .add_width(x)
  if (identical(attr(x, "meta", exact = TRUE)[["coverage_class"]],
                "representative")) {
    meta <- attr(x, "meta", exact = TRUE)
    meta$coverage_class <- "averaged"
    attr(x, "meta") <- meta
  }
  x
}

#' Whether a stored calendar has no `width` column
#'
#' Read with `attr()`: the object may carry an earlier class definition.
#' @noRd
.lacks_width <- function(x) {
  lt <- attr(x, "leaftable", exact = TRUE)
  is.data.frame(lt) && !"width" %in% names(lt)
}

#' Give a stored calendar its `width` column, by the default rule
#'
#' The object is rebuilt, since the constructor fills the column; the member
#' tables are carried over.
#' @noRd
.add_width <- function(x) {
  out <- Calendar(leaftable = as.data.frame(attr(x, "leaftable", exact = TRUE)),
                  timeframes = attr(x, "frames", exact = TRUE),
                  members = attr(x, "members", exact = TRUE),
                  meta = attr(x, "meta", exact = TRUE))
  tabs <- list()
  for (nm in c("attributes", "aliases", "labels")) {
    tab <- attr(x, nm, exact = TRUE)
    if (is.data.frame(tab) && nrow(tab) > 0L) tabs[[nm]] <- tab
  }
  if (length(tabs) > 0L) out <- do.call(S7::set_props, c(list(out), tabs))
  out
}

#' Whether a stored calendar names the hours of an average day `HOUR`
#'
#' Read with `attr()`: the object may carry an earlier class definition.
#' @noRd
.has_typical_hour <- function(x) {
  tfs <- attr(x, "frames", exact = TRUE)
  if (!"HOUR" %in% tfs || "DAYHOUR" %in% tfs) return(FALSE)
  .hour_is_dayhour(attr(x, "leaftable", exact = TRUE), tfs,
                   attr(x, "meta", exact = TRUE)[["year_fraction"]])
}

#' `HOUR` to `DAYHOUR` in a vector of timeframe names
#' @noRd
.hour_to_dayhour <- function(v) {
  v[v == "HOUR"] <- "DAYHOUR"
  v
}

#' `HOUR` to `DAYHOUR` in the per-timeframe entries of `meta`
#' @noRd
.rename_meta_hour <- function(meta) {
  for (nm in c("tokens", "alignment", "cycle", "member_labels")) {
    if (!is.null(names(meta[[nm]]))) {
      names(meta[[nm]]) <- .hour_to_dayhour(names(meta[[nm]]))
    }
  }
  meta
}

#' Rename the timeframe `HOUR` of a calendar to `DAYHOUR`
#'
#' The column of the leaftable, the timeframe, the member list, the
#' per-timeframe metadata and the `frame` column of the member tables are
#' renamed; members, shares, weights and the rest of `meta` are kept.
#' @noRd
.rename_hour_timeframe <- function(x) {
  ren <- .hour_to_dayhour
  lt <- as.data.frame(attr(x, "leaftable", exact = TRUE))
  names(lt) <- ren(names(lt))
  members <- attr(x, "members", exact = TRUE)
  names(members) <- ren(names(members))
  meta <- .rename_meta_hour(attr(x, "meta", exact = TRUE))
  out <- Calendar(leaftable = lt,
                  timeframes = ren(attr(x, "frames", exact = TRUE)),
                  members = members, meta = meta)
  tabs <- list()
  for (nm in c("attributes", "aliases", "labels")) {
    tab <- attr(x, nm, exact = TRUE)
    if (!is.data.frame(tab) || nrow(tab) == 0L ||
        !"frame" %in% names(tab)) {
      next
    }
    tab$frame <- ren(as.character(tab$frame))
    tabs[[nm]] <- tab
  }
  if (length(tabs) > 0L) out <- do.call(S7::set_props, c(list(out), tabs))
  out
}

#' Bring a calendar of the earlier layout to nested members
#' @noRd
.upgrade_layout <- function(x) {
  lt <- as.data.frame(attr(x, "leaftable", exact = TRUE))
  tfs <- attr(x, "frames", exact = TRUE)
  meta <- attr(x, "meta", exact = TRUE)
  bare <- lapply(stats::setNames(tfs, tfs),
                 function(tf) as.character(lt[[tf]]))
  res <- .nested_from_bare(lt, tfs, attr(x, "members", exact = TRUE),
                           leaf_ids = lt$timeslice)
  if (!is.null(res$member_labels)) meta$member_labels <- res$member_labels
  nested <- lapply(stats::setNames(tfs, tfs),
                   function(tf) res$leaftable[[tf]])
  tabs <- list()
  for (nm in c("attributes", "aliases", "labels")) {
    tab <- .rekey_member_table(attr(x, nm, exact = TRUE), bare, nested)
    if (!is.null(tab)) tabs[[nm]] <- tab
  }
  # the hours of an average day are DAYHOUR: renamed before the object is
  # built, since the class rejects them under the name HOUR
  ren <- identity
  if (!"DAYHOUR" %in% tfs &&
      .hour_is_dayhour(res$leaftable, tfs, meta[["year_fraction"]])) {
    ren <- .hour_to_dayhour
    meta <- .rename_meta_hour(meta)
    tabs <- lapply(tabs, function(tab) {
      tab$frame <- ren(as.character(tab$frame))
      tab
    })
  }
  lt <- res$leaftable
  names(lt) <- ren(names(lt))
  out <- Calendar(leaftable = lt, timeframes = ren(tfs),
                  members = stats::setNames(res$members,
                                            ren(names(res$members))),
                  meta = meta)
  if (length(tabs) > 0L) out <- do.call(S7::set_props, c(list(out), tabs))
  out
}

#' Bring a Calendar to the current form
#'
#' Converts a calendar saved by an earlier version of the package. Three
#' things are converted; a calendar that needs none is returned as is.
#'
#' * **The earlier layout.** Such a calendar stores bare labels in its
#'   timeframe columns (`h00`) and identifies its rows by a separate
#'   `timeslice` column. The result holds the members of each timeframe in
#'   its column (`m01_h00`), with the finest timeframe as the leaf column.
#'   The leaf ids are the former `timeslice` values, row for row.
#' * **The hours of an average day.** A timeframe named `HOUR` whose members
#'   are not each one hour of the year (`m12_h24`, `s4_h24`, a subset of
#'   one) is renamed `DAYHOUR`, in the leaftable, the members, the tokens
#'   and the other per-timeframe metadata. Member names stay as they are. A
#'   calendar of dated hours (`d365_h24`, or a subset of it) keeps `HOUR`.
#'   See the section on the two names in [`calendar_build()`].
#' * **The width.** A calendar stored without the `width` column of the
#'   leaftable gets it by the default rule: the full length of each
#'   timeslice, and one hour where the finest timeframe is `DAYHOUR` (see
#'   [`Calendar`]).
#'
#' Shares, weights and the rest of the metadata are unchanged. A stored
#' subset that carries no record of its source (see [`calendar_source()`])
#' is left without one; the record it has is carried over.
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

#' Keep `year_fraction` on the surviving share after a row subset
#'
#' `nestedscales::filter_scale()` keeps a subset of the leaves; a calendar's
#' `meta$year_fraction` is the sum of the shares it holds.
#' @noRd
.calendar_slice <- function(x, i, ...) {
  meta <- S7::prop(x, "meta")
  meta$year_fraction <- sum(S7::prop(x, "leaftable")$share)
  # a subset is classed as one, whatever the class of the design it is from
  if (!is.null(meta[["coverage"]])) meta$coverage_class <- "sampled"
  S7::set_props(x, meta = meta, .check = FALSE)
}

#' Keep the leaf column on the finest timeframe after a collapse
#'
#' `nestedscales::prune_scale()` makes a coarser frame the leaf layer and
#' fills the former leaf column with its codes. For a calendar the leaf
#' column IS the finest timeframe, so the leaf moves to the new finest
#' timeframe, the former column goes, and the per-timeframe metadata is cut
#' to the timeframes that remain.
#' @noRd
.calendar_collapse <- function(x, map, ...) {
  frames <- S7::prop(x, "frames")
  finest <- frames[length(frames)]
  leaf <- S7::prop(x, "leaf")
  # the engine sums the weight columns and drops the rest: the merged rows
  # get the default width
  if (identical(leaf, finest)) {
    lt <- .with_width(S7::prop(x, "leaftable"), frames,
                      .share_scale(S7::prop(x, "meta")))
    return(S7::set_props(x, leaftable = lt, .check = FALSE))
  }
  lt <- S7::prop(x, "leaftable")
  lt[[leaf]] <- NULL
  lt <- .with_width(lt, frames, .share_scale(S7::prop(x, "meta")))
  meta <- S7::prop(x, "meta")
  for (nm in c("tokens", "alignment", "cycle", "member_labels")) {
    if (is.null(meta[[nm]])) next
    kept <- meta[[nm]][intersect(names(meta[[nm]]), frames)]
    meta[[nm]] <- if (length(kept) > 0L) kept else NULL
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
#' list, so `meta$member_labels` is restored to named character vectors.
#' The record of a subset's source (`meta$sampled_from`, a name and an
#' identity) is plain text and comes back as it was written. A calendar held
#' in the record is written by `nestedscales` as a reference, not as an
#' object, so it does not come back: the `calendar` entry is dropped, the
#' name and identity are kept, and the record is marked `rebuild = FALSE`.
#' @noRd
.calendar_read_payload <- function(x, dir, header, ...) {
  meta <- S7::prop(x, "meta")
  if (is.list(meta[["member_labels"]])) {
    meta$member_labels <- lapply(meta[["member_labels"]], function(v) {
      if (is.list(v)) unlist(v) else v
    })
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
  out <- Calendar(leaftable = S7::prop(x, "leaftable"),
                  timeframes = S7::prop(x, "frames"),
                  members = S7::prop(x, "members"), meta = meta)
  tabs <- list()
  for (nm in c("attributes", "aliases", "labels")) {
    tab <- attr(x, nm, exact = TRUE)
    if (is.data.frame(tab) && nrow(tab) > 0L) tabs[[nm]] <- tab
  }
  if (length(tabs) > 0L) out <- do.call(S7::set_props, c(list(out), tabs))
  out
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
