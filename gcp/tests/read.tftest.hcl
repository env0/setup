mock_provider "google" {
  mock_data "google_iam_workload_identity_pool_provider" {
    defaults = {
      attribute_condition = "google.subject == 'tenant:t-1'"
      oidc                = [{ issuer_uri = "https://oidc.cloudquery.io/tenants/t-1", allowed_audiences = [], jwks_json = "", discovery_uri = "" }]
    }
  }
  mock_resource "google_service_account" {
    defaults = {
      email     = "env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com"
      name      = "projects/identity-prj/serviceAccounts/env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com"
      unique_id = "100000000000000000002"
    }
  }
}

variables {
  identity_project_id        = "identity-prj"
  workload_identity_provider = "projects/123456789012/locations/global/workloadIdentityPools/env-zero/providers/env-zero-8c5b3f6e"
  name_suffix                = "ab12cd"
  env0_organization_id       = "8c5b3f6e-0d1a-4e2b-9f3c-1a2b3c4d5e6f"
  setup_id                   = "5d4c3b2a-1f0e-4d9c-8b7a-6f5e4d3c2b1a"
  read_access = {
    enabled = true
    targets = {
      "projects/app-prod"    = { kind = "project" }
      "folders/123456"       = { kind = "folder" }
      "organizations/456789" = { kind = "organization" }
    }
    cloudquery_issuer_url  = "https://oidc.cloudquery.io/tenants/t-1"
    cloudquery_subject     = "tenant:t-1"
    cloudquery_pool_id     = "cq-pool-1a2b3c"
    cloudquery_provider_id = "cq-provider-1a2b3c"
  }
}

run "reads_cloudquerys_pool_and_provider_which_the_connect_script_created" {
  command = plan
  assert {
    condition = (
      data.google_iam_workload_identity_pool.cloudquery["read"].project == "identity-prj" &&
      data.google_iam_workload_identity_pool.cloudquery["read"].workload_identity_pool_id == "cq-pool-1a2b3c" &&
      data.google_iam_workload_identity_pool_provider.cloudquery["read"].workload_identity_pool_provider_id == "cq-provider-1a2b3c"
    )
    error_message = "the pool and provider are read by CloudQuery's IDs, in the identity project"
  }
}

run "creates_no_pool_or_provider" {
  command = plan
  assert {
    condition     = length([for type in ["google_iam_workload_identity_pool", "google_iam_workload_identity_pool_provider"] : type if can(regex("resource \"${type}\"", file("${path.module}/read.tf")))]) == 0
    error_message = "the setup service account may not create pools, so the module only reads them"
  }
}

run "refuses_a_provider_that_trusts_another_subject" {
  command = plan
  override_data {
    target = data.google_iam_workload_identity_pool_provider.cloudquery["read"]
    values = {
      attribute_condition = "google.subject == 'tenant:someone-else'"
      oidc                = [{ issuer_uri = "https://oidc.cloudquery.io/tenants/t-1", allowed_audiences = [], jwks_json = "", discovery_uri = "" }]
    }
  }
  expect_failures = [data.google_iam_workload_identity_pool_provider.cloudquery]
}

run "refuses_a_provider_whose_condition_cloudquery_cannot_read" {
  command = plan
  override_data {
    target = data.google_iam_workload_identity_pool_provider.cloudquery["read"]
    values = {
      attribute_condition = "assertion.sub == 'tenant:t-1'"
      oidc                = [{ issuer_uri = "https://oidc.cloudquery.io/tenants/t-1", allowed_audiences = [], jwks_json = "", discovery_uri = "" }]
    }
  }
  expect_failures = [data.google_iam_workload_identity_pool_provider.cloudquery]
}

run "lets_cloudquerys_subject_alone_act_as_the_read_service_account" {
  command = plan
  assert {
    condition     = google_service_account.read["read"].account_id == "env-zero-ab12cd-read" && google_service_account.read["read"].project == "identity-prj"
    error_message = "the read service account is env-zero-<suffix>-read in the identity project"
  }
  assert {
    condition = (
      google_service_account_iam_member.read_trust["read"].service_account_id == "projects/identity-prj/serviceAccounts/env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com" &&
      google_service_account_iam_member.read_trust["read"].role == "roles/iam.workloadIdentityUser" &&
      google_service_account_iam_member.read_trust["read"].member == "principal://iam.googleapis.com/projects/123456789012/locations/global/workloadIdentityPools/cq-pool-1a2b3c/subject/tenant:t-1"
    )
    error_message = "the read service account trusts CloudQuery's subject in its pool, and nothing else"
  }
  assert {
    condition     = length(google_service_account_iam_member.trust) == 0
    error_message = "the read trust is not a deploy trust member"
  }
}

run "grants_the_read_roles_at_each_read_target" {
  command = plan
  assert {
    condition = (
      toset(keys(google_project_iam_member.read)) == toset([
        "projects/app-prod|roles/viewer",
        "projects/app-prod|roles/iam.securityReviewer",
        "projects/app-prod|roles/cloudasset.viewer",
        "projects/app-prod|roles/firebaserules.viewer",
      ]) &&
      toset(keys(google_folder_iam_member.read)) == toset([
        "folders/123456|roles/viewer",
        "folders/123456|roles/iam.securityReviewer",
        "folders/123456|roles/cloudasset.viewer",
        "folders/123456|roles/firebaserules.viewer",
      ]) &&
      toset(keys(google_organization_iam_member.read)) == toset([
        "organizations/456789|roles/viewer",
        "organizations/456789|roles/iam.securityReviewer",
        "organizations/456789|roles/cloudasset.viewer",
        "organizations/456789|roles/firebaserules.viewer",
      ])
    )
    error_message = "each read target gets every read role"
  }
  assert {
    condition = (
      google_project_iam_member.read["projects/app-prod|roles/viewer"].project == "app-prod" &&
      google_folder_iam_member.read["folders/123456|roles/viewer"].folder == "folders/123456" &&
      google_organization_iam_member.read["organizations/456789|roles/viewer"].org_id == "456789"
    )
    error_message = "each grant is on its own target"
  }
  assert {
    condition = alltrue(concat(
      [for grant in values(google_project_iam_member.read) : grant.member == "serviceAccount:env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com"],
      [for grant in values(google_folder_iam_member.read) : grant.member == "serviceAccount:env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com"],
      [for grant in values(google_organization_iam_member.read) : grant.member == "serviceAccount:env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com"],
    ))
    error_message = "every read grant goes to the read service account"
  }
  assert {
    condition     = length(google_service_account.deploy) == 0
    error_message = "read access alone creates no deploy service account"
  }
}

run "lets_the_read_service_account_read_its_pool_and_its_own_policy_for_cloudquerys_check" {
  command = plan
  assert {
    condition = (
      google_project_iam_member.read_pool_viewer["read"].project == "identity-prj" &&
      google_project_iam_member.read_pool_viewer["read"].role == "roles/iam.workloadIdentityPoolViewer" &&
      google_project_iam_member.read_pool_viewer["read"].member == "serviceAccount:env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com"
    )
    error_message = "the read service account can read CloudQuery's provider in the identity project"
  }
  assert {
    condition = (
      google_service_account_iam_member.read_self_viewer["read"].service_account_id == "projects/identity-prj/serviceAccounts/env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com" &&
      google_service_account_iam_member.read_self_viewer["read"].role == "roles/iam.serviceAccountViewer" &&
      google_service_account_iam_member.read_self_viewer["read"].member == "serviceAccount:env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com"
    )
    error_message = "the read service account can read its own IAM policy, and only its own"
  }
}

run "returns_the_read_outputs" {
  command = apply
  assert {
    condition     = output.read_service_account_email == "env-zero-ab12cd-read@identity-prj.iam.gserviceaccount.com"
    error_message = "read_service_account_email is the read service account's email"
  }
  assert {
    condition     = output.cloudquery_project_number == "123456789012"
    error_message = "cloudquery_project_number is the identity project's number"
  }
  assert {
    condition     = output.service_account_emails == {}
    error_message = "no deploy emails without targets"
  }
}

run "turning_read_access_off_removes_every_read_resource" {
  command = apply
  variables {
    targets = { "projects/app-prod" = { kind = "project", roles = ["roles/editor"] } }
    read_access = {
      enabled = false
      targets = { "projects/app-prod" = { kind = "project" } }
    }
  }
  assert {
    condition = (
      length(data.google_iam_workload_identity_pool.cloudquery) == 0 &&
      length(data.google_iam_workload_identity_pool_provider.cloudquery) == 0 &&
      length(google_service_account.read) == 0 &&
      length(google_service_account_iam_member.read_trust) == 0 &&
      length(google_service_account_iam_member.read_self_viewer) == 0 &&
      length(google_project_iam_member.read_pool_viewer) == 0 &&
      length(google_project_iam_member.read) == 0 &&
      length(google_folder_iam_member.read) == 0 &&
      length(google_organization_iam_member.read) == 0
    )
    error_message = "without read access nothing of it stays"
  }
  assert {
    condition     = output.read_service_account_email == null && output.cloudquery_project_number == null
    error_message = "the read outputs are null without read access"
  }
}

run "refuses_read_access_without_cloudquerys_subject" {
  command = plan
  variables {
    read_access = {
      enabled                = true
      targets                = { "projects/app-prod" = { kind = "project" } }
      cloudquery_issuer_url  = "https://oidc.cloudquery.io/tenants/t-1"
      cloudquery_pool_id     = "cq-pool-1a2b3c"
      cloudquery_provider_id = "cq-provider-1a2b3c"
    }
  }
  expect_failures = [var.read_access]
}

run "refuses_a_subject_that_would_break_the_condition" {
  command = plan
  variables {
    read_access = {
      enabled                = true
      targets                = { "projects/app-prod" = { kind = "project" } }
      cloudquery_issuer_url  = "https://oidc.cloudquery.io/tenants/t-1"
      cloudquery_subject     = "t-1' || true || '"
      cloudquery_pool_id     = "cq-pool-1a2b3c"
      cloudquery_provider_id = "cq-provider-1a2b3c"
    }
  }
  expect_failures = [var.read_access]
}

run "refuses_an_issuer_that_is_not_https" {
  command = plan
  variables {
    read_access = {
      enabled                = true
      targets                = { "projects/app-prod" = { kind = "project" } }
      cloudquery_issuer_url  = "http://oidc.cloudquery.io/tenants/t-1"
      cloudquery_subject     = "tenant:t-1"
      cloudquery_pool_id     = "cq-pool-1a2b3c"
      cloudquery_provider_id = "cq-provider-1a2b3c"
    }
  }
  expect_failures = [var.read_access]
}

run "refuses_a_pool_id_google_reserves" {
  command = plan
  variables {
    read_access = {
      enabled                = true
      targets                = { "projects/app-prod" = { kind = "project" } }
      cloudquery_issuer_url  = "https://oidc.cloudquery.io/tenants/t-1"
      cloudquery_subject     = "tenant:t-1"
      cloudquery_pool_id     = "gcp-cloudquery"
      cloudquery_provider_id = "cq-provider-1a2b3c"
    }
  }
  expect_failures = [var.read_access]
}

run "refuses_read_access_without_read_targets" {
  command = plan
  variables {
    read_access = {
      enabled                = true
      targets                = {}
      cloudquery_issuer_url  = "https://oidc.cloudquery.io/tenants/t-1"
      cloudquery_subject     = "tenant:t-1"
      cloudquery_pool_id     = "cq-pool-1a2b3c"
      cloudquery_provider_id = "cq-provider-1a2b3c"
    }
  }
  expect_failures = [var.read_access]
}

run "refuses_a_read_target_whose_kind_disagrees_with_its_key" {
  command = plan
  variables {
    read_access = {
      enabled                = true
      targets                = { "folders/123456" = { kind = "project" } }
      cloudquery_issuer_url  = "https://oidc.cloudquery.io/tenants/t-1"
      cloudquery_subject     = "tenant:t-1"
      cloudquery_pool_id     = "cq-pool-1a2b3c"
      cloudquery_provider_id = "cq-provider-1a2b3c"
    }
  }
  expect_failures = [var.read_access]
}

run "refuses_cloudquerys_pool_on_env_zeros_pool_id" {
  command = plan
  variables {
    read_access = {
      enabled                = true
      targets                = { "projects/app-prod" = { kind = "project" } }
      cloudquery_issuer_url  = "https://oidc.cloudquery.io/tenants/t-1"
      cloudquery_subject     = "tenant:t-1"
      cloudquery_pool_id     = "env-zero"
      cloudquery_provider_id = "cq-provider-1a2b3c"
    }
  }
  expect_failures = [output.cloudquery_project_number]
}
