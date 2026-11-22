# =========================================================================== #
# The source of a subset: `meta$sampled_from` records the calendar it was
# taken from by name and identity, and holds the calendar itself only when
# the catalog does not reproduce it. A subset is classed "sampled".
# =========================================================================== #

# @covers calendar_source filter_calendar depth=U

.days12 <- sprintf("d%03d", c(15, 46, 74, 105, 135, 166, 196, 227, 258, 288,
                              319, 349))

# The same calendar without the record of its source.
.without_source <- function(x) {
  m <- S7::prop(x, "meta")
  m$sampled_from <- NULL
  Calendar(leaftable = S7::prop(x, "leaftable"),
           timeframes = S7::prop(x, "timeframes"),
           members = S7::prop(x, "members"), meta = m)
}

# A year of dated hours that is not a catalog calendar.
.own_year <- function() {
  calendar_from_leaftable(fx_bare_leaftable(calendar("d365_h24")),
                          c("YDAY", "HOUR"), name = "own_year")
}

test_that("a subset of a catalog calendar records its name and identity", {
  cal <- calendar("d365_h24")
  sub <- filter_calendar(cal, "YDAY", .days12)
  rec <- S7::prop(sub, "meta")$sampled_from
  expect_identical(rec, list(name = "d365_h24", id = calendar_id(cal)))
  expect_identical(calendar_source(sub, record = TRUE), rec)
  expect_null(S7::prop(sub, "meta")$source)
  expect_identical(S7::prop(sub, "meta")$parent_name, "d365_h24")
  # the source is rebuilt from the catalog
  src <- calendar_source(sub)
  expect_true(S7::S7_inherits(src, Calendar))
  expect_identical(calendar_leaftable(src), calendar_leaftable(cal))
  expect_identical(S7::prop(src, "meta"), S7::prop(cal, "meta"))
  expect_identical(calendar_id(src), calendar_id(cal))
  # no object is stored: the subset is about as large as its own table
  expect_lt(as.numeric(object.size(sub)), 70000)
  expect_lt(as.numeric(object.size(sub)) -
              as.numeric(object.size(.without_source(sub))), 1000)
  # `[`, a selection by token label and the shipped object record the same
  expect_identical(calendar_source(cal["YDAY", .days12], record = TRUE), rec)
  expect_identical(
    calendar_source(filter_calendar(cal, "HOUR", token = "h00"),
                    record = TRUE), rec)
  expect_identical(
    calendar_source(filter_calendar(calendars$d365_h24, "YDAY", .days12),
                    record = TRUE), rec)
  # a description does not change what a calendar computes
  described <- calendar("d365_h24", desc = "all hours")
  expect_identical(
    S7::prop(filter_calendar(described, "YDAY", "d015"), "meta")$sampled_from,
    rec)
  # a calendar that is not a subset has none, and neither has a no-op filter
  expect_null(calendar_source(cal))
  expect_null(calendar_source(cal, record = TRUE))
  expect_null(calendar_source(filter_calendar(cal, "YDAY",
                                              calendar_timeslices(cal,
                                                                  "YDAY"))))
  expect_error(calendar_source("d365_h24"), "Calendar")
})

test_that("a source the catalog does not reproduce is stored as an object", {
  # a hand-built calendar
  own <- .own_year()
  sub <- filter_calendar(own, "YDAY", c("d015", "d105"))
  rec <- S7::prop(sub, "meta")$sampled_from
  expect_named(rec, c("name", "id", "calendar"))
  expect_identical(rec$name, "own_year")
  expect_identical(rec$id, calendar_id(own))
  expect_identical(rec$calendar, own)
  expect_identical(calendar_source(sub), own)
  expect_identical(calendar_source(sub, record = TRUE),
                   list(name = "own_year", id = calendar_id(own)))
  # a hand-built calendar under a catalog name
  fake <- calendar_from_leaftable(fx_bare_leaftable(calendar("m12")),
                                  "MONTH", name = "m12")
  expect_identical(calendar_source(fake["MONTH", "m01"]), fake)
  # catalog designs built with a non-default option
  for (x in list(calendar("d365_h24", utc_offset_minutes = 330L),
                 calendar("m12", year_start = list(month = 7L, day = 1L)),
                 calendar("d365", year_fraction = 0.5),
                 calendar_build("m12", name = "m12", region = "IN"))) {
    tf <- calendar_timeframes(x)[1]
    s <- filter_calendar(x, tf, calendar_timeslices(x, tf)[1:2])
    r <- S7::prop(s, "meta")$sampled_from
    expect_identical(r$calendar, x)
    expect_identical(calendar_source(s), x)
    expect_identical(r$id, calendar_id(x))
  }
})

test_that("a subset of a subset keeps the first record", {
  cal <- calendar("d365_h24")
  sub <- filter_calendar(cal, "YDAY", .days12)
  one <- filter_calendar(sub, "YDAY", c("d015", "d196"))
  rec <- list(name = "d365_h24", id = calendar_id(cal))
  expect_identical(S7::prop(one, "meta")$sampled_from, rec)
  expect_identical(calendar_leaftable(calendar_source(one)),
                   calendar_leaftable(cal))
  expect_null(calendar_source(calendar_source(one)))
  expect_identical(S7::prop(one, "meta")$parent_name, "d365_h24")
  h <- one["HOUR", "d015_h00"]
  expect_identical(S7::prop(h, "meta")$sampled_from, rec)
  # the same subset taken directly is the same calendar
  direct <- filter_calendar(cal, "YDAY", c("d015", "d196"))
  expect_identical(one, direct)
  # a stored object is passed on as well
  own <- .own_year()
  two <- filter_calendar(filter_calendar(own, "YDAY", .days12), "YDAY",
                         "d015")
  expect_identical(calendar_source(two), own)
  expect_identical(S7::prop(two, "meta")$sampled_from$calendar, own)
})

test_that("a record the catalog cannot rebuild gives NULL and one message", {
  sub <- filter_calendar(calendar("d365_h24"), "YDAY", c("d015", "d196"))
  with_record <- function(rec) {
    m <- S7::prop(sub, "meta")
    m$sampled_from <- rec
    Calendar(leaftable = S7::prop(sub, "leaftable"),
             timeframes = S7::prop(sub, "timeframes"),
             members = S7::prop(sub, "members"), meta = m)
  }
  # the catalog has no calendar of that name
  gone <- with_record(list(name = "no_such", id = "no_such@12345678"))
  expect_message(src <- calendar_source(gone), "no_such.*no_such@12345678")
  expect_null(src)
  expect_identical(calendar_source(gone, record = TRUE),
                   list(name = "no_such", id = "no_such@12345678"))
  # the catalog calendar of that name is another calendar
  other <- with_record(list(name = "d365_h24", id = "d365_h24@00000000"))
  msg <- testthat::capture_messages(src <- calendar_source(other))
  expect_length(msg, 1L)
  expect_match(msg, "d365_h24@00000000", fixed = TRUE)
  expect_null(src)
  # the record alone needs no catalog, and the subset still prints
  expect_silent(calendar_source(other, record = TRUE))
  expect_output(print(other), "Sampled from: d365_h24\\n")
  # the conversions fall back on the tokens without a message
  expect_silent(d <- tsl2dtm("d196_h12", gone, year = 2021))
  expect_equal(as.character(d), "2021-07-15 12:00:00")
})

test_that("a calendar held in place of a record is read as the source", {
  cal <- calendar("d365_h24")
  sub <- filter_calendar(cal, "YDAY", c("d015", "d196"))
  for (field in c("sampled_from", "source")) {
    m <- S7::prop(sub, "meta")
    m$sampled_from <- NULL
    m[[field]] <- cal
    x <- Calendar(leaftable = S7::prop(sub, "leaftable"),
                  timeframes = S7::prop(sub, "timeframes"),
                  members = S7::prop(sub, "members"), meta = m)
    expect_identical(calendar_source(x), cal, label = field)
    expect_identical(calendar_source(x, record = TRUE),
                     list(name = "d365_h24", id = calendar_id(cal)),
                     label = field)
    # a subset of it passes the stored calendar on
    one <- filter_calendar(x, "YDAY", "d015")
    expect_identical(calendar_source(one), cal, label = field)
  }
})

test_that("a subset is classed sampled; the catalog classes are unchanged", {
  expect_identical(S7::prop(calendar("d360"), "meta")$coverage_class,
                   "truncated")
  expect_identical(S7::prop(calendar("d365_h24"), "meta")$coverage_class,
                   "truncated")
  expect_identical(S7::prop(calendar("m12_h24"), "meta")$coverage_class,
                   "representative")
  expect_setequal(calendar_catalog()$coverage_class,
                  c("complete", "truncated", "representative"))
  sub <- filter_calendar(calendar("d365_h24"), "YDAY", .days12)
  one <- filter_calendar(sub, "YDAY", "d015")
  jan <- filter_calendar(calendar("m12_h24"), "MONTH", "m01")
  for (x in list(sub, one, jan)) {
    expect_identical(S7::prop(x, "meta")$coverage_class, "sampled")
    expect_identical(summary(x)$coverage_class, "sampled")
  }
  expect_output(print(summary(sub)), "class: +sampled")
  expect_output(print(summary(sub)), "SAMPLED: .* of 'd365_h24'")
  expect_output(print(summary(calendar("d360"))), "catalog: +truncated")
  expect_output(print(sub), "Sampled from: d365_h24 \\(8760 leaf")
  expect_identical(
    S7::prop(prune_calendar(sub, "YDAY"), "meta")$coverage_class, "sampled")
})

test_that("prune_calendar() and upgrade_calendar() carry the record", {
  cal <- calendar("d365_h24")
  sub <- filter_calendar(cal, "YDAY", .days12)
  rec <- list(name = "d365_h24", id = calendar_id(cal))
  expect_identical(calendar_source(prune_calendar(sub, "YDAY"),
                                   record = TRUE), rec)
  expect_identical(calendar_source(prune_calendar(sub, "ANNUAL"),
                                   record = TRUE), rec)
  expect_identical(upgrade_calendar(sub), sub)
  # a stored subset in the earlier form, given a source in the earlier form
  old <- fx_hour_form("m12_h24-subset")
  m <- attr(old, "meta", exact = TRUE)
  m$sampled_from <- fx_old_form("m12_h24")
  attr(old, "meta") <- m
  up <- upgrade_calendar(old)
  src <- calendar_source(up)
  expect_true(S7::S7_inherits(src, Calendar))
  expect_identical(calendar_timeframes(src), c("MONTH", "DAYHOUR"))
  expect_identical(calendar_leaftable(src),
                   calendar_leaftable(calendar("m12_h24")))
  expect_identical(calendar_source(up, record = TRUE),
                   list(name = "m12_h24",
                        id = calendar_id(calendar("m12_h24"))))
})

test_that("a free-form meta entry named source is left alone", {
  cb <- calendar_build("m12", source = "CEA")
  expect_null(calendar_source(cb))
  expect_null(calendar_source(cb, record = TRUE))
  q1 <- filter_calendar(cb, "MONTH", c("m01", "m02", "m03"))
  # the subset keeps the entry, and records its source beside it
  expect_identical(S7::prop(q1, "meta")$source, "CEA")
  expect_identical(calendar_source(q1), cb)
  expect_identical(S7::prop(calendar_source(q1), "meta")$source, "CEA")
  # a list given by the user is no record either
  lst <- calendar_build("m12", source = list(name = "CEA", id = "x"))
  expect_null(calendar_source(lst, record = TRUE))
})

test_that("the identity does not depend on the record", {
  cal <- calendar("d365_h24")
  sub <- filter_calendar(cal, "YDAY", .days12)
  bare <- .without_source(sub)
  expect_null(calendar_source(bare))
  expect_identical(calendar_id(bare), calendar_id(sub))
  one <- filter_calendar(sub, "YDAY", c("d015", "d196"))
  expect_identical(calendar_id(.without_source(one)), calendar_id(one))
  # a subset stored before the source was recorded has the same identity
  expect_identical(calendar_id(fx_hour_form("d365_h24-subset")),
                   calendar_id(one))
  expect_false(identical(calendar_id(sub), calendar_id(cal)))
  # and a stored source object changes nothing either
  own <- .own_year()
  osub <- filter_calendar(own, "YDAY", c("d015", "d196"))
  expect_identical(sub("^[^@]*@", "", calendar_id(osub)),
                   sub("^[^@]*@", "", calendar_id(one)))
})

test_that("the source dates the timeslices of a subset", {
  # the source is not a catalog calendar, so its name leads nowhere
  own <- .own_year()
  expect_error(calendar("own_year"))
  sub <- filter_calendar(own, "YDAY", c("d015", "d105"))
  expect_identical(.reference_calendar(sub), own)
  expect_equal(
    as.character(tsl2dtm(c("d015_h00", "d105_h12"), sub, year = 2021)),
    c("2021-01-15", "2021-04-15 12:00:00"))
  expect_equal(as_timeframe("d105_h12", "MDAY", calendar = sub), 15)
  # a catalog source is rebuilt for the same purpose
  csub <- filter_calendar(calendar("d365_h24"), "YDAY", c("d015", "d105"))
  expect_identical(calendar_leaftable(.reference_calendar(csub)),
                   calendar_leaftable(calendar("d365_h24")))
  expect_equal(as.character(tsl2dtm("d105_h12", csub, year = 2021)),
               "2021-04-15 12:00:00")
})

test_that("registering a token empties the kept catalog calendars", {
  invisible(calendar_source(filter_calendar(calendar("m12"), "MONTH", "m01")))
  expect_true("m12" %in% ls(.CATALOG_BUILDS))
  register_calendar_token("zz2", "SEASON", function() {
    data.frame(label = c("a", "b"), share = c(0.5, 0.5))
  })
  on.exit(rm("zz2", envir = .TOKEN_REGISTRY), add = TRUE)
  expect_length(ls(.CATALOG_BUILDS), 0L)
})

# --------------------------------------------------------------------------- #
# Definition files

test_that("a calendar reads back from a definition file as a Calendar", {
  skip_if_not_installed("jsonlite")
  for (id in c("m12", "m12_h24", "fy04_q4")) {
    cal <- calendar(id)
    f <- withr::local_tempfile(fileext = ".json")
    nestedscales::write_scale(cal, f)
    back <- nestedscales::read_scale(f)
    expect_true(S7::S7_inherits(back, Calendar), label = id)
    expect_identical(calendar_timeframes(back), calendar_timeframes(cal),
                     label = id)
    expect_identical(calendar_timeslices(back), calendar_timeslices(cal),
                     label = id)
    expect_equal(calendar_leaftable(back), calendar_leaftable(cal),
                 label = id)
    expect_identical(calendar_id(back), calendar_id(cal), label = id)
    expect_identical(S7::prop(back, "meta")$tokens,
                     S7::prop(cal, "meta")$tokens, label = id)
    expect_equal(S7::prop(back, "meta"), S7::prop(cal, "meta"), label = id)
  }
})

test_that("a subset of a catalog calendar is written and read back", {
  skip_if_not_installed("jsonlite")
  cal <- calendar("d365_h24")
  sub <- filter_calendar(cal, "YDAY", c("d015", "d196"))
  f <- withr::local_tempfile(fileext = ".json")
  expect_no_error(nestedscales::write_scale(sub, f))
  back <- nestedscales::read_scale(f)
  expect_true(S7::S7_inherits(back, Calendar))
  # the record is restored as written, and the source rebuilt from it
  expect_identical(S7::prop(back, "meta")$sampled_from,
                   S7::prop(sub, "meta")$sampled_from)
  expect_identical(calendar_source(back, record = TRUE),
                   list(name = "d365_h24", id = calendar_id(cal)))
  expect_identical(calendar_leaftable(calendar_source(back)),
                   calendar_leaftable(cal))
  expect_identical(calendar_id(back), calendar_id(sub))
  expect_identical(calendar_timeslices(back), calendar_timeslices(sub))
  expect_equal(calendar_leaftable(back), calendar_leaftable(sub))
  expect_equal(S7::prop(back, "meta"), S7::prop(sub, "meta"))
  expect_identical(S7::prop(back, "meta")$coverage_class, "sampled")
  expect_equal(calendar_coverage(back), calendar_coverage(sub))
  # the file holds the name and the identity of the source, not its table
  hdr <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  expect_identical(hdr$meta$sampled_from,
                   list(name = "d365_h24", id = calendar_id(cal)))
  expect_lt(file.size(f), 40000)
  # a subset of a subset, as a bundle
  one <- filter_calendar(sub, "YDAY", "d015")
  d <- withr::local_tempdir()
  nestedscales::write_scale(one, file.path(d, "one.scale"), tables = "csv")
  back1 <- nestedscales::read_scale(file.path(d, "one.scale"))
  expect_identical(calendar_source(back1, record = TRUE),
                   list(name = "d365_h24", id = calendar_id(cal)))
  expect_identical(calendar_id(back1), calendar_id(one))
})

test_that("a source held as an object is written as its record only", {
  skip_if_not_installed("jsonlite")
  own <- .own_year()
  sub <- filter_calendar(own, "YDAY", c("d015", "d196"))
  f <- withr::local_tempfile(fileext = ".json")
  expect_no_error(nestedscales::write_scale(sub, f))
  # the file holds a reference in place of the calendar, not its table
  hdr <- jsonlite::fromJSON(f, simplifyVector = FALSE)
  expect_identical(hdr$meta$sampled_from$name, "own_year")
  expect_identical(hdr$meta$sampled_from$id, calendar_id(own))
  expect_lt(file.size(f), 40000)
  back <- nestedscales::read_scale(f)
  expect_true(S7::S7_inherits(back, Calendar))
  # the record is kept without the object, which did not travel
  rec <- list(name = "own_year", id = calendar_id(own))
  expect_identical(S7::prop(back, "meta")$sampled_from,
                   c(rec, list(rebuild = FALSE)))
  expect_identical(calendar_source(back, record = TRUE), rec)
  msg <- testthat::capture_messages(src <- calendar_source(back))
  expect_length(msg, 1L)
  expect_match(msg, "own_year", fixed = TRUE)
  expect_match(msg, calendar_id(own), fixed = TRUE)
  expect_null(src)
  expect_output(print(back), "Sampled from: own_year\\n")
  # a subset of it passes the record on
  expect_identical(
    calendar_source(filter_calendar(back, "YDAY", "d015"), record = TRUE),
    rec)
  expect_identical(calendar_id(back), calendar_id(sub))
  expect_equal(calendar_leaftable(back), calendar_leaftable(sub))
  # a catalog design with a non-default option has the identity of the
  # catalog calendar of its name; that one is not returned in its place
  shifted <- calendar("d365_h24", utc_offset_minutes = 330L)
  expect_identical(calendar_id(shifted), calendar_id(calendar("d365_h24")))
  s2 <- filter_calendar(shifted, "YDAY", c("d015", "d196"))
  f2 <- withr::local_tempfile(fileext = ".json")
  nestedscales::write_scale(s2, f2)
  b2 <- nestedscales::read_scale(f2)
  expect_named(S7::prop(b2, "meta")$sampled_from, c("name", "id", "rebuild"))
  expect_message(src2 <- calendar_source(b2), "did not travel")
  expect_null(src2)
})
