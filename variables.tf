variable "bindings_file" {
  description = <<-EOT
    Path to a YAML file describing the dataset -> role -> principals bindings.
    Mutually exclusive with `bindings`; when set it takes precedence.

    Expected structure:

      <dataset_id>:
        <role>:
          - <principal>
          - <principal>
  EOT
  type        = string
  default     = null
}

variable "bindings" {
  description = <<-EOT
    Inline bindings, used when `bindings_file` is not set. Same shape as the
    decoded YAML: a map of dataset id -> map of role -> list of principals.
  EOT
  type        = map(map(list(string)))
  default     = {}
}

variable "project_id" {
  description = <<-EOT
    Project that owns the BigQuery datasets. When null, the project configured
    on the provider (or inferred from credentials) is used.
  EOT
  type        = string
  default     = null
}
