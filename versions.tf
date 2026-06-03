terraform {
  # >= 1.7.0 is required for the `mock_provider` blocks used by the test suite
  # (tests/*.tftest.hcl). The module resources themselves work on >= 1.3.0.
  required_version = ">= 1.7.0"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 4.40, < 7.0"
    }
  }
}
