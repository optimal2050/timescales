# =========================================================================== #
# Canonical test fixtures, shared by every test file.
#
# The .month_cal()/.quarter_cal()/.month_hour_cal() trio moved here from the
# head of test-recast.R (2026-08 testing system) so join/backend/property
# files stop re-deriving catalog calendars. Names kept, so existing call
# sites are untouched.
# =========================================================================== #

.month_cal <- function() {
  days <- c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
  calendar_from_leaftable(
    data.frame(MONTH = sprintf("m%02d", 1:12), share = days / 365),
    timeframes = "MONTH", name = "m12"
  )
}

.quarter_cal <- function() {
  q_days <- c(90, 91, 92, 92)  # non-leap
  calendar_from_leaftable(
    data.frame(QUARTER = sprintf("Q%d", 1:4), share = q_days / 365),
    timeframes = "QUARTER", name = "q4"
  )
}

.month_hour_cal <- function() {
  days <- c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31)
  names(days) <- sprintf("m%02d", 1:12)
  df <- expand.grid(
    MONTH = sprintf("m%02d", 1:12),
    HOUR  = sprintf("h%02d", 0:23),
    KEEP.OUT.ATTRS = FALSE,
    stringsAsFactors = FALSE
  )
  # an hour of an average day: one hour, repeated on the days of the month
  df$share  <- 1 / 8760
  df$weight <- unname(days[df$MONTH])
  calendar_from_leaftable(df, timeframes = c("MONTH", "HOUR"),
                          name = "m12_h24")
}

# A fiscal calendar (April-anchored) straight from the catalog.
.fiscal_cal <- function() calendar("fy04_m12")

# A standard keyed value table on `cal`'s timeslices: `values` named numeric
# columns are recycled over the slices; optional `ids` replicates the block
# per id (panel shape). Totals are then known:
# sum(col) = sum(values[[col]]) * length(ids %||% 1).
fx_tbl <- function(cal, values = list(energy = NULL), ids = NULL) {
  sl <- calendar_timeslices(cal)
  base <- data.frame(timeslice = sl, stringsAsFactors = FALSE)
  for (nm in names(values)) {
    v <- values[[nm]]
    base[[nm]] <- if (is.null(v)) as.numeric(seq_along(sl)) else
      rep_len(as.numeric(v), length(sl))
  }
  if (is.null(ids)) return(base)
  out <- do.call(rbind, lapply(ids, function(id) {
    b <- base
    b$id <- id
    b
  }))
  rownames(out) <- NULL
  out
}

# The hand-built form of a calendar's leaftable: one bare token label per
# timeframe and row, plus `timeslice`, `share`, `width`, `weight`. This is
# the table
# `calendar_from_leaftable()` composes nested members from.
fx_bare_leaftable <- function(cal) {
  tfs <- calendar_timeframes(cal)
  out <- calendar_leaftable(cal)
  ids <- calendar_timeslices(cal)
  for (tf in tfs) out[[tf]] <- .token_labels(cal, tf)
  out$timeslice <- ids
  out[, c(tfs, "timeslice", "share", "width", "weight"), drop = FALSE]
}

# A calendar saved under the earlier layout (bare columns + `timeslice`).
fx_old_form <- function(name) {
  readRDS(test_path("fixtures", paste0("old-form-", name, ".rds")))
}

# A calendar saved in the nested layout while every hourly timeframe was named
# `HOUR` and a subset recorded no source: `s4_h24` from the shipped dataset,
# `m12_h24-subset` (two months of m12_h24) and `d365_h24-subset` (days 15 and
# 196 of d365_h24).
# Calendars saved while the hours of an average day were the timeframe
# `DAYHOUR`, `share` was the part of the year a timeslice stands for,
# `weight` that part in hours and `width` its length in timeframe units: a
# list of `s4_h24`, `s4_hp3`, `wk2`, `wd7`, `m12` and `d365_hp3` from the
# shipped dataset of that time.
fx_dayhour_form <- function(name) {
  readRDS(test_path("fixtures", "dayhour-form.rds"))[[name]]
}

fx_hour_form <- function(name) {
  readRDS(test_path("fixtures", paste0("hour-form-", name, ".rds")))
}
