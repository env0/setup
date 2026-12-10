mock_provider "google" {
  mock_data "google_iam_workload_identity_pool_provider" {
    defaults = {
      attribute_condition = "google.subject == 'tenant:t-1'"
      oidc                = [{ issuer_uri = "https://oidc.cloudquery.io/tenants/t-1", allowed_audiences = [], jwks_json = "", discovery_uri = "" }]
    }
  }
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
    "projects/app-prod" = { kind = "project", roles = ["roles/editor"] }
  }
}

run "takes_90_targets" {
  command = plan
  variables {
    targets = { for n in range(90) : "folders/${100000 + n}" => { kind = "folder", roles = ["roles/editor"] } }
  }
  assert {
    condition     = length(google_service_account.deploy) == 90 && length(google_folder_iam_member.deploy) == 90
    error_message = "90 targets give 90 service accounts"
  }
}

run "refuses_91_targets" {
  command = plan
  variables {
    targets = { for n in range(91) : "folders/${100000 + n}" => { kind = "folder", roles = ["roles/editor"] } }
  }
  expect_failures = [var.targets]
}

run "takes_1500_projects_on_one_service_account" {
  command = plan
  variables {
    deploy_project_ids_by_target = {
      "projects/app-prod" = concat([for n in range(1000) : format("00000000-0000-4000-8000-%012d", n)], [for n in range(1000, 1500) : format("00000000-0000-4000-8000-%012d", n)])
    }
  }
  assert {
    condition     = length(google_service_account_iam_member.trust) == 1500
    error_message = "1,500 projects give 1,500 trust members"
  }
}

run "refuses_1501_projects_on_one_service_account" {
  command = plan
  variables {
    deploy_project_ids_by_target = {
      "projects/app-prod" = concat([for n in range(1000) : format("00000000-0000-4000-8000-%012d", n)], [for n in range(1000, 1501) : format("00000000-0000-4000-8000-%012d", n)])
    }
  }
  expect_failures = [var.deploy_project_ids_by_target]
}

run "keeps_every_account_id_within_30_characters_at_the_longest_suffix" {
  command = plan
  variables {
    name_suffix = "abcdefgh123456"
    read_access = {
      enabled                = true
      targets                = { "projects/app-prod" = { kind = "project" } }
      cloudquery_issuer_url  = "https://oidc.cloudquery.io/tenants/t-1"
      cloudquery_subject     = "tenant:t-1"
      cloudquery_pool_id     = "cq-pool-1a2b3c"
      cloudquery_provider_id = "cq-provider-1a2b3c"
    }
  }
  assert {
    condition = (
      length(google_service_account.deploy["projects/app-prod"].account_id) == 30 &&
      length(google_service_account.read["read"].account_id) == 28
    )
    error_message = "a 14-character suffix gives a 30-character deploy account ID and a 28-character read one"
  }
}

run "refuses_a_suffix_that_would_pass_30_characters" {
  command = plan
  variables {
    name_suffix = "abcdefgh1234567"
  }
  expect_failures = [var.name_suffix]
}

run "refuses_a_suffix_google_would_refuse" {
  command = plan
  variables {
    name_suffix = "AB-12"
  }
  expect_failures = [var.name_suffix]
}

run "refuses_an_empty_suffix" {
  command = plan
  variables {
    name_suffix = ""
  }
  expect_failures = [var.name_suffix]
}

run "cuts_a_long_display_name_to_100_characters" {
  command = plan
  variables {
    targets = {
      "projects/app-prod" = { kind = "project", roles = ["roles/editor"], display_name = join("", [for n in range(120) : "x"]) }
    }
  }
  assert {
    condition     = length(google_service_account.deploy["projects/app-prod"].display_name) == 100
    error_message = "the display name stays within Google's 100 characters"
  }
}

run "keeps_the_description_within_256_characters" {
  command = plan
  variables {
    targets = {
      "projects/abcdefghij-abcdefghij-abcdefgh" = { kind = "project", roles = ["roles/editor"] }
    }
  }
  assert {
    condition     = length(google_service_account.deploy["projects/abcdefghij-abcdefghij-abcdefgh"].description) <= 256
    error_message = "the description stays within Google's 256 characters"
  }
}

run "refuses_a_malformed_identity_project" {
  command = plan
  variables {
    identity_project_id = "Identity_Project"
  }
  expect_failures = [var.identity_project_id]
}

run "refuses_a_provider_that_is_not_a_full_name" {
  command = plan
  variables {
    workload_identity_provider = "env-zero/providers/env-zero-8c5b3f6e"
  }
  expect_failures = [var.workload_identity_provider]
}

run "refuses_a_provider_named_by_project_id" {
  command = plan
  variables {
    workload_identity_provider = "projects/identity-prj/locations/global/workloadIdentityPools/env-zero/providers/env-zero-8c5b3f6e"
  }
  expect_failures = [var.workload_identity_provider]
}

run "refuses_a_malformed_env_zero_organization" {
  command = plan
  variables {
    env0_organization_id = "org-1"
  }
  expect_failures = [var.env0_organization_id]
}

run "refuses_a_malformed_setup_id" {
  command = plan
  variables {
    setup_id = "setup-1"
  }
  expect_failures = [var.setup_id]
}
