# =============================================================================
# Token-driven calendar constructors (layers 1 and 2)
# =============================================================================
# Layer 2: `calendar_build(token1, token2, ...)` — declarative, by tokens.
# Layer 1: `calendar(name)` — name-based shortcut; parses "d365_h24" etc.
#
# Both delegate to `calendar_from_leaftable()` (layer 3) under the hood.
# =============================================================================

#' Build a Calendar from token names
#'
#' Declarative constructor: name the timeframe vocabulary tokens in coarsest-
#' to-finest order. The Cartesian product of their labels becomes the leaf
#' table; the part of the year a leaf stands for is the product of its
#' tokens' shares, scaled to `year_fraction`, and is stated as `share`,
#' `width` and `weight` (see the section below). A later token is nested in
#' the earlier ones: the members
#' of its timeframe are named by the path of labels down to it (`m01_h00`
#' for hour `h00` of month `m01`), and those of the last token are the leaf
#' timeslices.
#'
#' @section Share, width and weight of the built calendar:
#' The finest token decides how the length of a leaf timeslice is stated
#' (see the section of the same name in [`Calendar`]).
#'
#' * An hourly token (`h24`) gives the timeframe `HOUR`, whose unit is one
#'   hour: `share` is one hour of the year (1/8760 of a 365-day year;
#'   1/8784, 1/8736 or 1/8640 for a year of 366, 364 or 360 dated days),
#'   `width` is 1 and `weight` is the number of times the hour repeats. After
#'   a token of dated days (`d365_h24`) that is 1. Otherwise the hour is one
#'   of an average day and the weight is the days it stands for: 31 for
#'   `m01_h00` of `m12_h24`, 90 for `WIN_h12` of `s4_h24`.
#' * A token of hour types (`hp3`) gives the timeframe `HOUR` as well, with
#'   timeslices that are blocks of hours, in their order within a day:
#'   `DAY` (h06-h16) is 11 hours wide, `PEAK` (h17-h20) 4 and `NIGHT`
#'   (h21-h05) 9. The share is one hour and the weight is the days the
#'   block stands for (1 on `d365_hp3`, 90 on `s4_hp3`).
#' * A token of weekdays or day types (`wd7`, `wk2`) has no unit: the share
#'   of a timeslice is its own length within a week (one day for a weekday,
#'   five days for `WORKDAY`), the width is 1 and the weight is the number
#'   of weeks.
#' * Any other finest token (`m12`, `q4`, `d365`, `w52`, ...) gives
#'   timeslices that are their own unit: the share is the timeslice's own
#'   length, width 1, weight 1.
#'
#' The units stated by tokens are recorded in `meta$units` (`HOUR = 1`).
#' The share of a timeslice of `HOUR` is one hour in every calendar, and a
#' calendar that gives it another share is rejected; the hours a timeslice
#' spans are its width. The hour of the day is read from single hours
#' ([`tsl2hour()`]); it is not defined for a block.
#'
#' @param ... Character token names (see [`list_calendar_tokens()`]) in
#'   coarsest-first order, as positional arguments; each token's timeframe
#'   must be unique within the call. Additional NAMED entries are appended
#'   to `meta` of the resulting [`Calendar`] (names colliding with
#'   construction arguments are an error).
#' @param name Calendar name. Defaults to `paste(tokens, collapse = "_")`.
#' @param desc Free-text description.
#' @param year_start `list(month = , day = )`; defaults to January 1. A
#'   nontrivial anchor makes the model year span
#'   `[year_start(y), year_start(y + 1))`, anchors `YDAY`/`YEAR` to it, and
#'   rotates the MONTH/QUARTER member order so the anchor month comes
#'   first -- labels stay Gregorian (`m04` is April, always).
#' @param utc_offset_minutes Integer minutes; defaults to 0 (UTC). Local
#'   time = UTC + offset; e.g. `330L` for IST (UTC+5:30). Constant offsets
#'   only.
#' @param year_fraction Year fraction covered. Defaults to 1.
#'
#' @return A [`Calendar`].
#'
#' @section Fiscal calendars:
#' The catalog ships April-start fiscal designs -- `fy04_m12`,
#' `fy04_m12_h24`, `fy04_q4`, `fy04_q4_h24`, `fy04_d365`, `fy04_d365_h24`
#' -- for reporting systems whose year runs April..March (India, Japan).
#' The model year `y` spans `[y-04-01, y+1-04-01)` and the anchored `YEAR`
#' is the STARTING Gregorian year (Indian "FY 2021-22" is model year
#' 2021). Labels stay Gregorian (`m04` is April, `Q2` is Apr-Jun); the
#' fiscal identity lives in the anchored `YEAR`/`YDAY` and the April-first
#' member order. The entries are defined in UTC like the rest of the
#' catalog -- data already in Indian local time maps as-is, and true-UTC
#' instants use `calendar("fy04_m12", utc_offset_minutes = 330L)` (IST).
#' Other anchors follow the same pattern by argument, e.g.
#' `calendar("m12", year_start = list(month = 7L, day = 1L))`.
#'
#' @examples
#' cal <- calendar_build("d365", "h24", name = "d365_h24")
#' cal
#'
#' cal2 <- calendar_build("m12", "h24")
#' cal2
#' @export
calendar_build <- function(...,
                           name = NULL,
                           desc = "",
                           year_start = list(month = 1L, day = 1L),
                           utc_offset_minutes = 0L,
                           year_fraction = 1) {
  args  <- list(...)
  named <- names(args)
  if (is.null(named)) named <- rep("", length(args))
  is_token <- !nzchar(named)
  tokens <- args[is_token]

  if (length(tokens) == 0L) {
    stop("`calendar_build()` requires at least one token name as a ",
         "positional argument", call. = FALSE)
  }
  if (!all(vapply(tokens, function(x) is.character(x) && length(x) == 1L,
                  logical(1)))) {
    stop("Token arguments must be single character strings", call. = FALSE)
  }
  tokens <- vapply(tokens, identity, character(1))

  # Look up tokens
  defs <- lapply(tokens, get_calendar_token)
  tfs  <- vapply(defs, `[[`, character(1), "timeframe")
  if (anyDuplicated(tfs)) {
    stop("Duplicate timeframes among tokens: ",
         paste(tfs[duplicated(tfs)], collapse = ", "),
         call. = FALSE)
  }

  # Named extras in `...` are appended to `meta` (documented contract);
  # names colliding with construction arguments are user errors, not meta
  extra <- args[!is_token]
  reserved <- unique(c(names(formals(calendar_from_leaftable)),
                       "tokens", "alignment"))
  bad_extra <- intersect(names(extra), reserved)
  if (length(bad_extra) > 0L) {
    stop("Named argument(s) ", paste0("`", bad_extra, "`", collapse = ", "),
         " collide with construction arguments; rename the meta entr",
         if (length(bad_extra) > 1L) "ies" else "y", call. = FALSE)
  }

  # Expand each token; columns are kept as factors for stable ordering
  expansions <- lapply(defs, function(d) d$expand())

  # Fiscal member ordering: a nontrivial year_start rotates the year-cyclic
  # vocabularies (MONTH, QUARTER) so the anchor month's label comes first --
  # m04..m03 for an April start. Labels stay GREGORIAN (m04 is April,
  # always); only the ORDER changes, and each label keeps its own share.
  if (.nontrivial_year_start(year_start)) {
    expansions <- lapply(seq_along(expansions), function(i) {
      .rotate_fiscal(expansions[[i]], tfs[i], year_start)
    })
  }

  # Build the Cartesian product
  label_lists <- lapply(seq_along(expansions), function(i) {
    expansions[[i]]$label
  })
  names(label_lists) <- tfs

  grid <- do.call(expand.grid,
                  c(label_lists,
                    list(stringsAsFactors = FALSE, KEEP.OUT.ATTRS = FALSE)))

  # The part of the year of each leaf: the product of the per-token shares
  total <- rep(year_fraction, nrow(grid))
  piece <- NULL
  for (i in seq_along(expansions)) {
    e <- expansions[[i]]
    piece <- unname(stats::setNames(e$share, e$label)[grid[[tfs[i]]]])
    total <- total * piece
  }
  # stated as share, width and weight by the unit and the cycle of the
  # finest token
  last <- defs[[length(defs)]]
  len <- .arrange_lengths(as.numeric(total), .chain_year_hours(defs),
                          unit = last[["unit"]], cycle = last[["cycle"]],
                          piece = piece)
  # timeslices finer than single hours take the repetition of their hour
  at_hour <- match("HOUR", tfs)
  if (!is.na(at_hour) && at_hour < length(tfs) && is.null(last[["unit"]]) &&
      is.null(last[["cycle"]]) && is.null(defs[[at_hour]][["cycle"]])) {
    hour <- do.call(paste, c(unname(grid[tfs[seq_len(at_hour)]]), sep = "_"))
    len <- .arrange_under_hour(as.numeric(total), hour,
                               .chain_year_hours(defs))
  }
  grid$share  <- len$share
  grid$width  <- len$width
  grid$weight <- len$weight

  # Levels: the original ordered label set per timeframe (preserves order)
  levels_list <- stats::setNames(label_lists, tfs)

  if (is.null(name)) name <- paste(tokens, collapse = "_")

  # Provenance: which token built each timeframe, and the alignment each
  # token declares (how real instants beyond its vocabulary map onto it)
  tokens_by_tf <- stats::setNames(tokens, tfs)
  alignment <- lapply(defs, `[[`, "alignment")
  names(alignment) <- tfs
  alignment <- alignment[!vapply(alignment, is.null, logical(1))]
  # the period a typological frame's members tile (see `cycle` in .TOKENS)
  cycle <- lapply(defs, `[[`, "cycle")
  names(cycle) <- tfs
  cycle <- cycle[!vapply(cycle, is.null, logical(1))]
  # the unit a token states for its timeframe, in hours
  units <- lapply(defs, `[[`, "unit")
  names(units) <- tfs
  units <- unlist(units[!vapply(units, is.null, logical(1))])

  do.call(calendar_from_leaftable, c(
    list(
      leaftable          = grid,
      timeframes         = tfs,
      members            = levels_list,
      name               = name,
      desc               = desc,
      year_start         = year_start,
      utc_offset_minutes = utc_offset_minutes,
      year_fraction      = year_fraction,
      layout             = "bare",
      tokens             = tokens_by_tf,
      alignment          = if (length(alignment) > 0L) alignment else NULL,
      cycle              = if (length(cycle) > 0L) cycle else NULL,
      units              = units
    ),
    extra
  ))
}

#' Rotate a year-cyclic token expansion to start at the fiscal anchor
#'
#' Only full-cardinality MONTH (12) and QUARTER (4) vocabularies rotate;
#' everything else (YDAY is inherently anchored, HOUR is
#' sub-daily, SEASON
#' straddles the year boundary by design) is returned unchanged.
#' @noRd
.rotate_fiscal <- function(expansion, tf, year_start) {
  n <- nrow(expansion)
  start <- if (tf == "MONTH" && n == 12L) {
    as.integer(year_start$month)
  } else if (tf == "QUARTER" && n == 4L) {
    (as.integer(year_start$month) - 1L) %/% 3L + 1L
  } else {
    1L
  }
  if (start <= 1L) return(expansion)
  expansion[c(start:n, 1:(start - 1L)), , drop = FALSE]
}

#' Build a Calendar by name
#'
#' Convenience shortcut. Names listed in [`calendar_catalog()`] build the
#' catalog design (with `coverage_class`/`regularity` metadata attached; the
#' `m12_md*` family uses a dedicated ragged month/day builder). Any other
#' name is parsed as `_`-joined tokens and dispatched to
#' [`calendar_build()`]. The leading `y_` prefix (year-qualified) is
#' stripped and recorded in `meta$year_qualified`.
#'
#' @param name Character scalar — a token-style calendar name (`"d365"`,
#'   `"d365_h24"`, `"m12_h24"`, `"q4_h24"`, ...).
#' @param ... Passed through to [`calendar_build()`] (`year_start`,
#'   `utc_offset_minutes`, `year_fraction`, `desc`).
#'
#' @return A [`Calendar`].
#'
#' @examples
#' calendar("d365_h24")
#' calendar("m12_h24")
#' @rdname calendar_build
#' @export
calendar <- function(name, ...) {
  if (!is.character(name) || length(name) != 1L || !nzchar(name)) {
    stop("`name` must be a single non-empty character string", call. = FALSE)
  }

  year_qualified <- FALSE
  parsed_name <- name
  if (startsWith(parsed_name, "y_")) {
    year_qualified <- TRUE
    parsed_name <- sub("^y_", "", parsed_name)
  }

  # Catalog entries first: they carry coverage_class/regularity metadata,
  # and the m12_md* designs are non-Cartesian (not a token product)
  entry <- .CALENDAR_CATALOG[[parsed_name]]
  if (!is.null(entry)) {
    cal <- .calendar_from_catalog(parsed_name, entry, name = name, ...)
    if (year_qualified) {
      cal@meta$year_qualified <- TRUE
    }
    return(cal)
  }

  tokens <- strsplit(parsed_name, "_", fixed = TRUE)[[1]]
  unknown <- setdiff(tokens, list_calendar_tokens())
  if (length(unknown) > 0L) {
    stop("Unknown token(s) in '", name, "': ",
         paste(unknown, collapse = ", "),
         ". Use list_calendar_tokens() to see available tokens and ",
         "calendar_catalog() for the named designs, or ",
         "register_calendar_token() to add custom tokens.",
         call. = FALSE)
  }

  cal <- do.call(calendar_build,
                 c(as.list(tokens), list(name = name, ...)))
  if (year_qualified) {
    cal@meta$year_qualified <- TRUE
  }
  cal
}
