# terraform-bigquery-dataset-iam

Terraform module that binds IAM roles to principals on **BigQuery datasets**
from a single YAML file.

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
  source = "github.com/dsbip/terraform-bigquery-dataset-iam"

  project_id    = "my-project"
  bindings_file = "${path.module}/bindings.yaml"
  authoritative = false # additive members (default); true = authoritative per-role bindings
}
```

## Features

- **YAML-driven**: one file describes `dataset -> role -> [principals]`.
- **Two strategies**: additive `iam_member` (default, safe) or authoritative
  `iam_binding` via a single `authoritative` flag.
- **Inline or file input**: pass a `bindings_file` path or an inline `bindings` map.
- **Fail-fast validation**: malformed principals are caught at plan time with a
  clear message.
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
