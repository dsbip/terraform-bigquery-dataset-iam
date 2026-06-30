locals {
  # Source of truth: decode the YAML file when provided, otherwise use the
  # inline `bindings` variable. Both share the shape:
  #   map(dataset => map(role => list(principal)))
  raw_bindings = var.bindings_file != null ? yamldecode(file(var.bindings_file)) : var.bindings

  # Flatten the nested structure into one record per (dataset, role, principal),
  # de-duplicating principals within a role so the map key below is unique.
  flattened = flatten([
    for dataset, roles in local.raw_bindings : [
      for role, principals in roles : [
        for principal in distinct(principals) : {
          dataset   = dataset
          role      = role
          principal = principal
        }
      ]
    ]
  ])

  # Special-group identities and the IAM "convenience" project members map onto
  # BigQuery's `special_group` access type.
  special_group_map = {
    "projectOwner"  = "projectOwners"
    "projectEditor" = "projectWriters"
    "projectViewer" = "projectReaders"
  }

  # Parse each principal into its IAM prefix and the remainder. `rest` re-joins
  # on ":" so federated members (principal://…, principalSet://…) survive intact.
  parsed = [
    for b in local.flattened : {
      dataset   = b.dataset
      role      = b.role
      principal = b.principal
      prefix    = split(":", b.principal)[0]
      rest      = length(split(":", b.principal)) > 1 ? join(":", slice(split(":", b.principal), 1, length(split(":", b.principal)))) : ""
    }
  ]

  # Map every (dataset, role, principal) onto exactly one google_bigquery_dataset_access
  # principal field. user:/serviceAccount:/group:/domain: use the typed fields
  # (which BigQuery stores natively, avoiding perpetual diffs); special groups use
  # `special_group`; anything else (allUsers, principal://, principalSet://, …)
  # falls back to the generic `iam_member` field.
  access_entries = {
    for p in local.parsed :
    "${p.dataset}|${p.role}|${p.principal}" => {
      dataset   = p.dataset
      role      = p.role
      principal = p.principal

      user_by_email  = contains(["user", "serviceAccount"], p.prefix) ? p.rest : null
      group_by_email = p.prefix == "group" ? p.rest : null
      domain         = p.prefix == "domain" ? p.rest : null
      special_group = (
        p.principal == "allAuthenticatedUsers" ? "allAuthenticatedUsers" :
        contains(keys(local.special_group_map), p.prefix) ? local.special_group_map[p.prefix] :
        null
      )
      iam_member = (
        contains(["user", "serviceAccount", "group", "domain"], p.prefix) ||
        contains(keys(local.special_group_map), p.prefix) ||
        p.principal == "allAuthenticatedUsers"
      ) ? null : p.principal
    }
  }

  # Recognised IAM member prefixes plus the special "all" identities, used to give
  # a clear error early instead of a confusing API rejection.
  _valid_member = "^((user|group|serviceAccount|domain|principal|principalSet|principalHierarchy|projectOwner|projectEditor|projectViewer):.+|allUsers|allAuthenticatedUsers)$"
}

# google_bigquery_dataset_access is non-authoritative and grants a single entity
# at a time. Unlike the google_bigquery_dataset_iam_* resources, it preserves the
# rest of the dataset's access list — including authorized views, authorized
# datasets and authorized routines — rather than stripping them.
resource "google_bigquery_dataset_access" "this" {
  for_each = local.access_entries

  project    = var.project_id
  dataset_id = each.value.dataset
  role       = each.value.role

  user_by_email  = each.value.user_by_email
  group_by_email = each.value.group_by_email
  domain         = each.value.domain
  special_group  = each.value.special_group
  iam_member     = each.value.iam_member

  lifecycle {
    precondition {
      condition     = can(regex(local._valid_member, each.value.principal))
      error_message = "Invalid IAM member '${each.value.principal}' for role '${each.value.role}' on dataset '${each.value.dataset}'. Members must be prefixed (e.g. user:, group:, serviceAccount:, domain:) or be allUsers/allAuthenticatedUsers."
    }
  }
}
