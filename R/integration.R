#' Create an approval gate function for use with actionTypesR
#'
#' Returns a `gate_fn` suitable for passing to
#' `actionTypesR::register_approval_gate()`. The gate checks:
#' 1. The actor holds the `"approver"` or `"ontology_admin"` role.
#' 2. If the action specifies a `$triggers` concept, no open drift event exists for it.
#'
#' The returned function returns one of:
#' * `"approved"` — actor has role and no drift.
#' * `"denied"`   — actor lacks the required role.
#' * `"pending"`  — actor has role but drift is open (human must resolve drift first).
#'
#' @param ctx An `AuditContext`.
#'
#' @return A function `function(action_request)` returning `"approved"`, `"denied"`,
#'   or `"pending"`.
#'
#' @export
adt_approval_gate <- function(ctx) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")

  force(ctx)

  function(action_request) {
    actor_roles   <- adt_get_roles(ctx, ctx$actor)
    allowed_roles <- c("approver", "ontology_admin")

    if (!any(allowed_roles %in% actor_roles)) {
      return("denied")
    }

    # Check drift on any triggered concept
    triggers <- action_request[["triggers"]]
    if (!is.null(triggers) && length(triggers) > 0L) {
      for (trig in triggers) {
        concept_id <- trig[["concept_id"]]
        scope      <- trig[["scope"]]
        version    <- trig[["version"]]

        if (!is.null(concept_id) && !is.null(scope)) {
          drift_open <- tryCatch({
            sql  <- "SELECT COUNT(*) AS n FROM drift_events
                      WHERE concept_id = ? AND scope = ? AND status = 'open'"
            args <- list(concept_id, scope)
            if (!is.null(version)) {
              sql  <- paste0(sql, " AND version = ?")
              args <- c(args, list(as.integer(version)))
            }
            DBI::dbGetQuery(ctx$connection, sql, params = args)$n[1L]
          }, error = function(e) 0L)

          if (drift_open > 0L) {
            return("pending")
          }
        }
      }
    }

    "approved"
  }
}
