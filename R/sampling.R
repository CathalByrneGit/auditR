#' Draw an audit sample for a concept version
#'
#' Evaluates the concept version to obtain `system_value` for all instances, draws a
#' random sample, inserts rows into `audit_samples`, and returns the sample as a data
#' frame.
#'
#' @param ctx An `AuditContext`.
#' @param concept_id Character. The concept identifier.
#' @param scope Character. The concept scope.
#' @param version Integer or `NULL`. If `NULL` the active version is used.
#' @param n Integer. Sample size (default 20).
#' @param stratify Logical. If `TRUE`, draw a balanced sample with equal representation
#'   of `TRUE` and `FALSE` system values (up to available rows). Default `FALSE`.
#'
#' @return A data frame with columns: `sample_id`, `object_key`, `system_value`,
#'   `sampled_at`.
#'
#' @export
adt_sample <- function(ctx, concept_id, scope, version = NULL, n = 20L,
                       stratify = FALSE) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")
  assert_that(is.character(concept_id) && length(concept_id) == 1L, "concept_id must be a character scalar")
  assert_that(is.character(scope)      && length(scope) == 1L,      "scope must be a character scalar")

  n <- as.integer(n)
  assert_that(n > 0L, "n must be a positive integer")

  # Resolve version via conceptR
  version <- .resolve_version(ctx, concept_id, scope, version)

  # Evaluate the concept to get system values for all instances
  eval_df <- conceptR::cpt_evaluate(ctx$concept_ctx, concept_id, scope, version)
  # Expected columns: object_key (or PK cols), value (logical)

  # Normalise to a two-column frame: object_key (TEXT), system_value (LOGICAL)
  eval_df <- .normalise_eval_df(eval_df)

  if (nrow(eval_df) == 0L) {
    cli::cli_warn("No instances found for concept {concept_id}/{scope} v{version}.")
    return(.empty_sample_frame())
  }

  # Draw the sample
  if (isTRUE(stratify)) {
    sampled <- .stratified_sample(eval_df, n)
  } else {
    sampled <- eval_df[sample(nrow(eval_df), min(n, nrow(eval_df))), , drop = FALSE]
  }

  now <- format(Sys.time(), "%Y-%m-%d %H:%M:%S")

  rows <- lapply(seq_len(nrow(sampled)), function(i) {
    list(
      sample_id    = new_id(),
      concept_id   = concept_id,
      scope        = scope,
      version      = version,
      object_key   = sampled$object_key[i],
      system_value = sampled$system_value[i],
      sampled_at   = now,
      reviewed     = FALSE
    )
  })

  for (r in rows) {
    DBI::dbExecute(
      ctx$connection,
      "INSERT INTO audit_samples
         (sample_id, concept_id, scope, version, object_key, system_value, sampled_at, reviewed)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
      params = list(r$sample_id, r$concept_id, r$scope, r$version,
                    r$object_key, r$system_value, r$sampled_at, r$reviewed)
    )
  }

  result <- do.call(rbind, lapply(rows, function(r) {
    data.frame(
      sample_id    = r$sample_id,
      object_key   = r$object_key,
      system_value = r$system_value,
      sampled_at   = r$sampled_at,
      stringsAsFactors = FALSE
    )
  }))

  result
}

#' Return unreviewed audit samples
#'
#' Returns samples that have not yet been reviewed (`reviewed = FALSE`). Optionally
#' filtered by concept, scope, and reviewer identity (unused — all pending samples are
#' returned because assignment to reviewers is an application-layer concern).
#'
#' @param ctx An `AuditContext`.
#' @param concept_id Character or `NULL`. Filter by concept.
#' @param scope Character or `NULL`. Filter by scope.
#' @param reviewer_id Character or `NULL`. Reserved for future use; currently ignored.
#'
#' @return A data frame with columns: `sample_id`, `concept_id`, `scope`, `version`,
#'   `object_key`, `system_value`, `sampled_at`.
#'
#' @export
adt_pending_reviews <- function(ctx, concept_id = NULL, scope = NULL,
                                reviewer_id = NULL) {
  assert_that(inherits(ctx, "AuditContext"), "ctx must be an AuditContext")

  sql  <- "SELECT sample_id, concept_id, scope, version, object_key, system_value, sampled_at
             FROM audit_samples
            WHERE reviewed = FALSE"
  args <- list()

  if (!is.null(concept_id)) {
    sql  <- paste0(sql, " AND concept_id = ?")
    args <- c(args, list(concept_id))
  }
  if (!is.null(scope)) {
    sql  <- paste0(sql, " AND scope = ?")
    args <- c(args, list(scope))
  }

  sql <- paste0(sql, " ORDER BY sampled_at DESC")

  if (length(args) > 0L) {
    DBI::dbGetQuery(ctx$connection, sql, params = args)
  } else {
    DBI::dbGetQuery(ctx$connection, sql)
  }
}

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

.resolve_version <- function(ctx, concept_id, scope, version) {
  if (!is.null(version)) return(as.integer(version))
  # Ask conceptR for the active version
  tryCatch(
    conceptR::cpt_active_version(ctx$concept_ctx, concept_id, scope),
    error = function(e) {
      cli::cli_abort(
        "Could not resolve active version for {concept_id}/{scope}: {conditionMessage(e)}"
      )
    }
  )
}

.normalise_eval_df <- function(df) {
  # conceptR::cpt_evaluate() returns object_key + value columns.
  # Rename "value" -> "system_value" if needed.
  if (!"object_key" %in% names(df)) {
    # Fall back: use first column as key
    names(df)[1L] <- "object_key"
  }
  if ("value" %in% names(df) && !"system_value" %in% names(df)) {
    names(df)[names(df) == "value"] <- "system_value"
  }
  df$object_key   <- as.character(df$object_key)
  df$system_value <- as.logical(df$system_value)
  df[, c("object_key", "system_value"), drop = FALSE]
}

.stratified_sample <- function(df, n) {
  trues  <- df[df$system_value == TRUE,  , drop = FALSE]
  falses <- df[df$system_value == FALSE, , drop = FALSE]

  n_each  <- ceiling(n / 2L)
  n_true  <- min(n_each, nrow(trues))
  n_false <- min(n - n_true, nrow(falses))
  # If one side is exhausted, take more from the other
  if (n_true  < n_each) n_false <- min(n - n_true,  nrow(falses))
  if (n_false < n_each) n_true  <- min(n - n_false, nrow(trues))

  rows_true  <- if (n_true  > 0L) trues[sample(nrow(trues),   n_true),  , drop = FALSE] else trues[0L, , drop = FALSE]
  rows_false <- if (n_false > 0L) falses[sample(nrow(falses), n_false), , drop = FALSE] else falses[0L, , drop = FALSE]

  rbind(rows_true, rows_false)
}

.empty_sample_frame <- function() {
  data.frame(
    sample_id    = character(0),
    object_key   = character(0),
    system_value = logical(0),
    sampled_at   = character(0),
    stringsAsFactors = FALSE
  )
}
