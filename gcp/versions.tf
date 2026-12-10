terraform {
  required_version = ">= 1.3"

  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "8.12.0"
    }
  }
}

provider "google" {
  billing_project       = var.identity_project_id
  user_project_override = true

  batching {
    enable_batching = false
  }
}
