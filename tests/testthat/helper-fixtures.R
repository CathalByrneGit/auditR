# Shared test fixture helpers
# Creates an in-memory DuckDB database pre-populated with:
#   - 50 encounter rows (30 TRUE, 20 FALSE on concept "ready_for_discharge")
#   - Two principals: alice (ontology_admin), bob (auditor)

make_test_ctx <- function() {
  skip_if_not_installed("duckdb")

  con <- DBI::dbConnect(duckdb::duckdb(), ":memory:")

  # Create encounters table
  DBI::dbExecute(con, "CREATE TABLE encounters (encounter_id TEXT PRIMARY KEY, value BOOLEAN)")

  rows_true  <- data.frame(
    encounter_id = paste0("enc_", sprintf("%03d", 1:30)),
    value        = TRUE,
    stringsAsFactors = FALSE
  )
  rows_false <- data.frame(
    encounter_id = paste0("enc_", sprintf("%03d", 31:50)),
    value        = FALSE,
    stringsAsFactors = FALSE
  )
  DBI::dbWriteTable(con, "encounters", rbind(rows_true, rows_false), append = TRUE)

  # Build a minimal ConceptContext stub so auditR can initialise without the full stack
  bundle <- list(object_types = list(), link_types = list())

  concept_ctx <- structure(
    list(connection = con, bundle = bundle),
    class = "ConceptContext"
  )

  ctx <- audit_context(concept_ctx, actor = "alice")

  # Set up principals
  adt_grant_role(ctx, "alice", "ontology_admin")
  adt_grant_role(ctx, "bob",   "auditor")

  ctx
}

# Insert pre-fabricated judgments so tests don't need conceptR evaluation
insert_judgments <- function(ctx, concept_id, scope, version = 1L,
                             n_agree = 5L, n_disagree = 5L) {
  # First insert audit_samples rows then audit_judgments rows directly
  for (i in seq_len(n_agree)) {
    sid <- paste0("sample_agree_", i)
    DBI::dbExecute(ctx$connection,
      "INSERT OR IGNORE INTO audit_samples
         (sample_id, concept_id, scope, version, object_key, system_value, sampled_at, reviewed)
       VALUES (?, ?, ?, ?, ?, TRUE, CURRENT_TIMESTAMP, TRUE)",
      params = list(sid, concept_id, scope, version)
    )
    DBI::dbExecute(ctx$connection,
      "INSERT OR IGNORE INTO audit_judgments
         (judgment_id, sample_id, concept_id, scope, version, object_key,
          system_value, reviewer_value, reviewer_id, reviewed_at)
       VALUES (?, ?, ?, ?, ?, ?, TRUE, TRUE, 'alice', CURRENT_TIMESTAMP)",
      params = list(paste0("j_agree_", i), sid, concept_id, scope, version,
                    paste0("enc_agree_", i))
    )
  }
  for (i in seq_len(n_disagree)) {
    sid <- paste0("sample_disagree_", i)
    DBI::dbExecute(ctx$connection,
      "INSERT OR IGNORE INTO audit_samples
         (sample_id, concept_id, scope, version, object_key, system_value, sampled_at, reviewed)
       VALUES (?, ?, ?, ?, ?, TRUE, CURRENT_TIMESTAMP, TRUE)",
      params = list(sid, concept_id, scope, version)
    )
    DBI::dbExecute(ctx$connection,
      "INSERT OR IGNORE INTO audit_judgments
         (judgment_id, sample_id, concept_id, scope, version, object_key,
          system_value, reviewer_value, reviewer_id, reviewed_at)
       VALUES (?, ?, ?, ?, ?, ?, TRUE, FALSE, 'bob', CURRENT_TIMESTAMP)",
      params = list(paste0("j_disagree_", i), sid, concept_id, scope, version,
                    paste0("enc_disagree_", i))
    )
  }
}
