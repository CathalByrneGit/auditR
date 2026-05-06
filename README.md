# auditR

**Evidence-based governance, audit sampling, and drift detection for ontology concept definitions.**

`auditR` is the highest-level package in the ontology governance stack. It answers the question: *is this concept definition still measuring what we think it measures?* It does this by sampling concept evaluations, recording human reviewer judgments, computing disagreement rates, detecting definition drift, and enforcing governance policy based on audit evidence.

`auditR` also owns **RBAC** (role-based access control) — not authentication, but authorisation: which roles may activate a concept, deprecate a version, approve an action, or read audit data.

---

## Stack position

```
ontologySpecR
objectSetsR ──► conceptR ──► auditR
actionTypesR ────────────────────┘
```

`auditR` wraps `conceptR` and gates every lifecycle action behind audit evidence.

---

## Installation

```r
# Install from source (once the full stack is available):
# pak::pkg_install("cathalbyrnegit/auditr")

# Or via devtools:
devtools::install_github("cathalbyrnegit/auditr")
```

---

## Quick start

```r
library(auditR)

# 1. Wrap a ConceptContext
ctx <- audit_context(cpt_ctx, actor = "alice")

# 2. Grant roles
adt_grant_role(ctx, "alice", "ontology_admin")
adt_grant_role(ctx, "bob",   "auditor")

# 3. Draw an audit sample (stratified = balanced TRUE/FALSE)
samples <- adt_sample(ctx, "busy_airport", "operations", n = 20L, stratify = TRUE)

# 4. Reviewers submit their judgments
adt_record_judgment(ctx, sample_id = samples$sample_id[1], reviewer_value = TRUE)

# Or batch:
adt_record_judgments_batch(ctx, judgments_df)

# 5. Check the disagreement rate
adt_summary(ctx, "busy_airport", "operations", window_days = 30)
#> $n_judged: 20  $n_agree: 17  $n_disagree: 3  $disagreement_rate: 0.15

# 6. Detect drift
event <- adt_detect_drift(ctx, "busy_airport", "operations", threshold = 0.15)

# 7. Resolve drift after updating the definition
adt_resolve_drift(ctx, event$drift_id, resolution_notes = "Raised threshold to 55k")

# 8. Governed activation (checks RBAC + drift gate)
adt_activate(ctx, "busy_airport", "operations", version = 2L)
```

---

## Core concepts

### Disagreement

When a human reviewer looks at a specific object instance and disagrees with the system evaluation, that is a **disagreement event**. The disagreement rate is the fraction of sampled cases where system and reviewer differ.

### Drift

When the disagreement rate over a rolling window exceeds a configurable threshold **and** at least 5 judgments are present, the concept is **drifting**. A drift event is logged and subsequent governance actions (activate, deprecate, approve) are blocked until the drift is resolved.

### Governance log

Every lifecycle action is recorded with who approved it, when, and against what evidence (an audit summary snapshot at the time of approval).

### RBAC

Roles are simple strings. Policies map actions to required roles and are defined in code (not stored in the database). Default policies:

| Action           | Required roles (any of)                      |
|------------------|----------------------------------------------|
| `activate`       | `ontology_admin`, `concept_owner`            |
| `deprecate`      | `ontology_admin`, `concept_owner`            |
| `approve_action` | `ontology_admin`, `approver`                 |
| `view_audit`     | `ontology_admin`, `auditor`, `concept_owner` |

---

## Database schema

`auditR` creates five tables alongside the user's object tables:

| Table              | Purpose                                         |
|--------------------|-------------------------------------------------|
| `audit_samples`    | Sampled instances with system evaluation values |
| `audit_judgments`  | Reviewer verdicts per sample                    |
| `drift_events`     | Open and resolved drift events                  |
| `governance_log`   | Immutable record of all lifecycle actions       |
| `rbac_principals`  | Principal → roles mapping                       |

---

## API reference

### Context

| Function          | Description                                      |
|-------------------|--------------------------------------------------|
| `audit_context()` | Create an AuditContext wrapping a ConceptContext |

### Sampling

| Function                    | Description                                     |
|-----------------------------|-------------------------------------------------|
| `adt_sample()`              | Draw an audit sample for a concept version      |
| `adt_pending_reviews()`     | Return unreviewed samples                       |

### Judgments

| Function                         | Description                              |
|----------------------------------|------------------------------------------|
| `adt_record_judgment()`          | Record a single reviewer judgment        |
| `adt_record_judgments_batch()`   | Record multiple judgments from a data frame |

### Summaries

| Function                      | Description                              |
|-------------------------------|------------------------------------------|
| `adt_summary()`               | Compute n_judged, n_agree, disagreement_rate |
| `adt_rolling_disagreement()`  | Rolling window disagreement rates        |

### Drift

| Function              | Description                                         |
|-----------------------|-----------------------------------------------------|
| `adt_check_drift()`   | Pure check: is this concept currently drifting?     |
| `adt_detect_drift()`  | Check and create a drift event if newly detected    |
| `adt_resolve_drift()` | Close an open drift event                           |
| `adt_drift_status()`  | List all open drift events                          |

### Governance log

| Function                   | Description                                   |
|----------------------------|-----------------------------------------------|
| `adt_log()`                | Record a governance action                    |
| `adt_get_log()`            | Query log entries with optional filters       |
| `adt_governance_report()`  | Summary report per (concept_id, scope)        |

### Policy enforcement

| Function               | Description                                        |
|------------------------|----------------------------------------------------|
| `adt_check_policy()`   | Check RBAC + drift gate; abort if not permitted    |
| `adt_block_on_drift()` | Abort if an open drift event exists                |
| `adt_activate()`       | Governed concept activation (policy + log)         |
| `adt_deprecate()`      | Governed concept deprecation (policy + log)        |

### RBAC

| Function               | Description                                   |
|------------------------|-----------------------------------------------|
| `adt_grant_role()`     | Add a role to a principal                     |
| `adt_revoke_role()`    | Remove a role from a principal                |
| `adt_get_roles()`      | Return roles for a principal                  |
| `adt_define_policy()`  | Override the default policy for an action     |

### actionTypesR integration

| Function               | Description                                         |
|------------------------|-----------------------------------------------------|
| `adt_approval_gate()`  | Create a gate function for `actionTypesR`           |

---

## Vignettes

- **Concept Governance** (`vignette("concept-governance", package = "auditR")`) — full workflow: sample → judge → drift → resolve → activate.
- **RBAC** (`vignette("rbac", package = "auditR")`) — roles, policies, and the drift gate.
- **Action Gates** (`vignette("action-gates", package = "auditR")`) — using `adt_approval_gate()` with `actionTypesR`.

---

## Design principles

- **No global state.** Every function takes an explicit context object.
- **Drift threshold is per-call.** Different teams may apply different thresholds.
- **Policies are code-defined.** They live in version-controlled application code, not in opaque database rows.
- **`zoo` is optional.** Rolling windows use SQL window functions where the backend supports them; `zoo` is a fallback for SQLite.

---

## License

MIT
