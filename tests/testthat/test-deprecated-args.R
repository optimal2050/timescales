# `from`/`to` renamed `source`/`target` in 0.7.0; the old names still work ---

test_that("from/to still work, with a deprecation warning", {
  cal <- calendar("m12_h24")
  rlang::local_options(lifecycle_verbosity = "warning")
  new <- calendar_map(cal, "MONTH", "DAYHOUR")
  old <- suppressWarnings(calendar_map(cal, from = "MONTH", to = "DAYHOUR"))
  expect_identical(old, new)
  expect_warning(calendar_children(cal, "MONTH", "m01", to = "DAYHOUR"),
                 "deprecated")
})

test_that("passing both spellings is an error", {
  cal <- calendar("m12_h24")
  expect_error(calendar_map(cal, "MONTH", target = "DAYHOUR", to = "DAYHOUR"),
               "pass `target` only")
})
