#' Create an audit context
#'
#' Wraps a `ConceptContext` (from `conceptR`) with the current actor identity and
#' initialises the audit schema tables if they are not yet present.
#'
#' @param concept_ctx A `ConceptContext` object returned by `conceptR::concept_context()`.
#' @param actor Character scalar. The identity of the current actor. Defaults to the
#'   OS username.
#'
#' @return An `AuditContext` S3 object with fields:
#'   * `$concept_ctx` — the wrapped ConceptContext
#'   * `$connection`  — the DBI connection (extracted from concept_ctx)
#'   * `$bundle`      — the ontology bundle (extracted from concept_ctx)
#'   * `$actor`       — the current actor string
#'   * `$policies`    — named list of action -> required_roles (in-memory)
#'
#' @export
audit_context <- function(concept_ctx, actor = Sys.info()[["user"]]) {
  assert_that(
    inherits(concept_ctx, "ConceptContext"),
    "concept_ctx must be a ConceptContext object from conceptR::concept_context()"
  )
  assert_that(
    is.character(actor) && length(actor) == 1L && nzchar(actor),
    "actor must be a non-empty character scalar"
  )

  con    <- concept_ctx$connection
  bundle <- concept_ctx$bundle

  .init_audit_schema(con)

  ctx <- structure(
    list(
      concept_ctx = concept_ctx,
      connection  = con,
      bundle      = bundle,
      actor       = actor,
      policies    = .default_policies()
    ),
    class = "AuditContext"
  )

  ctx
}

#' @export
print.AuditContext <- function(x, ...) {
  cli::cli_inform(c(
    "i" = "AuditContext",
    " " = "Actor : {x$actor}",
    " " = "Policies defined for: {paste(names(x$policies), collapse = ', ')}"
  ))
  invisible(x)
}

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

.default_policies <- function() {
  list(
    activate       = c("ontology_admin", "concept_owner"),
    deprecate      = c("ontology_admin", "concept_owner"),
    approve_action = c("ontology_admin", "approver"),
    view_audit     = c("ontology_admin", "auditor", "concept_owner")
  )
}

.init_audit_schema <- function(con) {
  stmts <- c(
    "CREATE TABLE IF NOT EXISTS audit_samples (
      sample_id    TEXT      NOT NULL,
      concept_id   TEXT      NOT NULL,
      scope        TEXT      NOT NULL,
      version      INTEGER   NOT NULL,
      object_key   TEXT      NOT NULL,
      system_value BOOLEAN   NOT NULL,
      sampled_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
      reviewed     BOOLEAN   NOT NULL DEFAULT FALSE,
      PRIMARY KEY (sample_id)
    )",

    "CREATE TABLE IF NOT EXISTS audit_judgments (
      judgment_id    TEXT      NOT NULL,
      sample_id      TEXT      NOT NULL,
      concept_id     TEXT      NOT NULL,
      scope          TEXT      NOT NULL,
      version        INTEGER   NOT NULL,
      object_key     TEXT      NOT NULL,
      system_value   BOOLEAN   NOT NULL,
      reviewer_value BOOLEAN   NOT NULL,
      reviewer_id    TEXT      NOT NULL,
      reviewed_at    TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
      notes          TEXT,
      PRIMARY KEY (judgment_id),
      FOREIGN KEY (sample_id) REFERENCES audit_samples(sample_id)
    )",

    "CREATE TABLE IF NOT EXISTS drift_events (
      drift_id           TEXT      NOT NULL,
      concept_id         TEXT      NOT NULL,
      scope              TEXT      NOT NULL,
      version            INTEGER   NOT NULL,
      detected_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
      disagreement_rate  REAL      NOT NULL,
      threshold          REAL      NOT NULL,
      status             TEXT      NOT NULL DEFAULT 'open',
      resolved_at        TIMESTAMP,
      resolved_by        TEXT,
      resolution_notes   TEXT,
      PRIMARY KEY (drift_id)
    )",

    "CREATE TABLE IF NOT EXISTS governance_log (
      log_id        TEXT      NOT NULL,
      action        TEXT      NOT NULL,
      concept_id    TEXT,
      scope         TEXT,
      version       INTEGER,
      actor         TEXT      NOT NULL,
      performed_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
      evidence_json TEXT,
      notes         TEXT,
      PRIMARY KEY (log_id)
    )",

    "CREATE TABLE IF NOT EXISTS rbac_principals (
      principal_id TEXT      NOT NULL,
      roles_json   TEXT      NOT NULL DEFAULT '[]',
      created_at   TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
      PRIMARY KEY (principal_id)
    )"
  )

  for (stmt in stmts) {
    DBI::dbExecute(con, stmt)
  }

  invisible(NULL)
}
