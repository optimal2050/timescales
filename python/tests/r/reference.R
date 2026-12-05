# Results of the R package for tests/test_r_reference.py, which compares
# them with what this binding returns for the same calls.
#
#   Rscript reference.R <repo root> <output file>
#
# Writes one JSON object: a named list of results, each a value, a table
# (a list of columns) or `list(warnings = , value = )`.

args <- commandArgs(trailingOnly = TRUE)
suppressMessages(pkgload::load_all(args[[1]], quiet = TRUE, export_all = FALSE))

iso <- function(x) format(x, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
with_warnings <- function(expr) {
  seen <- character(0)
  value <- withCallingHandlers(expr, warning = function(w) {
    seen <<- c(seen, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  list(warnings = as.list(seen), value = value)
}
message_of <- function(expr) {
  tryCatch({
    expr
    NA_character_
  }, error = function(e) conditionMessage(e))
}
columns <- function(d) lapply(as.list(d), function(z) {
  if (inherits(z, "POSIXct")) iso(z) else if (is.factor(z)) as.character(z) else z
})

m12 <- calendar("m12")
hourly <- calendar("d365_h24")
none <- as.POSIXct(character(0), tz = "UTC")
empty <- data.frame(datetime = none, v = numeric(0), id = character(0),
                    stringsAsFactors = FALSE)
missing <- data.frame(datetime = as.POSIXct(c(NA, NA), tz = "UTC"),
                      v = c(1, 2), stringsAsFactors = FALSE)
keyed <- data.frame(m12 = c("m01", "zz"), v = c(1, 2), stringsAsFactors = FALSE)
labelled <- data.frame(timeslice = c("m02_h05", "m01_h00"), v = c(1, 2),
                       stringsAsFactors = FALSE)

out <- list(
  dstday_2021 = iso(base_calendar(2021, by = "DSTday",
                                  tz = "Europe/Berlin")$datetime),
  dstday_2020_two = iso(base_calendar(2020, by = "2 DSTdays",
                                      tz = "Europe/Berlin")$datetime),
  dstday_new_york = iso(base_calendar(2021, by = "DSTday",
                                      tz = "America/New_York")$datetime),
  join_columns = names(join_calendar(labelled, calendar("m12_h24"),
                                     timeframes = TRUE, tokens = TRUE,
                                     meta = TRUE)),
  join_columns_keyed = names(suppressWarnings(
    join_calendar(keyed, m12, timeframes = TRUE, meta = TRUE))),
  join_keyed = with_warnings(columns(join_calendar(keyed, m12))),
  join_keyed_unknown = message_of(join_calendar(
    data.frame(m12 = c("yy", "zz"), stringsAsFactors = FALSE), m12)),
  join_empty = names(join_calendar(empty, m12, timeframes = TRUE,
                                   meta = TRUE)),
  join_missing = with_warnings(columns(join_calendar(missing, m12))),
  from_datetime_empty = names(recast_from_datetime(empty, m12, rule = "sum")),
  from_datetime_missing = with_warnings(columns(
    recast_from_datetime(missing, m12, rule = "sum"))),
  map_order = columns(calendar_map_between(calendar("s4"), calendar("fy04_q4"),
                                           2020:2021)),
  map_order_uncovered = columns(calendar_map_between(
    calendar("d366"), calendar("d360"), 2020)),
  empty_lengths = list(
    datetime_to_timeslice = length(datetime_to_timeslice(none, hourly)),
    dtm2tsl = length(dtm2tsl(none, hourly)),
    tsl2hour = length(tsl2hour(character(0), hourly)),
    tsl2yday = length(tsl2yday(character(0), hourly)),
    tsl2month = length(tsl2month(character(0), hourly)),
    tsl2dtm = length(tsl2dtm(character(0), hourly, 2021)),
    hour2HOUR = length(hour2HOUR(numeric(0))),
    yday2YDAY = length(yday2YDAY(numeric(0)))),
  year_real = unique(expand_calendar(m12, 2021.7)$year),
  year_string = unique(expand_calendar(m12, "2021")$year),
  year_several = unique(expand_calendar(m12, c("2020", "2021"))$year),
  year_base = unique(base_calendar("2021", by = "day")$year),
  year_tsl2dtm = iso(tsl2dtm(c("m01", "m02"), m12, "2021")),
  year_recast = columns(recast_calendar(
    data.frame(timeslice = calendar_timeslices(m12), v = 1,
               stringsAsFactors = FALSE),
    m12, calendar("q4"), "2021", rule = "sum")),
  year_text = message_of(expand_calendar(m12, NULL)),
  token_message = message_of(
    register_calendar_token("zz1", "MONTH", function() 1))
)
writeLines(jsonlite::toJSON(out, auto_unbox = FALSE, na = "null", digits = NA,
                            null = "null"), args[[2]])
