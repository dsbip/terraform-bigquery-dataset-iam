output "member_bindings" {
  description = "Map of created google_bigquery_dataset_iam_member resources (empty when authoritative = true)."
  value = {
    for k, v in google_bigquery_dataset_iam_member.this :
    k => {
      dataset_id = v.dataset_id
      role       = v.role
      member     = v.member
      etag       = v.etag
    }
  }
}

output "binding_bindings" {
  description = "Map of created google_bigquery_dataset_iam_binding resources (empty when authoritative = false)."
  value = {
    for k, v in google_bigquery_dataset_iam_binding.this :
    k => {
      dataset_id = v.dataset_id
      role       = v.role
      members    = v.members
      etag       = v.etag
    }
  }
}

output "binding_count" {
  description = "Total number of IAM grants managed by this module."
  value       = var.authoritative ? length(google_bigquery_dataset_iam_binding.this) : length(google_bigquery_dataset_iam_member.this)
}

output "datasets" {
  description = "Sorted list of dataset ids referenced in the bindings input."
  value       = sort(keys(local.raw_bindings))
}
