# Cross-language round trips of calendar definitions, driven by
# tests/test_definition_roundtrip.py.
#
#   Rscript roundtrip.R <repo root> write <dir>
#       R writes one definition per case into <dir>
#   Rscript roundtrip.R <repo root> check <dir> <reference dir>
#       R reads the definitions Python wrote into <dir> and compares each
#       with the definition of the same name R wrote into <reference dir>
#
# `check` prints one line per case: "OK <name>" or "FAIL <name>: <reason>".

args <- commandArgs(trailingOnly = TRUE)
suppressMessages(pkgload::load_all(args[[1]], quiet = TRUE, export_all = FALSE))
mode <- args[[2]]
dir <- args[[3]]

left_out <- function(id, timeframe, keep) {
  cal <- calendar(id)
  lt <- calendar_leaftable(cal)
  lt$weight[!lt[[timeframe]] %in% keep] <- 0
  Calendar(leaftable = lt, timeframes = S7::prop(cal, "timeframes"),
           members = S7::prop(cal, "members"), meta = S7::prop(cal, "meta"))
}

# a hand-built calendar: the catalog does not reproduce it, so a subset of
# it holds the calendar in its record
custom <- function() {
  calendar_from_leaftable(
    data.frame(PART = c("a", "a", "b", "b"),
               STEP = c("a_1", "a_2", "b_1", "b_2"),
               share = c(0.1, 0.2, 0.3, 0.4)),
    timeframes = c("PART", "STEP"), name = "custom")
}

cases <- function() {
  list(
    averaged = calendar("s4_h24"),
    blocks = calendar("s4_hp3"),
    sample = filter_calendar(calendar("d365_h24"), "YDAY", c("d015", "d196")),
    left_out = left_out("s4_h24", "SEASON", "WIN"),
    fiscal = calendar("fy04_q4_h24"),
    sample_custom = filter_calendar(custom(), "PART", "a")
  )
}

same_table <- function(a, b) {
  identical(names(a), names(b)) &&
    isTRUE(all.equal(as.data.frame(a), as.data.frame(b),
                     check.attributes = FALSE, tolerance = 1e-12))
}

same_definition <- function(got, orig) {
  m1 <- S7::prop(got, "meta")
  m0 <- S7::prop(orig, "meta")
  checks <- c(
    class = identical(class(got), class(orig)),
    timeframes = identical(calendar_timeframes(got), calendar_timeframes(orig)),
    leaf = identical(S7::prop(got, "leaf"), S7::prop(orig, "leaf")),
    members = identical(S7::prop(got, "members"), S7::prop(orig, "members")),
    leaftable = same_table(calendar_leaftable(got), calendar_leaftable(orig)),
    meta = isTRUE(all.equal(m1, m0, tolerance = 1e-12)),
    meta_names = identical(names(m1), names(m0)),
    id = identical(calendar_id(got), calendar_id(orig)),
    source = identical(calendar_source(got, record = TRUE),
                       calendar_source(orig, record = TRUE)),
    coverage = isTRUE(all.equal(calendar_coverage(got),
                                calendar_coverage(orig))),
    attributes = same_table(nestedscales::scale_attributes(got),
                            nestedscales::scale_attributes(orig)),
    labels = same_table(nestedscales::scale_labels(got),
                        nestedscales::scale_labels(orig))
  )
  names(checks)[!checks]
}

if (mode == "write") {
  cs <- cases()
  for (nm in names(cs)) {
    nestedscales::write_scale(cs[[nm]], file.path(dir, paste0(nm, ".json")),
                              overwrite = TRUE)
  }
} else {
  ref <- args[[4]]
  built <- cases()
  for (f in sort(list.files(dir))) {
    nm <- sub("\\.json$", "", f)
    bad <- tryCatch({
      got <- nestedscales::read_scale(file.path(dir, f))
      out <- same_definition(got, nestedscales::read_scale(file.path(ref, f)))
      if (!identical(calendar_id(got), calendar_id(built[[nm]]))) {
        out <- c(out, "id_built")
      }
      if (!same_table(calendar_leaftable(got),
                      calendar_leaftable(built[[nm]]))) {
        out <- c(out, "leaftable_built")
      }
      out
    }, error = function(e) conditionMessage(e))
    cat(if (length(bad)) sprintf("FAIL %s: %s\n", nm,
                                 paste(bad, collapse = ", "))
        else sprintf("OK %s\n", nm))
  }
}
