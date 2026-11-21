# =============================================================================
# calendar_tree() -- the parts of a Calendar, and which of them may change
# =============================================================================

#' What the weight columns of a calendar hold
#' @noRd
.calendar_parts <- function(x, ...) {
  lt <- S7::prop(x, "leaftable")
  notes <- c(share = "fraction of the year", weight = "hours represented")
  have <- intersect(names(notes), names(lt))
  if (length(have) == 0L) return(NULL)
  data.frame(
    part = have, parent = "leaftable", note = unname(notes[have]),
    stringsAsFactors = FALSE
  )
}

#' Register the description of the parts where `nestedscales` has the hook
#' @noRd
.register_calendar_parts <- function() {
  gen <- .ns_fun("scale_payload_parts")
  if (is.null(gen)) return(invisible(FALSE))
  S7::method(gen, Calendar) <- .calendar_parts
  invisible(TRUE)
}

#' The parts of a Calendar and which of them may change
#'
#' Lists the parts of a [`Calendar`] as a tree: its properties and the
#' columns of the leaftable. Each part carries one of three marks, defined by
#' the identity of the object ([`calendar_id()`]), which is computed from the
#' timeslice column, the timeframe names and the timeframe codes:
#'
#' * `fixed`: the part enters the identity. Changing it gives another
#'   calendar, which data bound to the first one no longer matches; the route
#'   is to build a new one.
#' * `derived`: the part is computed from another one and is never set.
#' * `mutable`: the part can change and the calendar stays the same one. The
#'   function that changes it is named where there is one.
#'
#' The marks describe the object; they are not enforced on assignment.
#' `str()` on a `Calendar` prints the same tree.
#'
#' @param calendar A [`Calendar`].
#'
#' @return A data.frame of class `scale_tree`, one row per part: `part`, the
#'   `parent` property it belongs to (`""` for a property), its `kind`,
#'   `shape`, `mark`, the `verb` that changes it and a `note`. Printing it
#'   draws the tree.
#'
#' @seealso [`calendar_id()`]
#' @examplesIf !is.null(get0("scale_tree", asNamespace("nestedscales")))
#' calendar_tree(calendar("m12_h24"))
#' tr <- calendar_tree(calendar("m12_h24"))
#' tr$part[tr$mark == "fixed"]
#' @export
calendar_tree <- function(calendar) {
  .check_calendar(calendar)
  f <- .ns_fun("scale_tree")
  if (is.null(f)) .stop("calendar_tree() needs nestedscales >= 0.3.0")
  f(calendar)
}
