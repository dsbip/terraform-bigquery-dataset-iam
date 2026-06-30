# Native Terraform tests (terraform >= 1.7).
#
# A mocked google provider lets every run execute `plan` with no GCP
# credentials and no real API calls, so the whole suite is hermetic.
#
# Run from the module root:
#   terraform init
#   terraform test
#
# NOTE: these tests verify the flatten/mapping logic only. They cannot observe
# the apply-time behaviour that motivates this module — google_bigquery_dataset_access
# preserving authorized views — because that is real-API behaviour, not plan output.

mock_provider "google" {}

variables {
  project_id = "test-project"
}

# --- Flattening & counts -----------------------------------------------------

run "flattens_yaml_to_access_entries" {
  command = plan

  variables {
    bindings_file = "tests/fixtures/valid.yaml"
  }

  assert {
    condition     = length(google_bigquery_dataset_access.this) == 4
    error_message = "valid.yaml should flatten to 4 (dataset, role, principal) access entries"
  }

  assert {
    condition     = output.binding_count == 4
    error_message = "binding_count output should equal 4"
  }
}

run "dataset_and_role_are_set" {
  command = plan

  variables {
    bindings_file = "tests/fixtures/valid.yaml"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["ds_alpha|roles/bigquery.dataViewer|user:alice@example.com"].dataset_id == "ds_alpha"
    error_message = "Expected ds_alpha as the dataset for alice's grant"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["ds_beta|roles/bigquery.dataOwner|serviceAccount:svc@proj.iam.gserviceaccount.com"].role == "roles/bigquery.dataOwner"
    error_message = "Expected dataOwner role for the service account on ds_beta"
  }
}

# --- Principal -> typed field mapping ---------------------------------------

run "principal_types_map_to_correct_fields" {
  command = plan

  variables {
    bindings_file = "tests/fixtures/types.yaml"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["ds_types|roles/bigquery.dataViewer|user:alice@example.com"].user_by_email == "alice@example.com"
    error_message = "user: should map to user_by_email"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["ds_types|roles/bigquery.dataViewer|serviceAccount:svc@proj.iam.gserviceaccount.com"].user_by_email == "svc@proj.iam.gserviceaccount.com"
    error_message = "serviceAccount: should map to user_by_email (BigQuery stores SAs there)"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["ds_types|roles/bigquery.dataViewer|group:eng@example.com"].group_by_email == "eng@example.com"
    error_message = "group: should map to group_by_email"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["ds_types|roles/bigquery.dataViewer|domain:example.com"].domain == "example.com"
    error_message = "domain: should map to domain"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["ds_types|roles/bigquery.dataViewer|allAuthenticatedUsers"].special_group == "allAuthenticatedUsers"
    error_message = "allAuthenticatedUsers should map to special_group"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["ds_types|roles/bigquery.dataViewer|principalSet://iam.googleapis.com/locations/global/workforcePools/pool/*"].iam_member == "principalSet://iam.googleapis.com/locations/global/workforcePools/pool/*"
    error_message = "Federated principalSet:// should fall back to the generic iam_member field"
  }

  # Exactly one principal field must be set per entry, others null.
  assert {
    condition     = google_bigquery_dataset_access.this["ds_types|roles/bigquery.dataViewer|user:alice@example.com"].group_by_email == null
    error_message = "A user: entry must not also set group_by_email"
  }
}

run "inline_bindings_variable_works" {
  command = plan

  variables {
    bindings = {
      d1 = {
        "roles/bigquery.dataViewer" = ["user:a@example.com", "group:g@example.com"]
      }
    }
  }

  assert {
    condition     = length(google_bigquery_dataset_access.this) == 2
    error_message = "Inline bindings should produce 2 access entries"
  }

  assert {
    condition     = google_bigquery_dataset_access.this["d1|roles/bigquery.dataViewer|group:g@example.com"].group_by_email == "g@example.com"
    error_message = "Inline group binding should map to group_by_email"
  }
}

run "duplicate_principals_are_collapsed" {
  command = plan

  variables {
    bindings = {
      d1 = {
        "roles/bigquery.dataViewer" = ["user:a@example.com", "user:a@example.com"]
      }
    }
  }

  assert {
    condition     = length(google_bigquery_dataset_access.this) == 1
    error_message = "Duplicate principals within a role should be de-duplicated"
  }
}

# --- Edge cases & validation -------------------------------------------------

run "empty_input_creates_nothing" {
  command = plan

  variables {
    bindings_file = "tests/fixtures/empty.yaml"
  }

  assert {
    condition     = length(google_bigquery_dataset_access.this) == 0
    error_message = "Empty input should create no access entries"
  }

  assert {
    condition     = length(output.datasets) == 0
    error_message = "datasets output should be empty for empty input"
  }
}

run "datasets_output_is_sorted" {
  command = plan

  variables {
    bindings_file = "tests/fixtures/valid.yaml"
  }

  assert {
    condition     = output.datasets == tolist(["ds_alpha", "ds_beta"])
    error_message = "datasets output should be the sorted dataset ids"
  }
}

run "unprefixed_member_is_rejected" {
  command = plan

  variables {
    bindings = {
      d1 = {
        "roles/bigquery.dataViewer" = ["alice@example.com"] # missing user:/group: prefix
      }
    }
  }

  expect_failures = [
    google_bigquery_dataset_access.this,
  ]
}
