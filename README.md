# terraform-bigquery-dataset-iam (v2)

Terraform module that binds IAM roles to principals on **BigQuery datasets**
from a single YAML file.

> **You are on the `v2` branch.** It uses `google_bigquery_dataset_access` and
> **preserves** existing authorized views, authorized datasets and authorized
> routines on the dataset. The `main` branch (v1) uses the
> `google_bigquery_dataset_iam_*` resources, which **strip authorized views**.
> Use `v2` unless you specifically need v1's authoritative-per-role mode and your
> datasets have no authorized views. See [why](#main-v1-vs-v2).

```yaml
# bindings.yaml
analytics:
  roles/bigquery.dataViewer:
    - group:data-consumers@example.com
    - user:alice@example.com
  roles/bigquery.dataEditor:
    - serviceAccount:etl-loader@my-project.iam.gserviceaccount.com
```

```hcl
module "bigquery_dataset_iam" {
  source = "github.com/dsbip/terraform-bigquery-dataset-iam?ref=v2"

  project_id    = "my-project"
  bindings_file = "${path.module}/bindings.yaml"
}
```

## `main` (v1) vs `v2`

|                              | `main` (v1)                          | `v2` (this branch)                  |
| ---------------------------- | ------------------------------------ | ----------------------------------- |
| Resource                     | `google_bigquery_dataset_iam_member` / `_iam_binding` | `google_bigquery_dataset_access` |
| Preserves authorized views   | ❌ removes them                       | ✅ preserves them                    |
| Authoritative-per-role mode  | ✅ via `authoritative = true`         | ❌ not offered (unsafe here)         |
| Removes out-of-band IAM grants | only in authoritative mode         | never                               |

BigQuery stores IAM grants and authorized views in the same dataset `access`
list. The `iam_*` resources round-trip that list through an IAM policy, which
cannot represent authorized views — so they delete them. `v2` switches to
`google_bigquery_dataset_access`, which edits the list in place and leaves views
intact.

## Features

- **YAML-driven**: one file describes `dataset -> role -> [principals]`.
- **Authorized-view safe**: existing views/datasets/routines are preserved.
- **Smart principal mapping**: `user:`/`serviceAccount:`/`group:`/`domain:`/
  special groups are routed to BigQuery's typed access fields (no perpetual
  diffs); federated identities fall back to `iam_member`.
- **Inline or file input**: pass a `bindings_file` path or an inline `bindings` map.
- **Fail-fast validation**: malformed principals are caught at plan time.
- **Hermetic tests**: a native `terraform test` suite runs against a mocked
  provider — no GCP credentials required.

## Documentation

- [usage.md](usage.md) — how to use the module (inputs, outputs, examples).
- [CLAUDE.md](CLAUDE.md) — design, repository layout, and contributor notes.
- [examples/](examples/) — a runnable example configuration.

## Requirements

| Name      | Version          |
| --------- | ---------------- |
| terraform | `>= 1.7`         |
| google    | `>= 4.40, < 7.0` |

## Testing

```bash
terraform init
terraform test
```

## License

MIT — see [LICENSE](LICENSE).
