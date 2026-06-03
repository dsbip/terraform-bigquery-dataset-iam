locals {
  # Source of truth: decode the YAML file when provided, otherwise use the
  # inline `bindings` variable. Both share the shape:
  #   map(dataset => map(role => list(principal)))
  raw_bindings = var.bindings_file != null ? yamldecode(file(var.bindings_file)) : var.bindings

  # Flatten the nested structure into one record per (dataset, role, principal).
  # `flatten` collapses the triple-nested comprehension into a flat list.
  flattened = flatten([
    for dataset, roles in local.raw_bindings : [
      for role, principals in roles : [
        # distinct() collapses duplicate principals listed under the same role
        # so the member map below never produces a duplicate key.
        for principal in distinct(principals) : {
          dataset   = dataset
          role      = role
          principal = principal
        }
      ]
    ]
  ])

  # Keyed map for the non-authoritative (member) strategy. One entry per
  # principal. The "|" separator is safe because dataset ids, roles and IAM
  # members never contain it.
  members_map = {
    for b in local.flattened :
    "${b.dataset}|${b.role}|${b.principal}" => b
  }

  # Keyed map for the authoritative (binding) strategy. One entry per
  # (dataset, role), with all principals collected into a single list. Built by
  # grouping the flattened records so that empty input simply yields {} (no
  # reliance on merge() with zero arguments). Roles never contain "|", so
  # splitting the key back into dataset/role is unambiguous.
  binding_pairs = {
    for key in distinct([for b in local.flattened : "${b.dataset}|${b.role}"]) :
    key => {
      dataset = split("|", key)[0]
      role    = split("|", key)[1]
      members = distinct([for b in local.flattened : b.principal if "${b.dataset}|${b.role}" == key])
    }
  }

  # Recognised IAM member prefixes plus the two special "all" identities, used
  # to give a clear error early instead of a confusing API rejection.
  _valid_member = "^((user|group|serviceAccount|domain|principal|principalSet|principalHierarchy|projectOwner|projectEditor|projectViewer):.+|allUsers|allAuthenticatedUsers)$"
}

resource "google_bigquery_dataset_iam_member" "this" {
  for_each = var.authoritative ? {} : local.members_map

  project    = var.project_id
  dataset_id = each.value.dataset
  role       = each.value.role
  member     = each.value.principal

  lifecycle {
    precondition {
      condition     = can(regex(local._valid_member, each.value.principal))
      error_message = "Invalid IAM member '${each.value.principal}' for role '${each.value.role}' on dataset '${each.value.dataset}'. Members must be prefixed (e.g. user:, group:, serviceAccount:, domain:) or be allUsers/allAuthenticatedUsers."
    }
  }
}

resource "google_bigquery_dataset_iam_binding" "this" {
  for_each = var.authoritative ? local.binding_pairs : {}

  project    = var.project_id
  dataset_id = each.value.dataset
  role       = each.value.role
  members    = each.value.members

  lifecycle {
    precondition {
      condition     = alltrue([for m in each.value.members : can(regex(local._valid_member, m))])
      error_message = "Invalid IAM member in role '${each.value.role}' on dataset '${each.value.dataset}'. Members must be prefixed (e.g. user:, group:, serviceAccount:, domain:) or be allUsers/allAuthenticatedUsers."
    }
  }
}
