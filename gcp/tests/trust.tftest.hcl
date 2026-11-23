mock_provider "google" {
  mock_resource "google_service_account" {
    defaults = {
      email     = "env-zero-ab12cd-mock00@identity-prj.iam.gserviceaccount.com"
      name      = "projects/identity-prj/serviceAccounts/env-zero-ab12cd-mock00@identity-prj.iam.gserviceaccount.com"
      unique_id = "100000000000000000001"
    }
  }
}

variables {
  identity_project_id        = "identity-prj"
  workload_identity_provider = "projects/123456789012/locations/global/workloadIdentityPools/env-zero/providers/env-zero-8c5b3f6e"
  name_suffix                = "ab12cd"
  env0_organization_id       = "8c5b3f6e-0d1a-4e2b-9f3c-1a2b3c4d5e6f"
  setup_id                   = "5d4c3b2a-1f0e-4d9c-8b7a-6f5e4d3c2b1a"
  targets = {
    "projects/app-prod"    = { kind = "project", roles = ["roles/editor"] }
    "folders/123456"       = { kind = "folder", roles = ["roles/editor"] }
    "organizations/456789" = { kind = "organization", roles = ["roles/viewer"] }
  }
  deploy_project_ids_by_target = {
    "projects/app-prod" = ["0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f", "9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b"]
    "folders/123456"    = []
  }
}

run "trusts_each_project_with_its_own_member" {
  command = plan
  assert {
    condition = toset(keys(google_service_account_iam_member.trust)) == toset([
      "projects/app-prod|0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f",
      "projects/app-prod|9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b",
    ])
    error_message = "one trust member per (target, project); an empty list and a missing key trust no project"
  }
}

run "trusts_the_project_id_attribute_of_env_zeros_pool" {
  command = plan
  assert {
    condition     = google_service_account_iam_member.trust["projects/app-prod|0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f"].member == "principalSet://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/env-zero/attribute.project_id/0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f"
    error_message = "the member is the principalSet of the env zero project's tokens in env zero's pool"
  }
  assert {
    condition     = alltrue([for trust in values(google_service_account_iam_member.trust) : trust.role == "roles/iam.workloadIdentityUser"])
    error_message = "trust is roles/iam.workloadIdentityUser"
  }
  assert {
    condition     = google_service_account_iam_member.trust["projects/app-prod|0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f"].service_account_id == "projects/identity-prj/serviceAccounts/env-zero-ab12cd-502842@identity-prj.iam.gserviceaccount.com"
    error_message = "the trust is on the target's own service account"
  }
}

run "trusts_one_project" {
  command = apply
  variables {
    deploy_project_ids_by_target = {
      "folders/123456" = ["0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f"]
    }
  }
  assert {
    condition     = toset(keys(google_service_account_iam_member.trust)) == toset(["folders/123456|0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f"])
    error_message = "the folder's service account trusts the one project"
  }
}

run "adding_a_project_adds_one_member" {
  command = apply
  variables {
    deploy_project_ids_by_target = {
      "folders/123456"       = ["0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f", "9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b"]
      "organizations/456789" = ["9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b"]
    }
  }
  assert {
    condition = toset(keys(google_service_account_iam_member.trust)) == toset([
      "folders/123456|0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f",
      "folders/123456|9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b",
      "organizations/456789|9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b",
    ])
    error_message = "each added (target, project) gets its member"
  }
}

run "removing_a_project_removes_only_its_member" {
  command = apply
  variables {
    deploy_project_ids_by_target = {
      "folders/123456"       = ["9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b"]
      "organizations/456789" = ["9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b"]
    }
  }
  assert {
    condition = toset(keys(google_service_account_iam_member.trust)) == toset([
      "folders/123456|9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b",
      "organizations/456789|9e8d7c6b-5a4f-4e3d-8c2b-1a0f9e8d7c6b",
    ])
    error_message = "the removed project's member goes, the others stay"
  }
}

run "removing_every_project_leaves_the_service_accounts" {
  command = apply
  variables {
    deploy_project_ids_by_target = {}
  }
  assert {
    condition     = length(google_service_account_iam_member.trust) == 0 && length(google_service_account.deploy) == 3
    error_message = "no project trusts the service accounts, which stay"
  }
}

run "refuses_a_project_id_that_is_not_an_env_zero_project" {
  command = plan
  variables {
    deploy_project_ids_by_target = { "projects/app-prod" = ["my-project"] }
  }
  expect_failures = [var.deploy_project_ids_by_target]
}

run "refuses_a_repeated_project" {
  command = plan
  variables {
    deploy_project_ids_by_target = { "projects/app-prod" = ["0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f", "0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f"] }
  }
  expect_failures = [var.deploy_project_ids_by_target]
}

run "refuses_a_malformed_target_key" {
  command = plan
  variables {
    deploy_project_ids_by_target = { "app-prod" = ["0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f"] }
  }
  expect_failures = [var.deploy_project_ids_by_target]
}

run "refuses_projects_for_a_target_it_does_not_hold" {
  command = plan
  variables {
    deploy_project_ids_by_target = { "projects/other-project" = ["0b5f7c2e-4d1a-4c3b-8e9f-1a2b3c4d5e6f"] }
  }
  expect_failures = [output.service_account_emails]
}
