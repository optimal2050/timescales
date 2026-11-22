# =============================================================================
# Calendar (S7 class) — slim core type
# =============================================================================
# A `Calendar` is a nested time partition of a (model) year:
#
#   * `leaftable`  — flat enumeration of leaf timeslices (one row per leaf,
#                    one column per timeframe plus `share`, `width`,
#                    `weight` and the derived `total`); each
#                    timeframe column holds the member of its row at that
#                    timeframe, so the finest one is the leaf column
#   * `timeframes` — ordered character vector naming the hierarchy, coarsest
#                    first (e.g. `c("MONTH", "MDAY", "HOUR")`)
#   * `members`    — named list giving each timeframe's ordered members, the
#                    nodes of the hierarchy (e.g. `members$MONTH = c("m01",
#                    ..., "m12")`, `members$HOUR = c("m01_h00", ...)`)
#   * `meta`       — small named list of model-level attributes:
#                      * `name`, `desc`            character
#                      * `year_start`              list(month, day)
#                      * `utc_offset_minutes`      single integer
#                      * `year_fraction`           numeric, default 1
#                      * `units`                   named numeric: hours of one
#                                                  unit of a timeframe
#                      * `sampled_from`            list(name, id) of the
#                                                  calendar a subset was taken
#                                                  from, plus `calendar` when
#                                                  the catalog cannot rebuild it
#
# Anything that can be derived from these (composite IDs, parent/child tables,
# regularity classification, ...) is computed on demand by separate functions.
# Nothing is cached on the object.
# =============================================================================

#' Calendar (S7 class)
#'
#' A nested time partition: a flat table of weighted leaf timeslices plus the
#' ordered hierarchy of timeframes that produced them.
#'
#' Construct with [`calendar()`] from the catalog, [`calendar_build()`] from
#' tokens, or [`calendar_from_leaftable()`] from a leaftable.
#'
#' The members of a timeframe are the nodes of the hierarchy at that
#' timeframe: `m01` at `MONTH`, `m01_h00` at `HOUR`. Each timeframe column of
#' the leaftable holds the member of its row, so a later timeframe nests in
#' the earlier ones and the finest timeframe identifies the rows: it is the
#' leaf column, and its members are the leaf timeslices. The label a token
#' gives a member inside its parent (`h00`) is not stored; it is read off the
#' member name where needed. A timeframe whose codes cross-cut the others (a
#' grouping added on top) is allowed anywhere but in the finest position.
#'
#' @section Share, width and weight:
#' Three numbers state the length of a leaf timeslice.
#'
#' * `share` is one unit of the timeslice's timeframe, as a fraction of the
#'   year: one hour of the year for a timeslice counted in hours, and the
#'   timeslice's own length for a month, a season, a day or a week.
#' * `width` is the length of the timeslice on the time axis, in those
#'   units, within its cycle. It is 1 unless given; any value above 0 is
#'   valid.
#' * `weight` is the number of times the timeslice repeats: the days an hour
#'   of an average day stands for, or the multiplicity of a sampled
#'   timeslice. It is 1 unless given. A weight of 0 leaves the timeslice out:
#'   the calendar keeps the row, and with it the whole structure of the
#'   year, and the timeslice takes no part in coverage, recasts or figures.
#'
#' The time a timeslice stands for is `share x width x weight`. It is kept
#' in the derived column `total`, which the constructor computes, and over
#' the timeslices of positive weight it sums to the part of the year the
#' calendar covers (`meta$year_fraction`; 1 for a complete or an averaged
#' design). Aggregation, coverage and the figures work with `total`.
#'
#' | timeslice | share | width | weight |
#' |---|---|---|---|
#' | a dated hour (`d365_h24`) | 1 hour | 1 | 1 |
#' | an hour of an average day (`WIN_h12` of `s4_h24`) | 1 hour | 1 | 90 |
#' | an hour-type block (`WIN_DAY` of `s4_hp3`) | 1 hour | 11 | 90 |
#' | a weekday (`MON` of `wd7`) | 1 day | 1 | 52.14 |
#' | a month (`m01` of `m12`) | 31 days | 1 | 1 |
#'
#' @section Units:
#' The unit of a timeframe may be declared in `meta$units`, a named numeric
#' vector of hours by timeframe (`c(HOUR = 1)`; a timeframe of
#' quarter-hours would declare 0.25). The share of every timeslice of a
#' finest timeframe with a declared unit must be that unit, and `width`
#' counts it. A timeframe without one is its own unit: the share is the
#' timeslice's own length. Both forms of one timeslice are valid and stand
#' for the same time: a month as `share` = 744 hours, `width` 1 with no
#' unit, or as `share` = 1 hour, `width` 744 with `units = c(MONTH = 1)`.
#' A timeframe named `HOUR` has the unit of one hour in every calendar,
#' declared or not: the share of its timeslices is one hour. An hour of an
#' average day is one hour that repeats, and a calendar that puts the days
#' into its share is not valid. A timeslice of `HOUR` may be several hours
#' wide: the hour types of the token `hp3` (`DAY`, `PEAK`, `NIGHT`) are
#' blocks of 11, 4 and 9 hours. The tokens `h24` and `hp3` declare the
#' unit, so the catalog designs built from them carry `HOUR = 1`. The units
#' are not part of the identity of the calendar ([`calendar_id()`]).
#'
#' @param leaftable `data.frame` with a numeric column `share`, optionally
#'   `width` and `weight` (1 where absent), plus
#'   one column per timeframe in `timeframes`, each holding the member of the
#'   row at that timeframe. The finest timeframe column must be unique. The
#'   column `total` is computed.
#' @param timeframes Ordered character vector of timeframe names (coarsest
#'   first); each name must appear as a column in `leaftable`.
#' @param members Named list; `members[[tf]]` is the full ordered set of
#'   members at timeframe `tf`. Must equal `unique(leaftable[[tf]])` as a
#'   set.
#' @param meta Named list of model-level attributes (`name`, `desc`,
#'   `year_start`, `utc_offset_minutes`, `year_fraction`, `units`; for a
#'   subset also
#'   `sampled_from`, the record of the calendar it was taken from, see
#'   [`calendar_source()`]).
#'
#' @returns A `Calendar` object: an S7 object with properties `leaftable`,
#'   `timeframes`, `members` and `meta`.
#' @export
Calendar <- S7::new_class(
  "Calendar",
  parent = nestedscales::scale_class(),
  properties = list(
    # `timeframes` is this dimension's name for the inherited `frames`, so
    # every existing `@timeframes` access keeps working. The alias setter
    # no-ops on NULL: S7 writes each dynamic property once at construction.
    timeframes = nestedscales::scale_alias_property("frames")
  ),
  constructor = function(leaftable, timeframes, members, meta = list()) {
    # names on `timeframes` would defeat comparisons with the leaf column
    if (is.character(timeframes)) timeframes <- unname(timeframes)
    # `width` and `weight` default to 1; `total` is computed from the three
    leaftable <- .with_lengths(leaftable, timeframes)
    # `total` is the one weight the shared engine works with. It is declared
    # only when it is there, finite and not negative: a table it could not
    # be computed for, or one with a negative weight, is reported by this
    # package's validator, and declaring it would make the inherited one
    # complain first, without naming the timeslices.
    if (is.data.frame(leaftable) && is.list(meta)) {
      tot <- leaftable[["total"]]
      if (is.numeric(tot) && all(is.finite(tot)) && all(tot >= 0)) {
        meta$weights <- "total"
        meta$default_weight <- "total"
      } else {
        meta$weights <- NULL
        meta$default_weight <- NULL
      }
    }
    S7::new_object(
      nestedscales::scale_class()(
        leaftable = leaftable,
        frames    = timeframes,
        members   = members,
        # the finest timeframe identifies the rows
        leaf      = if (is.character(timeframes) && length(timeframes) > 0L) {
          timeframes[[length(timeframes)]]
        } else {
          "timeslice"
        },
        meta      = meta
      )
    )
  },
  validator = function(self) {
    errs <- character()

    leaftable <- S7::prop(self, "leaftable")
    timeframes <- S7::prop(self, "timeframes")
    members <- S7::prop(self, "members")
    meta <- S7::prop(self, "meta")

    # leaves ------------------------------------------------------------------
    if (!is.data.frame(leaftable)) {
      return("`leaftable` must be a data.frame")
    }
    required <- .LENGTH_COLS
    missing <- setdiff(required, names(leaftable))
    if (length(missing) > 0) {
      errs <- c(errs, sprintf("`leaftable` missing columns: %s",
                              paste(missing, collapse = ", ")))
    }

    # timeframes --------------------------------------------------------------
    if (!is.character(timeframes) || length(timeframes) == 0L ||
        anyNA(timeframes) || any(timeframes == "")) {
      errs <- c(errs, "`timeframes` must be a non-empty character vector")
    } else if (anyDuplicated(timeframes)) {
      errs <- c(errs, "`timeframes` must be unique")
    } else if (any(timeframes %in% c("slice", "timeslice", .LENGTH_COLS))) {
      # reserved leaf-table column names: a timeframe called `share` would
      # silently corrupt the leaftable (`slice` stays reserved as the
      # pre-rename spelling)
      errs <- c(errs, paste0("`timeframes` must not use the reserved names ",
                             "slice, timeslice, share, width, weight, total"))
    } else {
      missing_cols <- setdiff(timeframes, names(leaftable))
      if (length(missing_cols) > 0) {
        errs <- c(errs, sprintf("`leaftable` missing timeframe columns: %s",
                                paste(missing_cols, collapse = ", ")))
      }
      # the leaf column is the finest timeframe; `attr()` because an object
      # of an earlier class definition stores the property as `key`
      leaf <- attr(self, "leaf", exact = TRUE) %||%
        attr(self, "key", exact = TRUE)
      if (!identical(leaf, timeframes[length(timeframes)])) {
        errs <- c(errs, paste0(
          "the leaf column must be the finest timeframe; a calendar in the ",
          "earlier layout (bare labels and a `timeslice` column) is ",
          "converted with upgrade_calendar()"))
      }
    }

    # levels ------------------------------------------------------------------
    if (!is.list(members)) {
      errs <- c(errs, "`members` must be a list")
    } else if (length(errs) == 0L) {
      missing_lv <- setdiff(timeframes, names(members))
      if (length(missing_lv) > 0) {
        errs <- c(errs, sprintf("`members` missing entries for: %s",
                                paste(missing_lv, collapse = ", ")))
      }
      for (tf in intersect(timeframes, names(members))) {
        lv <- members[[tf]]
        if (!is.character(lv) || length(lv) == 0L ||
            anyNA(lv) || any(lv == "") || anyDuplicated(lv)) {
          errs <- c(errs, sprintf(
            "`members[[\"%s\"]]` must be a unique non-empty character vector",
            tf))
          next
        }
        seen <- unique(as.character(leaftable[[tf]]))
        if (!setequal(seen, lv)) {
          errs <- c(errs, sprintf(
            paste0("`members[[\"%s\"]]` must contain exactly the values ",
                   "present in `leaftable$%s`"),
            tf, tf))
        }
      }
    }

    # share, width, weight, total and the units -------------------------------
    for (nm in intersect(c("width", "weight"), names(leaftable))) {
      if (!is.numeric(leaftable[[nm]])) {
        errs <- c(errs, sprintf(
          "`leaftable$%s` must be finite numeric values", nm))
      }
    }
    if ("share" %in% names(leaftable)) {
      sh <- leaftable$share
      if (!is.numeric(sh) || any(!is.finite(sh)) || any(sh <= 0)) {
        errs <- c(errs, "`leaftable$share` must be finite numeric values > 0")
      }
    }
    if (length(errs) == 0L && is.list(meta)) {
      errs <- c(errs, .length_errors(leaftable, timeframes, meta))
    }

    # meta --------------------------------------------------------------------
    if (!is.list(meta)) {
      errs <- c(errs, "`meta` must be a list")
    } else {
      yf <- meta$year_fraction %||% 1
      if (!is.numeric(yf) || length(yf) != 1L || !is.finite(yf) || yf <= 0) {
        errs <- c(errs,
                  "`meta$year_fraction` must be a single finite numeric > 0")
      } else if (length(errs) == 0L) {
        # the timeslices stand for `year_fraction` together; one left out
        # (weight 0) takes its part away
        tot <- sum(leaftable$total)
        if (tot - yf > 1e-9 ||
            (yf - tot > 1e-9 && all(leaftable$weight > 0))) {
          errs <- c(errs, sprintf(
            paste0("the timeslices stand for %g of the year together (the ",
                   "sum of share x width x weight); it must equal ",
                   "`meta$year_fraction` (%g)"),
            tot, yf))
        }
      }

      # sample bookkeeping: coverage must be verifiable from the object
      # (the exact mirror of the geoscales Geoscale validator)
      # [[ ]] indexing: `meta$coverage` would partial-match the catalog's
      # `meta$coverage_class`
      if (!is.null(meta[["coverage"]])) {
        cov <- meta[["coverage"]]
        if (!is.numeric(cov) || is.null(names(cov)) ||
            !all(names(cov) %in% "total")) {
          errs <- c(errs, paste0("`meta$coverage` must be a numeric named ",
                                 "\"total\""))
        } else if (!all(is.finite(cov)) || any(cov <= 0) || any(cov > 1)) {
          errs <- c(errs, "`meta$coverage` values must lie in (0, 1]")
        } else if (!is.null(meta[["parent_totals"]])) {
          pt <- meta[["parent_totals"]]
          for (w in intersect(names(cov), names(pt))) {
            if (!w %in% names(leaftable) || !is.numeric(leaftable[[w]])) next
            got <- sum(leaftable[[w]], na.rm = TRUE) / pt[[w]]
            if (abs(got - cov[[w]]) > 1e-8) {
              errs <- c(errs, sprintf(
                paste0("`meta$coverage[\"%s\"]` (%.6g) does not match the ",
                       "leaftable (%.6g)"),
                w, cov[[w]], got))
            }
          }
        }
        if (!is.null(meta[["parent_name"]]) &&
            !(is.character(meta[["parent_name"]]) &&
              length(meta[["parent_name"]]) == 1L)) {
          errs <- c(errs, "`meta$parent_name` must be a single string")
        }
      }

      ys <- meta$year_start
      if (!is.null(ys)) {
        if (!is.list(ys) || is.null(ys$month) || is.null(ys$day)) {
          errs <- c(errs, "`meta$year_start` must be `list(month = , day = )`")
        } else {
          m <- as.integer(ys$month)
          d <- as.integer(ys$day)
          if (length(m) != 1L || is.na(m) || m < 1 || m > 12) {
            errs <- c(errs,
                      "`meta$year_start$month` must be an integer in 1:12")
          }
          if (length(d) != 1L || is.na(d) || d < 1 || d > 31) {
            errs <- c(errs, "`meta$year_start$day` must be an integer in 1:31")
          }
        }
      }

      uom <- meta$utc_offset_minutes
      if (!is.null(uom)) {
        if (!is.numeric(uom) || length(uom) != 1L || !is.finite(uom) ||
            abs(uom - round(uom)) > 1e-10) {
          errs <- c(errs, paste0("`meta$utc_offset_minutes` must be a single ",
                                 "integer (minutes)"))
        }
      }
    }

    if (length(errs) == 0L) NULL else errs
  }
)

# The words this dimension uses, interpolated into the shared engine's error
# messages so a Calendar flowing through nestedscales still says "timeframe"
# and "timeslice" rather than "frame" and "member". Registered against the
# external generic (activated by S7::methods_register() in .onLoad).
.scale_vocab_generic <- S7::new_external_generic("nestedscales",
                                                 "scale_vocab", "x")
S7::method(.scale_vocab_generic, Calendar) <- function(x, ...) {
  list(object = "Calendar", frame = "timeframe", frames = "timeframes",
       member = "timeslice", members = "timeslices",
       leaves = "leaf timeslices",
       register_rule = "register_calendar_rule()",
       register_map = "register_calendar_map_between()")
}

# Format / print ---------------------------------------------------------------

S7::method(format, Calendar) <- function(x, ...) {
  x <- .check_calendar(x, "x")
  sprintf("<Calendar[%s] leaf=%d>",
          paste(S7::prop(x, "timeframes"), collapse = "/"),
          nrow(S7::prop(x, "leaftable")))
}

#' @export
#' @method print Calendar
print.Calendar <- function(x, ...) {
  x <- .check_calendar(x, "x")
  meta <- S7::prop(x, "meta")
  tf   <- S7::prop(x, "timeframes")
  lv   <- S7::prop(x, "members")
  lf   <- S7::prop(x, "leaftable")

  name <- meta$name %||% ""
  cat("Calendar:", if (nzchar(name)) name else "<unnamed>", "\n")
  if (!is.null(meta$desc) && nzchar(meta$desc)) {
    cat("Description:", meta$desc, "\n")
  }

  cat("Timeframes (", length(tf), "):\n", sep = "")
  for (t in tf) {
    n <- length(lv[[t]])
    tok <- .meta_token(x, t)
    aln <- meta$alignment[[t]]
    unit <- .calendar_units(meta, tf)[t]
    extras <- c(if (!is.null(tok)) paste0("token: ", tok),
                if (!is.null(aln)) paste0("alignment: ", aln),
                if (!is.na(unit)) sprintf("unit: %g h", unit))
    cat("  - ", t, " (", n, ")",
        if (length(extras) > 0) paste0(" [", paste(extras, collapse = ", "),
                                       "]"),
        "\n", sep = "")
  }
  cat("Leaf timeslices: ", nrow(lf), "\n", sep = "")
  cat("year_fraction: ", meta$year_fraction %||% 1, "\n", sep = "")
  rec <- .source_record(x)
  if (!is.null(rec)) {
    src <- .source_of(x)
    cat("Sampled from: ", rec[["name"]],
        if (!is.null(src)) {
          sprintf(" (%d leaf timeslices)", nrow(S7::prop(src, "leaftable")))
        },
        "\n", sep = "")
  }
  if (!is.null(meta$year_start)) {
    cat(sprintf("year_start: month=%d, day=%d\n",
                as.integer(meta$year_start$month),
                as.integer(meta$year_start$day)))
  }
  if (!is.null(meta$utc_offset_minutes)) {
    cat("utc_offset_minutes: ", meta$utc_offset_minutes, "\n", sep = "")
  }
  invisible(x)
}

S7::method(print, Calendar) <- print.Calendar

# Backward-compat alias: dispatch on the fully-qualified S7 class name so
# base-R `print()` finds it before falling through to `print.S7_object`.
#' @export
`print.timescales::Calendar` <- print.Calendar

# Summary ----------------------------------------------------------------------

#' Summarize a Calendar
#'
#' Complements [print()] with the quantitative view: coverage of a
#' sampled calendar, share/width/weight statistics, and the catalog
#' classification when present. Returns a `"summary_Calendar"` object
#' (a list) with its own print method — the mirror of
#' `summary.Geoscale()` in geoscales.
#'
#' @param object A [Calendar].
#' @param x A `"summary_Calendar"` object (the print method's argument).
#' @param ... Ignored.
#' @return `summary()` returns a list of class `"summary_Calendar"`:
#'   `name`, `desc`, `timeframes` (named member counts), `tokens` (the
#'   token of each timeframe built from one), `n_timeslices`,
#'   `year_fraction`, `coverage` (see
#'   [calendar_coverage()]), `sampled`, `n_left_out` (the number of
#'   timeslices of weight 0), `parent_name`,
#'   `coverage_class` (`"complete"`, `"truncated"` or `"averaged"`
#'   for a catalog design, `"sampled"` for a subset taken with
#'   [filter_calendar()]), `regularity` (catalog designs and their
#'   subsets), `share_range`, `width_range` (timeframe units),
#'   `weight_range`, `total_range` (the part of the year a timeslice stands
#'   for), `units` (hours of one unit, by timeframe), `year_start`,
#'   `utc_offset_minutes`.
#' @examples
#' summary(calendar("m12_h24"))
#' summary(filter_calendar(calendar("s4_h24"), "SEASON", "WIN"))
#' @export
#' @method summary Calendar
summary.Calendar <- function(object, ...) {
  object <- .check_calendar(object, "object")
  meta <- S7::prop(object, "meta")
  lv <- S7::prop(object, "members")
  lf <- S7::prop(object, "leaftable")
  tfs <- S7::prop(object, "timeframes")
  cov <- calendar_coverage(object)
  out <- list(
    name = meta[["name"]] %||% "",
    desc = meta[["desc"]] %||% "",
    timeframes = vapply(lv, length, integer(1)),
    tokens = meta[["tokens"]],
    n_timeslices = nrow(lf),
    year_fraction = meta[["year_fraction"]] %||% 1,
    coverage = cov,
    sampled = any(cov < 1),
    n_left_out = sum(lf$weight <= 0),
    parent_name = meta[["parent_name"]],
    coverage_class = meta[["coverage_class"]],
    regularity = meta[["regularity"]],
    share_range = range(lf$share),
    width_range = range(lf$width),
    weight_range = range(lf$weight),
    total_range = range(lf$total),
    units = .calendar_units(meta, tfs),
    year_start = meta[["year_start"]],
    utc_offset_minutes = meta[["utc_offset_minutes"]]
  )
  class(out) <- "summary_Calendar"
  out
}

S7::method(summary, Calendar) <- summary.Calendar

#' @rdname summary.Calendar
#' @export
`summary.timescales::Calendar` <- summary.Calendar

#' @rdname summary.Calendar
#' @export
#' @method print summary_Calendar
print.summary_Calendar <- function(x, ...) {
  cat("<summary of Calendar", if (nzchar(x$name)) paste0("'", x$name, "'"),
      ">\n")
  if (nzchar(x$desc)) cat("  desc:          ", x$desc, "\n", sep = "")
  cat("  timeframes:     ",
      paste(sprintf("%s (%d)", names(x$timeframes), x$timeframes),
            collapse = " / "), "\n", sep = "")
  if (length(x$tokens) > 0L) {
    cat("  tokens:         ",
        paste(sprintf("%s = %s", names(x$tokens), x$tokens),
              collapse = ", "), "\n", sep = "")
  }
  cat("  timeslices:     ", x$n_timeslices, "\n", sep = "")
  cat("  year_fraction:  ", format(x$year_fraction, digits = 6), "\n",
      sep = "")
  if (isTRUE(x$sampled)) {
    cat("  SAMPLED:        ",
        sprintf("%.1f%% of the year", 100 * x$coverage[[1L]]),
        if (!is.null(x$parent_name) && nzchar(x$parent_name)) {
          paste0(" of '", x$parent_name, "'")
        },
        "\n", sep = "")
  }
  if (isTRUE(x$n_left_out > 0L)) {
    cat("  left out:       ", x$n_left_out, " of ", x$n_timeslices,
        " timeslices (weight 0)\n", sep = "")
  }
  if (identical(x$coverage_class, "sampled")) {
    # a subset: the catalog classes describe a design, not a sample of one
    cat("  class:          sampled\n")
  } else if (!is.null(x$coverage_class)) {
    cat("  catalog:        ", x$coverage_class,
        if (!is.null(x$regularity)) paste0(", ", x$regularity),
        "\n", sep = "")
  }
  rng <- function(v) paste(format(v, digits = 4), collapse = " .. ")
  finest <- names(x$timeframes)[length(x$timeframes)]
  unit <- x$units[finest]
  cat("  share range:    ", rng(x$share_range), "\n", sep = "")
  cat("  width range:    ", rng(x$width_range),
      if (length(unit) == 1L && !is.na(unit)) {
        sprintf(" (units of %g h)", unit)
      },
      "\n", sep = "")
  cat("  weight range:   ", rng(x$weight_range), "\n", sep = "")
  cat("  total range:    ", rng(x$total_range), "\n", sep = "")
  if (!is.null(x$year_start)) {
    cat(sprintf("  year_start:     month=%d, day=%d\n",
                as.integer(x$year_start$month),
                as.integer(x$year_start$day)))
  }
  if (!is.null(x$utc_offset_minutes)) {
    cat("  utc offset:     ", x$utc_offset_minutes, " min\n", sep = "")
  }
  invisible(x)
}

# Other base generics ----------------------------------------------------------

#' @rdname calendar_queries
#' @export
#' @method names Calendar
names.Calendar <- function(x) calendar_timeframes(x)

S7::method(names, Calendar) <- names.Calendar

#' @export
`names.timescales::Calendar` <- names.Calendar
