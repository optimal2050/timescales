# =========================================================================== #
# make_json_goldens.R -- broad cross-language goldens for the Python port.
#
# Usage (from the package root):
#   Rscript tools/specs/make_json_goldens.R [path/to/nestedscales | installed]
#
# Loads timescales from SOURCE on top of nestedscales loaded from SOURCE
# (default ../nestedscales), or on top of the installed nestedscales when the
# argument is `installed`. The header of every file names both versions.
# Writes specs/json/<topic>.json: each case is a call (function, calendars,
# data, arguments) and its result, with every warning and error message.
# A zero-row table result also lists its `columns`. A case with `warm` holds
# calls to make first, in the same session and with no cache cleared in
# between: the result of the case must not depend on them.
# Complements specs/golden/ (the small hand-picked set the R suite replays).
# =========================================================================== #

args <- commandArgs(trailingOnly = TRUE)
ns_path <- if (length(args)) args[[1]] else file.path("..", "nestedscales")
suppressMessages({
  if (!identical(ns_path, "installed")) {
    pkgload::load_all(ns_path, quiet = TRUE, export_all = FALSE)
  }
  pkgload::load_all(".", quiet = TRUE, export_all = FALSE)
})
out_dir <- file.path("specs", "json")
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

vec <- function(x) I(as.character(x))
iso <- function(x) {
  s <- format(x, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  s[is.na(x)] <- NA
  I(s)
}
rows <- function(df) {
  df <- as.data.frame(df)
  for (c in names(df)) {
    if (inherits(df[[c]], "POSIXct")) df[[c]] <- as.character(iso(df[[c]]))
    if (is.factor(df[[c]])) df[[c]] <- as.character(df[[c]])
  }
  if (nrow(df) == 0L) return(I(list()))
  lapply(seq_len(nrow(df)), function(i) as.list(df[i, , drop = FALSE]))
}
tab <- function(df) list(
  columns = lapply(df, function(c) {
    if (inherits(c, "POSIXct")) iso(c)
    else if (is.character(c)) vec(c) else I(as.numeric(c))
  }),
  types = lapply(df, function(c) {
    if (inherits(c, "POSIXct")) "datetime"
    else if (is.character(c)) "string" else "double"
  })
)

# A calendar spec: list(name = , args = list(...), filter = list(tf, members),
# leave_out = list(tf, members), prune = tf) -- rebuilt identically by every
# binding. `filter` keeps the leaf timeslices under the named members of a
# timeframe; `leave_out` keeps every row and sets the weight of the leaf
# timeslices OUTSIDE the named members to 0; `prune` comes last.
cal <- function(name, ..., filter = NULL, leave_out = NULL, prune = NULL) {
  list(name = name, args = list(...), filter = filter,
       leave_out = leave_out, prune = prune)
}
build_cal <- function(spec) {
  x <- do.call(calendar, c(list(spec$name), spec$args))
  if (!is.null(spec$filter)) {
    x <- filter_calendar(x, spec$filter[[1]],
                         timeslice = unlist(spec$filter[[2]]))
  }
  if (!is.null(spec$leave_out)) {
    lt <- calendar_leaftable(x)
    lt$weight[!lt[[spec$leave_out[[1]]]] %in% unlist(spec$leave_out[[2]])] <- 0
    x <- Calendar(leaftable = lt, timeframes = S7::prop(x, "timeframes"),
                  members = S7::prop(x, "members"), meta = S7::prop(x, "meta"))
  }
  if (!is.null(spec$prune)) x <- prune_calendar(x, spec$prune)
  x
}

describe <- function(x) {
  lt <- calendar_leaftable(x)
  m <- S7::prop(x, "meta")
  small <- nrow(lt) <= 400L
  list(
    frames = vec(calendar_timeframes(x)),
    members = lapply(S7::prop(x, "members"), vec),
    leaf = S7::prop(x, "leaf"),
    n = nrow(lt), share_sum = sum(lt$share), width_sum = sum(lt$width),
    weight_sum = sum(lt$weight), total_sum = sum(lt$total),
    name = m[["name"]], parent_name = m[["parent_name"]],
    year_fraction = m[["year_fraction"]] %||% 1,
    tokens = if (!is.null(m$tokens)) as.list(m$tokens),
    units = if (!is.null(m$units)) as.list(m$units),
    id = calendar_id(x),
    sampled_from = calendar_source(x, record = TRUE),
    alignment = if (!is.null(m$alignment)) as.list(m$alignment),
    year_start = m$year_start, utc_offset_minutes = m$utc_offset_minutes,
    coverage_class = m[["coverage_class"]], regularity = m[["regularity"]],
    coverage = if (!is.null(m[["coverage"]])) as.list(m[["coverage"]]),
    leaftable = rows(if (small) lt else rbind(utils::head(lt, 30), utils::tail(lt, 30))),
    leaftable_complete = small
  )
}

encode <- function(v) {
  if (is.null(v)) return(list(kind = "null"))
  if (S7::S7_inherits(v, Calendar)) return(list(kind = "calendar", value = describe(v)))
  if (is.data.frame(v)) {
    # rows carry the column names; a table without rows states them apart
    return(c(list(kind = "table", value = rows(v)),
             if (nrow(v) == 0L) list(columns = vec(names(v)))))
  }
  if (inherits(v, "POSIXct")) return(list(kind = "datetime", value = iso(v)))
  if (is.character(v)) return(list(kind = "character", value = vec(v)))
  if (is.numeric(v) || is.logical(v)) return(list(kind = "numeric", value = I(as.numeric(v))))
  if (is.list(v)) return(list(kind = "list", value = v))
  stop("cannot encode ", class(v)[1])
}

run <- function(expr) {
  w <- character()
  r <- withCallingHandlers(
    tryCatch(list(error = FALSE, value = expr),
             error = function(e) list(error = TRUE, message = conditionMessage(e))),
    warning = function(cnd) {
      w <<- c(w, conditionMessage(cnd))
      invokeRestart("muffleWarning")
    })
  if (!r$error) r$value <- encode(r$value)
  c(r, list(warnings = vec(w)))
}

# A call: function name, positional arguments (calendar specs are marked),
# named arguments. Arguments are encoded so a binding can rebuild them.
enc_arg <- function(a) {
  if (is.list(a) && !is.null(a$name) && identical(names(a)[1], "name")) {
    return(list(calendar = a))
  }
  if (is.data.frame(a)) return(list(table = tab(a)))
  if (inherits(a, "POSIXct")) return(list(datetime = iso(a), tz = attr(a, "tzone")))
  a
}
dec_arg <- function(a) {
  if (is.list(a) && !is.null(a$name) && identical(names(a)[1], "name")) {
    return(build_cal(a))
  }
  a
}
cases <- list()
# `warm`: a list of calls, each `list(fn, ...)`, made before the case with
# the cache of maps emptied first and kept in between.
call <- function(topic, fn, ..., ordered = TRUE, warm = NULL) {
  a <- list(...)
  if (!is.null(warm)) {
    clear_calendar_maps()
    for (w in warm) do.call(get(w[[1]]), lapply(w[-1], dec_arg))
  }
  r <- run(do.call(get(fn), lapply(a, dec_arg)))
  cases[[topic]][[length(cases[[topic]]) + 1L]] <<- c(
    list(fn = fn, args = lapply(a, enc_arg), ordered = ordered),
    if (!is.null(warm)) list(warm = lapply(warm, function(w) {
      list(fn = w[[1]], args = lapply(w[-1], enc_arg))
    })),
    r)
}
utc <- function(...) as.POSIXct(c(...), tz = "UTC")
# wall-clock times of a zone
zoned <- function(tz, ...) as.POSIXct(c(...), tz = tz)

# ---- construction ----------------------------------------------------------- #

for (id in calendar_catalog()$id) call("construct", "calendar", id)
call("construct", "calendar", "y_d365_h24")
call("construct", "calendar", "wd7_h24_min60")
call("construct", "calendar", "m12a_h24", year_start = list(month = 7L, day = 1L))
call("construct", "calendar", "q4", utc_offset_minutes = 330L)
call("construct", "calendar", "zz9")
call("construct", "calendar_build", "s4", "wk2", "hp3", name = "sea_day_hour")
call("construct", "calendar_build", "m12", "q4")
call("construct", "calendar_catalog")
call("construct", "filter_calendar", cal("m12_h24"), "MONTH", c("m01", "m07"))
call("construct", "filter_calendar", cal("d365_h24"), "YDAY",
     sprintf("d%03d", c(15, 105, 196, 288)))
call("construct", "filter_calendar", cal("m12_h24", filter = list("MONTH", "m01")),
     "HOUR", token = c("h00", "h12"))
call("construct", "filter_calendar", cal("m12_h24"), "HOUR", c("m01_h00", "m07_h12"))
call("construct", "filter_calendar", cal("m12_h24"), "HOUR", c("h00", "h12"))
call("construct", "filter_calendar", cal("s4_hp3"), "HOUR", token = "PEAK")
call("construct", "calendar_build", "hp3", "h24")
call("construct", "upgrade_calendar", cal("s4_h24", leave_out = list("SEASON", "WIN")))
call("construct", "filter_calendar", cal("m12"), "MONTH", "m13")
for (tf in c("ANNUAL", "MONTH", "MDAY")) {
  call("construct", "prune_calendar", cal("m12_md365_h24"), tf)
}
call("construct", "prune_calendar", cal("fy04_q4_h24"), "QUARTER")
call("construct", "prune_calendar", cal("s4_hp3"), "SEASON")
call("construct", "prune_calendar",
     cal("s4_h24", leave_out = list("SEASON", "WIN")), "SEASON")
for (id in c("d365_h24", "s4_h24", "s4_hp3", "d365_hp3", "wd7", "wk2", "m12",
             "w52_h168")) {
  call("construct", "calendar_width", cal(id))
}
call("construct", "calendar_width",
     cal("d365_h24", filter = list("YDAY", c("d015", "d196"))))
call("construct", "calendar_source",
     cal("d365_h24", filter = list("YDAY", c("d015", "d196"))), record = TRUE)
call("construct", "calendar_source", cal("m12"), record = TRUE)

# ---- datetimes --------------------------------------------------------------- #

dts <- utc("2020-01-01 00:00:00", "2020-02-28 23:00:00", "2020-02-29 00:30:00",
           "2020-03-01 05:00:00", "2020-12-30 12:00:00", "2020-12-31 23:00:00",
           "2021-01-01 00:00:00", "2021-03-31 23:59:59", "2021-04-01 00:00:00",
           "2021-06-15 17:45:10", "2021-09-30 22:00:00", "2021-12-26 03:00:00",
           "2021-12-31 23:00:00", "2022-01-03 08:00:00", NA)
for (id in c("d365_h24", "d366_h24", "d360_h24", "d364", "m12_md365_h24",
             "m12_md366", "w52_h168", "w53", "w52", "wd7_h24", "wk2_h24", "hp3",
             "s4_hp3", "q4", "m12a_hp3", "fy04_d365_h24", "fy04_q4", "fy04_m12",
             "y_d365_h24")) {
  call("datetime", "datetime_to_timeslice", dts, cal(id))
}
call("datetime", "datetime_to_timeslice", dts, cal("d365"))
call("datetime", "datetime_to_timeslice", dts, cal("d365_h24", utc_offset_minutes = 330L))
call("datetime", "datetime_to_timeslice", dts, cal("m12_h24", utc_offset_minutes = -300L))
call("datetime", "datetime_to_timeslice", dts, cal("d365_h24", filter = list(
  "YDAY", sprintf("d%03d", c(1, 59, 60, 365)))))
call("datetime", "datetime_to_timeslice", dts, cal("d360"), alignment = "repeat_last")
call("datetime", "datetime_to_timeslice", dts, cal("d360"), alignment = "exact")
call("datetime", "datetime_to_timeslice", dts, cal("w52"), alignment = "drop_last")
call("datetime", "datetime_to_timeslice",
     as.POSIXct(c("2021-03-28 01:30:00", "2021-10-31 02:30:00", "2021-07-01 00:00:00"),
                tz = "Europe/Berlin"), cal("d365_h24"))
for (tf in CORE_TIMEFRAMES) {
  call("datetime", "as_timeframe", dts, tf)
  call("datetime", "as_timeframe", dts, tf, format = "token")
}
call("datetime", "as_timeframe", dts, "WDAY", week_start = 1)
call("datetime", "as_timeframe", dts, "MWEEK", week_start = 1)
call("datetime", "as_timeframe", dts, "WDAY", format = "token", week_start = 1)
call("datetime", "as_timeframe", c(0, 5, 23, NA), "HOUR", format = "token")
call("datetime", "as_timeframe", c(1, 3, 12), "MONTH", format = "token",
     calendar = cal("m12a"))
call("datetime", "as_timeframe", dts, "FORTNIGHT")
call("datetime", "as_timeframe", dts, "DAYHOUR")
call("datetime", "datetime_to_timeslice", utc(sprintf("2021-01-15 %02d:00:00", 0:23)),
     cal("s4_hp3"))
call("datetime", "datetime_to_timeslice", dts,
     cal("s4_h24", leave_out = list("SEASON", "WIN")))

# ---- grids and maps -------------------------------------------------------- #

call("grid", "base_calendar", 2020L, by = "day")
call("grid", "base_calendar", c(2020L, 2021L), by = "month")
call("grid", "base_calendar", 2021L, by = "6 hours")
call("grid", "expand_calendar", cal("q4"), 2020L, by = "day")
call("grid", "expand_calendar", cal("fy04_m12"), 2021L, by = "day")
call("grid", "expand_calendar", cal("m12_h24", utc_offset_minutes = 120L), 2021L)
call("grid", "expand_calendar", cal("s4"), c(2020L, 2021L), by = "week")
call("grid", "expand_calendar", cal("hp3"), 2021L)
call("grid", "calendar_map_between",
     cal("s4_h24", leave_out = list("SEASON", "WIN")), cal("q4"), 2021L,
     ordered = FALSE)
call("grid", "calendar_map", cal("s4_hp3"), "HOUR", "SEASON", ordered = FALSE)
call("grid", "calendar_layout", cal("s4_hp3"))
call("grid", "calendar_layout", cal("m12_h24"))
call("grid", "calendar_layout", cal("s4_h24", leave_out = list("SEASON", "WIN")))
pairs <- list(c("m12", "q4"), c("q4", "m12"), c("d365_h24", "m12_h24"),
              c("w52", "m12"), c("w53", "m12"), c("d360", "m12"), c("m12", "d360"),
              c("fy04_q4", "q4"), c("s4", "m12"), c("wd7_h24", "hp3"),
              c("m12_md365", "d365"), c("m12a_h24", "s4_hp3"), c("m12", "m12"))
for (p in pairs) {
  for (y in list(2020L, 2021L)) {
    call("grid", "calendar_map_between", cal(p[1]), cal(p[2]), y, ordered = FALSE)
  }
}
call("grid", "calendar_map_between", cal("m12"), cal("q4"), c(2020L, 2021L),
     by = "day", ordered = FALSE)
call("grid", "calendar_map", cal("m12_h24"), "MONTH", "HOUR", ordered = FALSE)
call("grid", "calendar_map", cal("m12_h24"), "MONTH", "DAYHOUR")
call("grid", "calendar_map", cal("m12_md365_h24"), "MDAY", "MONTH", ordered = FALSE)
call("grid", "calendar_map", cal("m12"), cal("q4"), "MONTH")

# ---- recast ------------------------------------------------------------------- #

ts_of <- function(id) calendar_timeslices(calendar(id))
d_m12 <- data.frame(timeslice = ts_of("m12"), v = 1:12,
                    p = c(5, 5, 5, 6, 6, 6, 7, 7, 7, 8, 8, 8))
d_m12_ids <- rbind(cbind(d_m12, id = "A"), cbind(transform(d_m12, v = v * 2), id = "B"))
d_m12_na <- d_m12; d_m12_na$v[2] <- NA
d_q4 <- data.frame(timeslice = c("Q1", "Q2", "Q3", "Q4"), v = c(90, 91, 92, 92),
                   p = c(1, 2, 3, 4))
d_m12h <- data.frame(timeslice = ts_of("m12_h24"),
                     v = seq_len(288) / 10)
d_hp3 <- data.frame(timeslice = ts_of("s4_hp3"), v = c(11, 4, 9) * 1:12)
d_s4h <- data.frame(timeslice = ts_of("s4_h24"), v = seq_len(96))
left <- cal("s4_h24", leave_out = list("SEASON", "WIN"))
RULES <- c("sum", "mean", "weighted_mean", "copy", "sd")
for (r in RULES) {
  call("recast", "recast_calendar", d_m12, cal("m12"), cal("q4"), 2021L, rule = r,
       values = c("v", "p"))
  call("recast", "recast_calendar", d_m12_ids, cal("m12"), cal("q4"), 2020L, rule = r,
       values = "v")
  call("recast", "recast_calendar", d_q4, cal("q4"), cal("m12"), 2021L, rule = r,
       values = c("v", "p"))
  call("recast", "recast_calendar", d_m12, cal("m12"), cal("d360"), 2021L, rule = r,
       values = "v", na_action = "keep")
  call("recast", "recast_calendar", d_m12h, cal("m12_h24"), "MONTH", 2021L, rule = r)
  call("recast", "recast_calendar", d_m12_na, cal("m12"), cal("s4"), 2021L, rule = r,
       values = "v")
}
for (na in c("drop", "keep", "error")) {
  call("recast", "recast_calendar", d_m12, cal("m12"), cal("d360"), 2020L,
       rule = "sum", values = "v", na_action = na)
  call("recast", "recast_calendar", d_m12, cal("m12"), cal("w52"), 2021L,
       rule = "sum", values = "v", na_action = na)
}
call("recast", "recast_calendar", d_m12[1:5, ], cal("m12"), cal("q4"), 2021L,
     rule = "sum", values = "v")
call("recast", "recast_calendar", rbind(d_m12, data.frame(timeslice = "m13", v = 1,
     p = 1)), cal("m12"), cal("q4"), 2021L, rule = "sum", values = c("v", "p"))
call("recast", "recast_calendar", d_m12, cal("m12"), cal("q4"), 2021L, values = "v")
call("recast", "recast_calendar", d_m12, cal("m12"), cal("m12"), 2021L, rule = "sum",
     values = c("v", "p"))
# value columns and identifiers
d_q4_year <- data.frame(timeslice = c("Q1", "Q2", "Q3", "Q4"), v = c(90, 91, 92, 92),
                        year = 2021)
call("recast", "recast_calendar", d_q4, cal("q4"), cal("m12"), 2021L, rule = "sum")
call("recast", "recast_calendar", d_q4, cal("q4"), cal("m12"), 2021L, rule = "sum",
     ids = "p")
call("recast", "recast_calendar", d_q4, cal("q4"), cal("m12"), 2021L, rule = "sum",
     values = c("v", "p"), ids = "p")
call("recast", "recast_calendar", d_q4, cal("q4"), cal("m12"), 2021L, rule = "sum",
     ids = "nope")
call("recast", "recast_calendar", d_q4_year, cal("q4"), cal("m12"), 2021L,
     rule = "sum")
call("recast", "recast_calendar", d_q4_year, cal("q4"), cal("m12"), 2021L,
     values = c("v", "year"), rule = list(v = "sum"))
call("recast", "recast_to_datetime", d_q4, cal("q4"), year = 2021L, rule = "sum",
     by = "month", ordered = FALSE)
call("recast", "recast_to_datetime", d_q4, cal("q4"), year = 2021L, rule = "sum",
     by = "month", ids = "p", ordered = FALSE)
call("recast", "recast_calendar", d_m12h, cal("m12_h24"), "MONTH", 2021L,
     rule = "share")
call("recast", "recast_calendar", d_m12h, cal("m12_h24"), cal("m12_h24"), 2021L,
     rule = "share")
call("recast", "recast_calendar", d_m12, cal("m12"), cal("q4"), 2021L,
     rule = "logshare", values = "v")
call("recast", "recast_calendar", d_m12, cal("m12"), cal("s4"), 2021L,
     rule = "share", values = "v")
call("recast", "recast_calendar", d_m12, cal("m12"), cal("q4"), 2021L,
     rule = "sum", values = "v", parent = "MONTH")
d_tb <- data.frame(timeslice = c("Q1", "Q2", "Q3", "Q4"), v = c(9, 18, 27, 36),
                   year = 2021)
call("recast", "recast_to_datetime", d_tb, cal("q4"), rule = "sum", by = "day",
     ordered = FALSE)
call("recast", "recast_to_datetime", d_tb[, 1:2], cal("q4"), year = 2020L,
     rule = "mean", by = "month", ordered = FALSE)
call("recast", "recast_to_datetime", d_hp3[1:3, ], cal("s4_hp3"), year = 2021L,
     rule = "sum", by = "month", ordered = FALSE)
for (r in c("sum", "mean", "weighted_mean")) {
  # blocks of hours, on the default (hourly) grid
  call("recast", "recast_calendar", d_hp3, cal("s4_hp3"), cal("q4"), 2021L, rule = r)
  call("recast", "recast_calendar", d_hp3, cal("s4_hp3"), "SEASON", 2021L, rule = r)
  call("recast", "recast_calendar", d_m12h, cal("m12_h24"), cal("s4_hp3"), 2021L,
       rule = r)
  # timeslices left out: with values given for them, and without
  call("recast", "recast_calendar", d_s4h, left, cal("q4"), 2021L, rule = r,
       na_action = "keep")
  call("recast", "recast_calendar", d_s4h[1:24, ], left, "ANNUAL", 2021L, rule = r)
}
dt_rows <- data.frame(datetime = base_calendar(2021L, by = "day")$datetime[1:120],
                      v = 1:120, weight = rep(c(1, 2), 60))
call("recast", "recast_from_datetime", dt_rows, cal("m12"), rule = "sum")
call("recast", "recast_from_datetime", dt_rows, cal("m12"), rule = "weighted_mean")
call("recast", "recast_from_datetime", dt_rows, cal("q4"), year = 2021L, rule = "sd")
call("recast", "recast_from_datetime", dt_rows, cal("d360", filter = list(
  "YDAY", sprintf("d%03d", 1:60))), year = 2021L, rule = "sum")
call("recast", "recast_from_datetime", dt_rows, cal("d360", filter = list(
  "YDAY", sprintf("d%03d", 1:60))), year = 2021L, rule = "sum", na_action = "keep")
hr_rows <- data.frame(datetime = base_calendar(2021L, by = "hour")$datetime[1:240],
                      v = 1:240)
call("recast", "recast_from_datetime", hr_rows, cal("s4_hp3"), year = 2021L,
     rule = "sum")
call("recast", "recast_from_datetime", hr_rows, cal("m12_h24"), year = 2021L,
     rule = "mean")

# ---- navigation, join, conversions ------------------------------------------- #

m <- cal("m12_h24")
call("navigate", "calendar_children", m, "MONTH", "m02")
call("navigate", "calendar_parents", m, "HOUR", "m02_h05")
call("navigate", "calendar_parents", m, "HOUR", token = "h05")
call("navigate", "calendar_parents", m, "HOUR", "h05")
call("navigate", "calendar_descendants", cal("m12_md365_h24"), "MONTH", "m02")
call("navigate", "calendar_ancestors", cal("m12_md365_h24"), "HOUR", token = "h05")
call("navigate", "calendar_children", m, "HOUR", token = "h05")
call("navigate", "calendar_next", cal("s4_hp3"), within = "SEASON")
call("navigate", "calendar_next", cal("q4_h24"), "QUARTER")
call("navigate", "calendar_children", m, "MONTH", "m99")
call("navigate", "calendar_family", cal("m12_md365"), ordered = TRUE)
call("navigate", "calendar_ancestry", cal("q4_h24"), ordered = FALSE)
call("navigate", "calendar_share", cal("m12_md365"), "MONTH")
call("navigate", "calendar_share", cal("m12_md365"), "MDAY", within = "MONTH")
call("navigate", "calendar_timeslices", m, "MONTH")
call("navigate", "calendar_timeslices", m, "HOUR")
call("navigate", "calendar_timeslices", cal("s4_hp3"))
call("navigate", "calendar_share", cal("s4_hp3"), "HOUR", within = "SEASON")
call("navigate", "calendar_share", left, "SEASON")
call("navigate", "calendar_coverage", cal("m12", filter = list("MONTH", c("m01", "m02"))))
call("navigate", "calendar_coverage", cal("m12"))
call("navigate", "calendar_coverage", left)
call("navigate", "calendar_coverage", left, weight = "total")
call("navigate", "calendar_coverage",
     cal("s4_hp3", filter = list("SEASON", "WIN")), weight = "share")
call("navigate", "join_calendar", d_hp3, cal("s4_hp3"), timeframes = TRUE,
     meta = TRUE, tokens = TRUE, as_factor = FALSE)
call("navigate", "join_calendar", d_s4h[c(1, 30), ], left, meta = TRUE)
call("navigate", "join_calendar", d_m12, cal("m12"), timeframes = TRUE, meta = TRUE,
     as_factor = FALSE)
call("navigate", "join_calendar", d_m12[c(3, 1, 2), ], cal("m12"))
call("navigate", "join_calendar", rbind(d_m12, data.frame(timeslice = "zz", v = 0,
     p = 0)), cal("m12"))
call("navigate", "join_calendar", data.frame(datetime = dts[!is.na(dts)], v = 1),
     cal("q4_h24"), timeframes = "QUARTER", as_factor = FALSE)
for (tf in c("HOUR", "YDAY", "MONTH", "QUARTER", "SEASON", "WEEK", "MDAY")) {
  call("convert", "as_timeframe", c("d001_h05", "d059_h23", "d365_h00", NA), tf,
       calendar = cal("d365_h24"))
  call("convert", "as_timeframe", c("d001_h05", "d365_h00"), tf, format = "token",
       calendar = cal("d365_h24"))
}
call("convert", "as_timeframe", c("d001_h05", "d365_h00"), "WDAY", calendar = cal("d365_h24"),
     year = 2021L)
call("convert", "as_timeframe", c("d001_h05", "d365_h00"), "WDAY",
     calendar = cal("d365_h24"))
call("convert", "as_timeframe", c("m01_h05", "m12_h23"), "HOUR", calendar = cal("m12_h24"))
call("convert", "as_timeframe", c("Q1", "Q3"), "MONTH", calendar = cal("q4"))
call("convert", "tsl2hour", c("d001_h05", "d200_h23"), cal("d365_h24"))
call("convert", "tsl2yday", c("d001_h05", "d200_h23"), "d365_h24")
call("convert", "tsl2month", c("d032_h00", "d365_h23"), cal("d365_h24"))
call("convert", "hour2HOUR", c(0, 13, 23))
call("convert", "hour2HOUR", c(0, 6, 16, 17, 20, 21, 23, NA), cal("s4_hp3"))
call("convert", "tsl2hour", c("WIN_DAY", "SUM_NIGHT"), cal("s4_hp3"))
call("convert", "tsl2hour", c("WIN_h07", "SUM_h21"), cal("s4_h24"))
call("convert", "tsl2month", c("d015_DAY", "d015_PEAK", "d196_NIGHT"), cal("d365_hp3"))
call("convert", "as_timeframe", c("WIN_DAY", "WIN_PEAK"), "SEASON", format = "token",
     calendar = cal("s4_hp3"))
call("convert", "yday2YDAY", c(1, 59, 366), calendar = cal("d365"))
call("convert", "tsl2dtm", c("m03", "m12", "zz"), cal("m12"), 2021L)
call("convert", "tsl2dtm", c("Q1", "Q4"), cal("fy04_q4"), 2021L)
call("convert", "tsl2dtm", c("d015_h03", "d105_h00"), cal("d365_h24", filter = list(
  "YDAY", sprintf("d%03d", c(15, 105)))), 2021L)
call("convert", "dtm2tsl", dts, "m12_h24")

# ---- time zones other than UTC ------------------------------------------------ #
# Appended to their topics, so the cases above keep their positions.
# Day-of-year calendars follow the local date: the leap day, the first and
# the last hour of the year and the fiscal anchor, in zones east and west of
# UTC and in a half-hour zone.

DOY <- c("d365", "d365_h24", "d365_hp3", "fy04_d365", "fy04_d365_h24")
ZONES <- c("Europe/Berlin", "America/New_York", "Asia/Kolkata")
wall <- c("2020-01-01 00:00:00", "2020-02-28 23:30:00", "2020-02-29 00:00:00",
          "2020-02-29 23:00:00", "2020-03-01 00:00:00", "2020-03-31 23:00:00",
          "2020-04-01 00:00:00", "2020-12-31 23:00:00", "2021-01-01 00:00:00",
          "2021-03-31 23:59:59", "2021-04-01 00:00:00", "2021-12-31 23:00:00",
          NA)
for (tz in ZONES) {
  for (id in c(DOY, "m12_md365_h24", "fy04_q4")) {
    call("datetime", "datetime_to_timeslice", zoned(tz, wall), cal(id))
  }
  call("datetime", "as_timeframe", zoned(tz, wall), "YDAY")
}
call("datetime", "datetime_to_timeslice", zoned("Pacific/Auckland", wall),
     cal("d365_h24"))

# a step of three hours meets the hours whose UTC date is not the local one
# in every zone
for (tz in ZONES) {
  call("grid", "expand_calendar", cal("d365"), 2020L, tz = tz)
  call("grid", "expand_calendar", cal("fy04_d365"), 2019L, tz = tz)
}
call("grid", "expand_calendar", cal("d365_h24"), 2020L, by = "3 hours",
     tz = "Europe/Berlin")
call("grid", "expand_calendar", cal("d365_h24"), 2020L, by = "3 hours",
     tz = "America/New_York")
call("grid", "expand_calendar", cal("d365_h24"), 2021L, by = "3 hours",
     tz = "Asia/Kolkata")
call("grid", "expand_calendar", cal("d365_hp3"), 2020L, by = "3 hours",
     tz = "America/New_York")
call("grid", "expand_calendar", cal("fy04_d365_h24"), 2019L, by = "3 hours",
     tz = "Europe/Berlin")
call("grid", "expand_calendar", cal("fy04_d365_h24"), 2020L, by = "3 hours",
     tz = "Asia/Kolkata")
call("grid", "expand_calendar", cal("m12_md365_h24"), 2020L, by = "3 hours",
     tz = "America/New_York")
call("grid", "expand_calendar", cal("wd7_h24"), 2021L, by = "6 hours",
     tz = "Europe/Berlin")
call("grid", "expand_calendar", cal("fy04_q4"), 2020L, tz = "Asia/Kolkata")
call("grid", "calendar_map_between", cal("d365"), cal("m12"), 2020L,
     tz = "Europe/Berlin", ordered = FALSE)
call("grid", "calendar_map_between", cal("fy04_d365"), cal("q4"), 2019L,
     tz = "America/New_York", ordered = FALSE)
# calendars of one name: each has its own map, whatever was mapped before
call("grid", "calendar_map_between", cal("d365", utc_offset_minutes = 600L),
     cal("m12"), 2021L, ordered = FALSE,
     warm = list(list("calendar_map_between", cal("d365"), cal("m12"), 2021L)))
call("grid", "calendar_map_between",
     cal("d365", year_start = list(month = 4L, day = 1L)), cal("m12"), 2021L,
     ordered = FALSE,
     warm = list(list("calendar_map_between", cal("d365"), cal("m12"), 2021L)))
call("grid", "calendar_map_between", cal("m12"),
     cal("d365", year_start = list(month = 4L, day = 1L)), 2021L,
     ordered = FALSE,
     warm = list(list("calendar_map_between", cal("m12"), cal("d365"), 2021L)))
# the order of the rows: year, source label, target label, by codepoint
call("grid", "calendar_map_between", cal("s4"), cal("fy04_q4"),
     c(2020L, 2021L))
call("grid", "calendar_map_between", cal("m12"), cal("d360"), 2021L)

leap_rows <- data.frame(
  datetime = seq(zoned("Europe/Berlin", "2020-02-28 00:00:00"), by = "hour",
                 length.out = 96), v = 1:96)
call("recast", "recast_from_datetime", leap_rows, cal("d365"), year = 2020L,
     rule = "sum", by = "hour", tz = "Europe/Berlin")
call("recast", "recast_from_datetime", leap_rows, cal("d365"), rule = "sum",
     by = "hour", tz = "Europe/Berlin", na_action = "keep")
call("recast", "recast_from_datetime", leap_rows, cal("d365_h24"),
     year = 2020L, rule = "mean", tz = "Europe/Berlin")
fiscal_rows <- data.frame(
  datetime = seq(zoned("America/New_York", "2021-03-31 00:00:00"),
                 by = "hour", length.out = 48), v = 1:48)
call("recast", "recast_from_datetime", fiscal_rows, cal("fy04_d365"),
     rule = "sum", by = "hour", tz = "America/New_York")
d_days <- data.frame(timeslice = sprintf("d%03d", c(1, 59, 60, 365)),
                     v = c(24, 48, 72, 96))
call("recast", "recast_to_datetime", d_days, cal("d365"), year = 2020L,
     rule = "sum", by = "6 hours", tz = "Asia/Kolkata", ordered = FALSE)

# tables without a datetime: zero rows, and missing datetimes
no_rows <- data.frame(datetime = utc(character(0)), v = numeric(0),
                      id = character(0))
some_na <- data.frame(datetime = utc("2021-03-05 00:00:00", NA), v = c(1, 2))
call("recast", "recast_from_datetime", no_rows, cal("m12"), rule = "sum")
call("recast", "recast_from_datetime", no_rows, cal("m12"), year = 2021L,
     rule = "sum")
call("recast", "recast_from_datetime", some_na, cal("m12"), rule = "sum")
call("recast", "recast_from_datetime", some_na[2, ], cal("m12"), rule = "sum",
     na_action = "keep")

call("navigate", "join_calendar", no_rows, cal("m12"))
call("navigate", "join_calendar", no_rows, cal("m12"), timeframes = TRUE,
     tokens = TRUE, meta = TRUE, as_factor = FALSE)
call("navigate", "join_calendar", some_na, cal("m12"))
# the join is by instant, so the datetimes are points of the grid: full
# hours, and local midnights for a calendar of days
on_hour <- wall[!is.na(wall) & grepl(":00:00$", wall)]
call("navigate", "join_calendar",
     data.frame(datetime = zoned("Europe/Berlin", on_hour), v = 1),
     cal("d365_h24"), timeframes = "YDAY", tokens = TRUE, meta = TRUE,
     as_factor = FALSE, tz = "Europe/Berlin")
call("navigate", "join_calendar",
     data.frame(datetime = zoned("Asia/Kolkata",
                                 on_hour[grepl(" 00:00:00$", on_hour)]), v = 1),
     cal("fy04_d365"), tz = "Asia/Kolkata")
# messages name the argument that was passed
for (fn in c("calendar_children", "calendar_descendants")) {
  call("navigate", fn, m, "MONTH", "m02", target = "XX")
}
for (fn in c("calendar_parents", "calendar_ancestors")) {
  call("navigate", fn, m, "HOUR", "m02_h05", target = "XX")
}
call("navigate", "join_calendar", data.frame(timeslice = c("m01", "zz"), w = 1),
     cal("m12"))
call("recast", "recast_to_datetime", data.frame(timeslice = c("Q1", "zz"),
     v = c(9, 1)), cal("q4"), year = 2021L, rule = "sum", by = "month",
     ordered = FALSE)
call("recast", "recast_calendar", data.frame(timeslice = c("Q1", "Q2"),
     v = c("a", "b")), cal("q4"), cal("m12"), 2021L, rule = "sum")
call("recast", "recast_calendar", d_q4, cal("q4"), cal("m12"), 2021L,
     rule = "sum", values = "w")

call("convert", "tsl2dtm", c("d001_h00", "d059_h23", "d060_h00", "d365_h23"),
     cal("d365_h24"), 2020L, tz = "Europe/Berlin")
call("convert", "tsl2dtm", c("d001_h00", "d365_h23"), cal("d365_h24"), 2021L,
     tz = "America/New_York")
call("convert", "tsl2dtm", c("d001", "d335", "d365"), cal("fy04_d365"), 2019L,
     tz = "Asia/Kolkata")
call("convert", "dtm2tsl", zoned("America/New_York", wall), "d365_h24")

for (topic in names(cases)) {
  jsonlite::write_json(
    list(generated_by = paste("timescales", packageVersion("timescales"), "+",
                              "nestedscales", packageVersion("nestedscales")),
         cases = cases[[topic]]),
    file.path(out_dir, paste0(topic, ".json")),
    auto_unbox = TRUE, digits = NA, null = "null", na = "null", pretty = FALSE)
  cat("wrote", file.path(out_dir, paste0(topic, ".json")), length(cases[[topic]]),
      "cases\n")
}
