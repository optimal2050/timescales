# calendar_tree(): the parts of a Calendar and their marks, checked against
# the identity.

.has_tree <- function() {
  !is.null(get0("scale_tree", envir = asNamespace("nestedscales"),
                inherits = FALSE))
}

test_that("the tree names the parts of a Calendar in its own words", {
  skip_if_not(.has_tree())
  cal <- calendar("m12_h24")
  tr <- calendar_tree(cal)
  expect_s3_class(tr, "scale_tree")
  top <- tr$part[tr$parent == ""]
  expect_true(all(c("leaftable", "timeframes", "members", "leaf", "meta") %in%
                    top))
  expect_false("frames" %in% top)
  expect_identical(tr$mark[tr$part == "timeframes"], "fixed")
  expect_identical(tr$mark[tr$part == "members"], "derived")
  cols <- tr[tr$parent == "leaftable", ]
  expect_setequal(cols$part, names(calendar_leaftable(cal)))
  # the finest timeframe is the leaf column; there is no `timeslice` column
  expect_false("timeslice" %in% cols$part)
  expect_identical(tr$note[tr$part == "leaf"], "DAYHOUR")
  expect_true(all(cols$mark[cols$part %in% calendar_timeframes(cal)] ==
                    "fixed"))
  expect_identical(cols$mark[cols$part == "share"], "mutable")
  expect_identical(cols$note[cols$part == "share"], "fraction of the year")
  expect_output(print(tr, ascii = TRUE), "^<Calendar> ")
  expect_output(str(cal), "timeframes")
})

test_that("the weight columns of a Calendar are outside its identity", {
  skip_if_not(.has_tree())
  cal <- calendar("m12_h24")
  lt <- calendar_leaftable(cal)
  lt$weight <- lt$weight / 2
  other <- cal
  S7::prop(other, "leaftable") <- lt
  expect_identical(calendar_id(other), calendar_id(cal))
})

test_that("calendar_tree() refuses anything but a Calendar", {
  expect_error(calendar_tree(data.frame()))
})
