# CLAUDE.md

Project guidance for Claude Code (and humans) working in this repository.

> **Branch note:** This is the **`v2`** branch. It uses
> `google_bigquery_dataset_access`, which **preserves** authorized views,
> authorized datasets and authorized routines on the dataset. The `main` branch
> (v1) uses the `google_bigquery_dataset_iam_*` resources, which **strip**
> authorized views — see [Why v2 exists](#why-v2-exists). Prefer this branch.

## What this is

A self-contained Terraform module that grants IAM roles to principals on
**BigQuery datasets**, driven by a single YAML file. The YAML expresses, per
dataset, which roles map to which principals:

```yaml
dataset_id:
  role:
    - principal
    - principal
```

The module reads that file, flattens it, and creates one
`google_bigquery_dataset_access` grant per (dataset, role, principal).

## Why v2 exists

BigQuery stores IAM grants **and** authorized views / datasets / routines in the
same dataset `access` list. The `google_bigquery_dataset_iam_member`,
`_iam_binding` and `_iam_policy` resources manage that list by round-tripping it
through an IAM policy, and that conversion cannot represent view/dataset/routine
entries — so applying them **removes any authorized views from the dataset**.
The provider documents this explicitly:

> "Using any of these resources will remove any authorized view permissions from
> the dataset. To assign and preserve authorized view permissions use the
> `google_bigquery_dataset_access` instead."

`google_bigquery_dataset_access` grants one entity at a time and leaves the rest
of the access list intact, so existing authorized views survive. That is the
entire reason this branch exists.

Consequences of the switch (vs. `main`/v1):

- **Non-authoritative only.** There is no `authoritative` variable. An
  authoritative-per-role mode is impossible here without reintroducing the
  view-stripping behaviour, so it is intentionally not offered.
- Membership made outside this module is left untouched; removing a principal
  from the YAML removes only that one grant.

## Repository layout

| Path                          | Purpose                                                        |
| ----------------------------- | -------------------------------------------------------------- |
| `versions.tf`                 | Required Terraform (`>= 1.7`) and `hashicorp/google` provider. |
| `variables.tf`                | Input variables: `bindings_file`, `bindings`, `project_id`.    |
| `main.tf`                     | Locals (YAML decode + flatten + principal mapping) and the resource. |
| `outputs.tf`                  | `access_bindings`, `binding_count`, `datasets`.                |
| `examples/`                   | Runnable example: `bindings.yaml` + `usage_example.tf`.        |
| `tests/bindings.tftest.hcl`   | Native test suite, run against a mocked provider.              |
| `tests/fixtures/`             | YAML inputs used by the tests.                                 |
| `usage.md`                    | End-user usage guide.                                          |

## Design

### Input

Source of truth is resolved in `local.raw_bindings`:

1. If `bindings_file` is set → `yamldecode(file(var.bindings_file))`.
2. Otherwise → the inline `var.bindings` map.

Both share the type `map(dataset => map(role => list(principal)))`.

> Principals under a role **must** be a YAML list (each item prefixed with
> `- `). A bare indented block with no dashes is parsed by YAML as a single
> multi-line string, not a list, and will not work.

### Flattening

`local.flattened` turns the triple-nested map into a flat list of
`{ dataset, role, principal }` records (principals `distinct()`-ed within a
role). `local.access_entries` keys these `"<dataset>|<role>|<principal>"` and
drives the resource's `for_each`. The `|` separator is safe: dataset ids, roles
and IAM members never contain a pipe.

### Principal → access field mapping

`google_bigquery_dataset_access` takes the principal in one of several typed
fields. `local.access_entries` routes each YAML principal to exactly one:

| YAML principal prefix              | access field     |
| ---------------------------------- | ---------------- |
| `user:` , `serviceAccount:`        | `user_by_email`  |
| `group:`                           | `group_by_email` |
| `domain:`                          | `domain`         |
| `allAuthenticatedUsers`            | `special_group`  |
| `projectOwner/Editor/Viewer:`      | `special_group`  |
| anything else (`allUsers`, `principal://`, `principalSet://`, …) | `iam_member` |

Typed fields are preferred because BigQuery stores users/groups/domains/service
accounts natively in them; using the generic `iam_member` for those would cause
a permanent plan diff as the API normalises the value back to the typed field.

### Validation

A `lifecycle.precondition` validates every principal against the recognised IAM
member prefixes plus `allUsers` / `allAuthenticatedUsers`, failing the plan
early with a clear message rather than letting the API reject it.

## Testing

Tests use Terraform's native framework (`*.tftest.hcl`) with a
`mock_provider "google" {}`, so the whole suite runs `plan` with **no GCP
credentials and no API calls**.

```bash
terraform init   # installs the google provider (needed for its schema)
terraform test
```

Coverage in `tests/bindings.tftest.hcl`:

- YAML flattens to the right count and the dataset/role are set correctly.
- Every principal type maps to the correct access field (`tests/fixtures/types.yaml`).
- Inline `bindings` variable works.
- Duplicate principals are collapsed.
- Empty input creates nothing.
- `datasets` output is sorted.
- An unprefixed member is rejected by the precondition (`expect_failures`).

> The mock suite verifies the flatten/mapping logic only. It **cannot** observe
> the apply-time property that motivates this branch (views being preserved) —
> that is real-API behaviour, not plan output.

Requires Terraform `>= 1.7` for `mock_provider`. A pinned modern binary can be
kept under `.tools/` (git-ignored) if the system Terraform is older.

## Conventions / gotchas

- Keep `for_each` keys stable: the `"|"`-joined composite keys are part of the
  resource addresses, so changing the separator or key format forces resource
  re-creation.
- `terraform fmt` must pass; run it before committing.
- When `project_id` is null the provider's project is used.
- Do **not** combine this module with the `access` field on
  `google_bigquery_dataset` (or `google_bigquery_dataset_access` elsewhere) for
  the *same* dataset — they will fight over the access list.
- Many `google_bigquery_dataset_access` resources on the same dataset each
  read-modify-write its `access` array; the provider serialises them per
  dataset, so large datasets simply apply sequentially.
