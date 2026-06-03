# Usage

This module binds IAM roles to principals on BigQuery datasets from a YAML
file.

## Prerequisites

- Terraform `>= 1.7` (the resources work on `>= 1.3`; `1.7+` is only needed to
  run the bundled test suite).
- The `hashicorp/google` provider, configured with credentials that can manage
  IAM on the target datasets (e.g. `roles/bigquery.admin` or
  `roles/owner` on the project).
- The BigQuery datasets referenced in the YAML must already exist.

## 1. Describe the bindings in YAML

Create a file (e.g. `bindings.yaml`):

```yaml
analytics:
  roles/bigquery.dataViewer:
    - group:data-consumers@example.com
    - user:alice@example.com
  roles/bigquery.dataEditor:
    - serviceAccount:etl-loader@my-project.iam.gserviceaccount.com

raw_events:
  roles/bigquery.dataOwner:
    - group:data-platform-admins@example.com
```

Rules:

- **Top level** = dataset ids (the dataset's `dataset_id`, not its friendly name).
- **Second level** = roles. Predefined (`roles/bigquery.dataViewer`) or custom
  (`projects/<project>/roles/<id>`).
- **Third level** = a **YAML list** of principals. Each item must start with
  `- ` and carry an IAM prefix:
  - `user:alice@example.com`
  - `group:team@example.com`
  - `serviceAccount:sa@project.iam.gserviceaccount.com`
  - `domain:example.com`
  - or the special `allUsers` / `allAuthenticatedUsers`.

> ⚠️ Do **not** write principals as a bare indented block without dashes —
> YAML would parse it as one multi-line string, not a list.

## 2. Call the module

```hcl
provider "google" {
  project = "my-project"
}

module "bigquery_dataset_iam" {
  source = "github.com/<you>/<repo>" # or a local path / registry ref

  project_id    = "my-project"
  bindings_file = "${path.module}/bindings.yaml"

  # authoritative = false (default) -> additive, safe
  # authoritative = true            -> manages full role membership (destructive)
  authoritative = false
}
```

### Inline alternative (no file)

```hcl
module "bigquery_dataset_iam" {
  source     = "../"
  project_id = "my-project"

  bindings = {
    analytics = {
      "roles/bigquery.dataViewer" = ["user:alice@example.com"]
    }
  }
}
```

## 3. Plan & apply

```bash
terraform init
terraform plan
terraform apply
```

## Inputs

| Name            | Type                            | Default | Description                                                                 |
| --------------- | ------------------------------- | ------- | --------------------------------------------------------------------------- |
| `bindings_file` | `string`                        | `null`  | Path to the YAML file. Takes precedence over `bindings` when set.           |
| `bindings`      | `map(map(list(string)))`        | `{}`    | Inline bindings, used when `bindings_file` is null.                         |
| `project_id`    | `string`                        | `null`  | Project that owns the datasets. Falls back to the provider project if null. |
| `authoritative` | `bool`                          | `false` | `false` = additive members; `true` = authoritative per-role bindings.       |

## Outputs

| Name               | Description                                                              |
| ------------------ | ------------------------------------------------------------------------ |
| `member_bindings`  | Map of created member resources (empty when `authoritative = true`).     |
| `binding_bindings` | Map of created binding resources (empty when `authoritative = false`).   |
| `binding_count`    | Total number of IAM grants managed by the module.                        |
| `datasets`         | Sorted list of dataset ids referenced by the input.                      |

## Member vs. authoritative — which do I want?

| | `authoritative = false` (default) | `authoritative = true` |
| --- | --- | --- |
| Resource | `google_bigquery_dataset_iam_member` | `google_bigquery_dataset_iam_binding` |
| Scope | One principal at a time | Full membership of a (dataset, role) |
| Out-of-band grants | Left untouched | **Removed** on apply |
| Use when | You manage a subset of grants | This module is the single source of truth for those roles |

## Running the tests

```bash
terraform init
terraform test
```

The suite mocks the Google provider, so no GCP credentials are required.

## Common errors

- **`Invalid IAM member '...'`** — a principal is missing its prefix
  (`user:`, `group:`, …) or is not `allUsers`/`allAuthenticatedUsers`.
- **Principals decode as a string, not a list** — you forgot the `- ` list
  markers under the role.
- **`Error 403` / permission denied on apply** — the provider credentials lack
  IAM permissions on the dataset/project.
