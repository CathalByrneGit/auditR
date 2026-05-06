#' Grant a role to a principal
#'
#' Upserts into `rbac_principals`. Adding a role that the principal already holds is
#' idempotent.
#'
#' @param ctx An `AuditContext`.
#' @param principal_id Character. The principal identifier (user or service account).
#' @param role Character. The role to grant.
#'
#' @return `NULL` invisibly.
#'
#' @export
adt_grant_role <- function(ctx, principal_id, role) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")
  assert_that(is.character(principal_id) && length(principal_id) == 1L && nzchar(principal_id),
              "principal_id must be a non-empty character scalar")
  assert_that(is.character(role) && length(role) == 1L && nzchar(role),
              "role must be a non-empty character scalar")

  existing <- DBI::dbGetQuery(
    ctx$connection,
    "SELECT roles_json FROM rbac_principals WHERE principal_id = ?",
    params = list(principal_id)
  )

  if (nrow(existing) == 0L) {
    new_roles <- serialise_roles(role)
    DBI::dbExecute(
      ctx$connection,
      "INSERT INTO rbac_principals (principal_id, roles_json) VALUES (?, ?)",
      params = list(principal_id, new_roles)
    )
  } else {
    current   <- parse_roles(existing$roles_json[1L])
    new_roles <- serialise_roles(c(current, role))
    DBI::dbExecute(
      ctx$connection,
      "UPDATE rbac_principals SET roles_json = ? WHERE principal_id = ?",
      params = list(new_roles, principal_id)
    )
  }

  invisible(NULL)
}

#' Revoke a role from a principal
#'
#' Removes the role from the principal's role set. If the principal does not hold the
#' role, or does not exist, this is a no-op.
#'
#' @param ctx An `AuditContext`.
#' @param principal_id Character.
#' @param role Character. The role to revoke.
#'
#' @return `NULL` invisibly.
#'
#' @export
adt_revoke_role <- function(ctx, principal_id, role) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")

  existing <- DBI::dbGetQuery(
    ctx$connection,
    "SELECT roles_json FROM rbac_principals WHERE principal_id = ?",
    params = list(principal_id)
  )

  if (nrow(existing) == 0L) return(invisible(NULL))

  current   <- parse_roles(existing$roles_json[1L])
  new_roles <- serialise_roles(setdiff(current, role))

  DBI::dbExecute(
    ctx$connection,
    "UPDATE rbac_principals SET roles_json = ? WHERE principal_id = ?",
    params = list(new_roles, principal_id)
  )

  invisible(NULL)
}

#' Get the roles assigned to a principal
#'
#' @param ctx An `AuditContext`.
#' @param principal_id Character.
#'
#' @return A character vector of role names, or `character(0)` if the principal is not
#'   found or has no roles.
#'
#' @export
adt_get_roles <- function(ctx, principal_id) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")

  result <- DBI::dbGetQuery(
    ctx$connection,
    "SELECT roles_json FROM rbac_principals WHERE principal_id = ?",
    params = list(principal_id)
  )

  if (nrow(result) == 0L) return(character(0))

  parse_roles(result$roles_json[1L])
}

#' Define or override a policy for an action
#'
#' Policies are stored in-memory on the context object and are not persisted to the
#' database — they are intended to be code-defined and version-controlled alongside
#' application code.
#'
#' @param ctx An `AuditContext`.
#' @param action Character. The action name (e.g. `"activate"`).
#' @param required_roles Character vector. Any of these roles permits the actor to
#'   perform the action.
#'
#' @return The updated `AuditContext` with the new policy applied.
#'
#' @export
adt_define_policy <- function(ctx, action, required_roles) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")
  assert_that(is.character(action) && length(action) == 1L && nzchar(action),
              "action must be a non-empty character scalar")
  assert_that(is.character(required_roles) && length(required_roles) >= 1L,
              "required_roles must be a non-empty character vector")

  ctx$policies[[action]] <- required_roles
  ctx
}
