#' Check whether the current actor is permitted to perform an action
#'
#' Enforces two gates:
#' 1. **RBAC**: the actor must hold at least one of the roles required for the action.
#' 2. **Drift gate**: if the action is `"activate"` or `"deprecate"` and an open drift
#'    event exists for the concept version, the action is blocked regardless of role.
#'
#' @param ctx An `AuditContext`.
#' @param action Character. One of `"activate"`, `"deprecate"`, `"approve_action"`,
#'   `"view_audit"`.
#' @param concept_id Character.
#' @param scope Character.
#' @param version Integer or `NULL`.
#'
#' @return `TRUE` if the actor is permitted. Throws (via [cli::cli_abort()]) otherwise.
#'
#' @export
adt_check_policy <- function(ctx, action, concept_id, scope, version = NULL) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")

  # --- RBAC check ---
  required_roles <- ctx$policies[[action]]
  if (is.null(required_roles)) {
    cli::cli_abort("No policy defined for action '{action}'.")
  }

  actor_roles <- adt_get_roles(ctx, ctx$actor)

  has_role <- any(required_roles %in% actor_roles)
  if (!has_role) {
    cli::cli_abort(c(
      "Actor '{ctx$actor}' is not permitted to perform '{action}'.",
      "i" = "Required roles: {paste(required_roles, collapse = ', ')}",
      "i" = "Actor's roles: {if (length(actor_roles) == 0) '(none)' else paste(actor_roles, collapse = ', ')}"
    ))
  }

  # --- Drift gate (blocks activate/deprecate when drift is open) ---
  drift_gated_actions <- c("activate", "deprecate")
  if (action %in% drift_gated_actions) {
    adt_block_on_drift(ctx, concept_id, scope, version)
  }

  TRUE
}

#' Abort if there is an open drift event for a concept version
#'
#' A convenience wrapper used before lifecycle actions that must not proceed when
#' drift is active.
#'
#' @param ctx An `AuditContext`.
#' @param concept_id Character.
#' @param scope Character.
#' @param version Integer or `NULL`.
#'
#' @return `NULL` invisibly if no open drift. Throws if drift is open.
#'
#' @export
adt_block_on_drift <- function(ctx, concept_id, scope, version = NULL) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")

  version_int <- if (!is.null(version)) as.integer(version) else NA_integer_

  sql  <- "SELECT drift_id, disagreement_rate FROM drift_events
            WHERE concept_id = ? AND scope = ? AND status = 'open'"
  args <- list(concept_id, scope)

  if (!is.na(version_int)) {
    sql  <- paste0(sql, " AND version = ?")
    args <- c(args, list(version_int))
  }

  open <- DBI::dbGetQuery(ctx$connection, sql, params = args)

  if (nrow(open) > 0L) {
    cli::cli_abort(c(
      "Lifecycle action blocked: open drift event exists for {concept_id}/{scope}.",
      "i" = "Drift ID: {open$drift_id[1L]}",
      "i" = "Disagreement rate: {round(open$disagreement_rate[1L], 3)}",
      "i" = "Resolve the drift event with adt_resolve_drift() before proceeding."
    ))
  }

  invisible(NULL)
}

#' Governed activation of a concept version
#'
#' Checks policy (RBAC + drift gate) then delegates to `conceptR::cpt_activate()`,
#' and records the action in the governance log.
#'
#' @param ctx An `AuditContext`.
#' @param concept_id Character.
#' @param scope Character.
#' @param version Integer.
#'
#' @return Return value of `conceptR::cpt_activate()` (invisibly).
#'
#' @export
adt_activate <- function(ctx, concept_id, scope, version) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")

  adt_check_policy(ctx, "activate", concept_id, scope, version)

  result <- conceptR::cpt_activate(ctx$concept_ctx, concept_id, scope, version)

  adt_log(ctx, "activate", concept_id = concept_id, scope = scope,
          version = version)

  invisible(result)
}

#' Governed deprecation of a concept version
#'
#' Checks policy (RBAC + drift gate) then delegates to `conceptR::cpt_deprecate()`,
#' and records the action in the governance log.
#'
#' @param ctx An `AuditContext`.
#' @param concept_id Character.
#' @param scope Character.
#' @param version Integer.
#'
#' @return Return value of `conceptR::cpt_deprecate()` (invisibly).
#'
#' @export
adt_deprecate <- function(ctx, concept_id, scope, version) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")

  adt_check_policy(ctx, "deprecate", concept_id, scope, version)

  result <- conceptR::cpt_deprecate(ctx$concept_ctx, concept_id, scope, version)

  adt_log(ctx, "deprecate", concept_id = concept_id, scope = scope,
          version = version)

  invisible(result)
}
