# Usage

This module binds IAM roles to principals on BigQuery datasets from a YAML
file, using `google_bigquery_dataset_access`.

> **This is the `v2` branch.** It **preserves** existing authorized views,
> authorized datasets and authorized routines on the target dataset. (The `main`
> branch / v1 uses `google_bigquery_dataset_iam_*`, which removes authorized
> views — see the README.) Pin it with `?ref=v2`.

## Prerequisites

- Terraform `>= 1.7` (the resource works on `>= 1.3`; `1.7+` is only needed to
  run the bundled test suite).
- The `hashicorp/google` provider, configured with credentials that can manage
  access on the target datasets (e.g. `roles/bigquery.admin`).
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
  source = "github.com/dsbip/terraform-bigquery-dataset-iam?ref=v2"

  project_id    = "my-project"
  bindings_file = "${path.module}/bindings.yaml"
}
```

### Inline alternative (no file)

```hcl
module "bigquery_dataset_iam" {
  source     = "github.com/dsbip/terraform-bigquery-dataset-iam?ref=v2"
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

| Name            | Type                     | Default | Description                                                                 |
| --------------- | ------------------------ | ------- | --------------------------------------------------------------------------- |
| `bindings_file` | `string`                 | `null`  | Path to the YAML file. Takes precedence over `bindings` when set.           |
| `bindings`      | `map(map(list(string)))` | `{}`    | Inline bindings, used when `bindings_file` is null.                         |
| `project_id`    | `string`                 | `null`  | Project that owns the datasets. Falls back to the provider project if null. |

## Outputs

| Name              | Description                                                            |
| ----------------- | --------------------------------------------------------------------- |
| `access_bindings` | Map of created access entries, keyed by `"<dataset>\|<role>\|<principal>"`. |
| `binding_count`   | Total number of access grants managed by the module.                  |
| `datasets`        | Sorted list of dataset ids referenced by the input.                   |

## Behaviour & safety

- **Non-authoritative.** Each (dataset, role, principal) is a separate grant.
  Grants made outside this module — and authorized views/datasets/routines — are
  left untouched. Removing a principal from the YAML removes only that one grant.
- **No authoritative mode.** Unlike v1, there is no flag to make the module own
  the full membership of a role; doing so safely is not possible with the
  access-preserving resource.
- **Do not double-manage a dataset's access.** Don't also set the `access` field
  on `google_bigquery_dataset` (or another `google_bigquery_dataset_access`) for
  the same dataset, or they will fight over the access list.

## Running the tests

```bash
terraform init
terraform test
```

The suite mocks the Google provider, so no GCP credentials are required. It
checks the flatten/mapping logic; it does not (and cannot) exercise the
apply-time view-preservation behaviour.

## Common errors

- **`Invalid IAM member '...'`** — a principal is missing its prefix
  (`user:`, `group:`, …) or is not `allUsers`/`allAuthenticatedUsers`.
- **Principals decode as a string, not a list** — you forgot the `- ` list
  markers under the role.
- **A perpetual diff on a grant** — usually means a principal was routed to
  `iam_member` when BigQuery stores it in a typed field. The module routes
  `user:/serviceAccount:/group:/domain:` to typed fields specifically to avoid
  this; report it if you hit one.
- **`Error 403` / permission denied on apply** — the provider credentials lack
  access-management permissions on the dataset/project.
