# CLAUDE.md

Project guidance for Claude Code (and humans) working in this repository.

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

The module reads that file, flattens it, and creates one IAM grant per
(dataset, role, principal) — or one authoritative binding per (dataset, role),
depending on configuration.

## Repository layout

| Path                          | Purpose                                                        |
| ----------------------------- | -------------------------------------------------------------- |
| `versions.tf`                 | Required Terraform (`>= 1.7`) and `hashicorp/google` provider. |
| `variables.tf`                | Input variables: `bindings_file`, `bindings`, `project_id`, `authoritative`. |
| `main.tf`                     | Locals (YAML decode + flatten) and the two IAM resources.      |
| `outputs.tf`                  | `member_bindings`, `binding_bindings`, `binding_count`, `datasets`. |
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

> The principals under a role **must** be a YAML list (each item prefixed with
> `- `). A bare indented block (`principal1` / `principal2` with no dashes) is
> parsed by YAML as a single multi-line string, not a list, and will not work.

### Flattening

`local.flattened` turns the triple-nested map into a flat list of
`{ dataset, role, principal }` records via three nested `for` comprehensions
wrapped in `flatten()`. From there:

- `local.members_map` — keyed `"<dataset>|<role>|<principal>"`, one entry per
  principal. Drives the non-authoritative resource.
- `local.binding_pairs` — keyed `"<dataset>|<role>"`, principals collected into
  a `distinct()` list. Drives the authoritative resource. Roles with an empty
  principal list are dropped (an empty `members` list is invalid).

The `|` separator is safe: dataset ids, role names and IAM members never
contain a pipe.

### Resources & strategy

The `authoritative` variable selects exactly one resource via `for_each`
toggling between the real map and `{}`:

- `authoritative = false` (default) → `google_bigquery_dataset_iam_member`
  (additive; leaves out-of-band grants alone). Safer default.
- `authoritative = true` → `google_bigquery_dataset_iam_binding`
  (authoritative per role; **removes** principals not present in the YAML).

Both resources carry a `lifecycle.precondition` that validates every principal
against the recognised IAM member prefixes (`user:`, `group:`,
`serviceAccount:`, `domain:`, `principal:`, `principalSet:`, …) plus
`allUsers` / `allAuthenticatedUsers`, failing the plan early with a clear
message rather than letting the API reject it.

## Testing

Tests use Terraform's native framework (`*.tftest.hcl`) with a
`mock_provider "google" {}`, so the whole suite runs `plan` with **no GCP
credentials and no API calls**.

```bash
terraform init   # installs the google provider (needed for its schema)
terraform test
```

Coverage in `tests/bindings.tftest.hcl`:

- Member strategy flattens the YAML to the right count and key/value shape.
- Inline `bindings` variable works.
- Authoritative strategy groups principals per role and de-duplicates them.
- Empty input creates nothing.
- `datasets` output is sorted.
- An unprefixed member is rejected by the precondition (`expect_failures`).

Requires Terraform `>= 1.7` for `mock_provider`. A pinned modern binary can be
kept under `.tools/` (git-ignored) if the system Terraform is older.

## Conventions / gotchas

- Keep `for_each` keys stable: the `"|"`-joined composite keys are part of the
  resource addresses, so changing the separator or key format forces resource
  re-creation.
- `terraform fmt` must pass; run it before committing.
- When `project_id` is null the provider's project is used — either set the
  variable or configure `project` on the `google` provider.
- Authoritative mode is destructive by design; prefer member mode unless you
  truly own the full role membership.
