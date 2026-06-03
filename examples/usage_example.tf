# Minimal example of consuming the module. From this directory:
#
#   terraform init
#   terraform plan
#
# Requires Google credentials and a real project to actually apply.

provider "google" {
  project = "my-project"
}

module "bigquery_dataset_iam" {
  source = "../"

  project_id    = "my-project"
  bindings_file = "${path.module}/bindings.yaml"
  authoritative = false
}

output "managed_grants" {
  value = module.bigquery_dataset_iam.binding_count
}
