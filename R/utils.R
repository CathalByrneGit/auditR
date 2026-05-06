#' Generate a UUID-like unique identifier
#'
#' @return A character string suitable for use as a primary key.
#' @keywords internal
new_id <- function() {
  paste0(
    format(Sys.time(), "%Y%m%d%H%M%S"),
    "_",
    paste0(sample(c(letters, 0:9), 8, replace = TRUE), collapse = "")
  )
}

#' Assert a condition, aborting with a formatted message if FALSE
#'
#' @param cond Logical scalar.
#' @param msg Error message string.
#' @keywords internal
assert_that <- function(cond, msg) {
  if (!isTRUE(cond)) {
    cli::cli_abort(msg)
  }
}

#' Coerce a vector of roles stored as JSON to a character vector
#'
#' @param roles_json A JSON string representing an array of role strings.
#' @return Character vector of roles.
#' @keywords internal
parse_roles <- function(roles_json) {
  if (is.null(roles_json) || is.na(roles_json) || nchar(trimws(roles_json)) == 0) {
    return(character(0))
  }
  tryCatch(
    jsonlite::fromJSON(roles_json),
    error = function(e) character(0)
  )
}

#' Serialise a character vector of roles to JSON
#'
#' @param roles Character vector.
#' @return JSON string.
#' @keywords internal
serialise_roles <- function(roles) {
  jsonlite::toJSON(unique(roles), auto_unbox = FALSE)
}

#' Coerce a composite PK vector to a single TEXT key
#'
#' For single-column PKs the value is returned as-is (coerced to character).
#' For multi-column PKs the values are joined with `::`.
#'
#' @param ... One or more key column values (scalars or equal-length vectors).
#' @return Character vector of serialised keys.
#' @keywords internal
serialise_key <- function(...) {
  cols <- list(...)
  if (length(cols) == 1L) {
    return(as.character(cols[[1L]]))
  }
  do.call(paste, c(lapply(cols, as.character), sep = "::"))
}

#' Quietly execute a DBI statement, returning invisible NULL
#'
#' @param con A DBI connection.
#' @param sql SQL string.
#' @keywords internal
quietly_execute <- function(con, sql) {
  DBI::dbExecute(con, sql)
  invisible(NULL)
}
