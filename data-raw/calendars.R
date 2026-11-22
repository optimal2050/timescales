# Builds data/calendars.rda: every calendar in the catalog, pre-constructed.
#
# Run from the package root:
#   Rscript data-raw/calendars.R
#
# The objects are exactly what `calendar(id)` returns — lean S7 Calendars
# with no caches — so the dataset is a convenience, not a separate source
# of truth. Rebuild whenever the catalog or the token definitions change.
#
# A Calendar embeds the class it was built with. Run with the package
# installed and attached (`library(timescales)` before sourcing this file),
# the objects carry no source references; `load_all()` keeps them, and with
# them the paths of the source files.

if (!isNamespaceLoaded("timescales")) devtools::load_all(".", quiet = TRUE)
library(timescales)

ids <- calendar_catalog()$id
calendars <- stats::setNames(lapply(ids, calendar), ids)

stopifnot(
  length(calendars) == nrow(calendar_catalog()),
  vapply(calendars, function(x) S7::S7_inherits(x, Calendar), logical(1)),
  # each timeframe column holds members; the finest one is the leaf column
  vapply(calendars, function(x) {
    tfs <- calendar_timeframes(x)
    identical(S7::prop(x, "leaf"), tfs[length(tfs)]) &&
      !"timeslice" %in% names(calendar_leaftable(x))
  }, logical(1))
)

if (!dir.exists("data")) dir.create("data")
save(calendars, file = "data/calendars.rda", compress = "xz", version = 2)
cat("Wrote data/calendars.rda:",
    round(file.size("data/calendars.rda") / 1024), "KB,",
    length(calendars), "calendars\n")
