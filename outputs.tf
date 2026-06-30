output "access_bindings" {
  description = "Map of created google_bigquery_dataset_access resources, keyed by \"<dataset>|<role>|<principal>\"."
  value = {
    for k, v in google_bigquery_dataset_access.this :
    k => {
      dataset_id     = v.dataset_id
      role           = v.role
      user_by_email  = v.user_by_email
      group_by_email = v.group_by_email
      domain         = v.domain
      special_group  = v.special_group
      iam_member     = v.iam_member
    }
  }
}

output "binding_count" {
  description = "Total number of dataset access grants managed by this module."
  value       = length(google_bigquery_dataset_access.this)
}

output "datasets" {
  description = "Sorted list of dataset ids referenced in the bindings input."
  value       = sort(keys(local.raw_bindings))
}
