# Native Terraform tests (terraform >= 1.7).
#
# A mocked google provider lets every run execute `plan` with no GCP
# credentials and no real API calls, so the whole suite is hermetic.
#
# Run from the module root:
#   terraform init
#   terraform test

mock_provider "google" {}

variables {
  project_id = "test-project"
}

# --- Member strategy (default, non-authoritative) ---------------------------

run "member_strategy_flattens_yaml" {
  command = plan

  variables {
    bindings_file = "tests/fixtures/valid.yaml"
    authoritative = false
  }

  assert {
    condition     = length(google_bigquery_dataset_iam_member.this) == 4
    error_message = "valid.yaml should flatten to 4 (dataset, role, principal) members"
  }

  assert {
    condition     = length(google_bigquery_dataset_iam_binding.this) == 0
    error_message = "No authoritative bindings should exist in member mode"
  }

  assert {
    condition     = output.binding_count == 4
    error_message = "binding_count output should equal 4"
  }
}

run "member_keys_and_values_are_correct" {
  command = plan

  variables {
    bindings_file = "tests/fixtures/valid.yaml"
  }

  assert {
    condition     = google_bigquery_dataset_iam_member.this["ds_alpha|roles/bigquery.dataViewer|user:alice@example.com"].member == "user:alice@example.com"
    error_message = "Expected alice to be bound under ds_alpha/dataViewer"
  }

  assert {
    condition     = google_bigquery_dataset_iam_member.this["ds_beta|roles/bigquery.dataOwner|serviceAccount:svc@proj.iam.gserviceaccount.com"].role == "roles/bigquery.dataOwner"
    error_message = "Expected the service account to hold dataOwner on ds_beta"
  }

  assert {
    condition     = google_bigquery_dataset_iam_member.this["ds_alpha|roles/bigquery.dataEditor|group:eng@example.com"].dataset_id == "ds_alpha"
    error_message = "Expected eng group on ds_alpha/dataEditor"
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
    condition     = length(google_bigquery_dataset_iam_member.this) == 2
    error_message = "Inline bindings should produce 2 members"
  }

  assert {
    condition     = google_bigquery_dataset_iam_member.this["d1|roles/bigquery.dataViewer|group:g@example.com"].member == "group:g@example.com"
    error_message = "Inline binding member value mismatch"
  }
}

# --- Authoritative strategy --------------------------------------------------

run "authoritative_strategy_groups_by_role" {
  command = plan

  variables {
    bindings_file = "tests/fixtures/valid.yaml"
    authoritative = true
  }

  assert {
    condition     = length(google_bigquery_dataset_iam_binding.this) == 3
    error_message = "valid.yaml should collapse to 3 (dataset, role) bindings"
  }

  assert {
    condition     = length(google_bigquery_dataset_iam_member.this) == 0
    error_message = "No member resources should exist in authoritative mode"
  }

  assert {
    condition     = toset(google_bigquery_dataset_iam_binding.this["ds_alpha|roles/bigquery.dataViewer"].members) == toset(["user:alice@example.com", "user:bob@example.com"])
    error_message = "ds_alpha/dataViewer should bind exactly alice and bob"
  }
}

run "authoritative_dedupes_principals" {
  command = plan

  variables {
    authoritative = true
    bindings = {
      d1 = {
        "roles/bigquery.dataViewer" = ["user:a@example.com", "user:a@example.com"]
      }
    }
  }

  assert {
    condition     = length(google_bigquery_dataset_iam_binding.this["d1|roles/bigquery.dataViewer"].members) == 1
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
    condition     = length(google_bigquery_dataset_iam_member.this) == 0
    error_message = "Empty input should create no member resources"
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
    google_bigquery_dataset_iam_member.this,
  ]
}
