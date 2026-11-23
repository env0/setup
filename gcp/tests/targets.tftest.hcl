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
    "projects/app-prod" = {
      kind         = "project"
      roles        = ["roles/storage.admin", "roles/compute.admin"]
      display_name = "App production"
    }
    "folders/123456" = {
      kind  = "folder"
      roles = ["roles/editor", "organizations/456789/roles/envZeroDeployer"]
    }
    "organizations/456789" = {
      kind  = "organization"
      roles = ["roles/resourcemanager.folderViewer", "roles/iam.securityReviewer", "roles/logging.viewer"]
    }
  }
}

run "creates_one_service_account_per_target_in_the_identity_project" {
  command = plan
  assert {
    condition     = toset(keys(google_service_account.deploy)) == toset(["folders/123456", "organizations/456789", "projects/app-prod"])
    error_message = "one deploy service account per target"
  }
  assert {
    condition     = alltrue([for account in values(google_service_account.deploy) : account.project == "identity-prj"])
    error_message = "every deploy service account lives in the identity project"
  }
}

run "names_each_service_account_after_the_suffix_and_the_target_hash" {
  command = plan
  assert {
    condition     = google_service_account.deploy["projects/app-prod"].account_id == "env-zero-ab12cd-502842"
    error_message = "the account ID is env-zero-<suffix>-<first 6 hex of sha1(target)>"
  }
  assert {
    condition     = alltrue([for account in values(google_service_account.deploy) : length(account.account_id) == 22])
    error_message = "a 6-character suffix gives 22-character account IDs"
  }
}

run "describes_who_created_each_service_account" {
  command = plan
  assert {
    condition     = google_service_account.deploy["projects/app-prod"].description == "created-by=env-zero env-zero-organization=8c5b3f6e-0d1a-4e2b-9f3c-1a2b3c4d5e6f env-zero-setup=5d4c3b2a-1f0e-4d9c-8b7a-6f5e4d3c2b1a target=projects/app-prod"
    error_message = "the description carries created-by, the env zero organization, the setup and the target"
  }
  assert {
    condition     = google_service_account.deploy["projects/app-prod"].display_name == "env zero deploy: App production"
    error_message = "the display name carries the target's name"
  }
  assert {
    condition     = google_service_account.deploy["folders/123456"].display_name == "env zero deploy: folders/123456"
    error_message = "a target without a name shows its key"
  }
}

run "grants_every_role_of_a_project_target_on_the_project" {
  command = plan
  assert {
    condition = {
      for key, grant in google_project_iam_member.deploy : key => [grant.project, grant.role, grant.member]
      } == {
      "projects/app-prod|roles/storage.admin" = ["app-prod", "roles/storage.admin", "serviceAccount:env-zero-ab12cd-502842@identity-prj.iam.gserviceaccount.com"]
      "projects/app-prod|roles/compute.admin" = ["app-prod", "roles/compute.admin", "serviceAccount:env-zero-ab12cd-502842@identity-prj.iam.gserviceaccount.com"]
    }
    error_message = "one project member per role, for the target's own service account"
  }
}

run "grants_every_role_of_a_folder_target_on_the_folder" {
  command = plan
  assert {
    condition = {
      for key, grant in google_folder_iam_member.deploy : key => [grant.folder, grant.role]
      } == {
      "folders/123456|roles/editor"                               = ["folders/123456", "roles/editor"]
      "folders/123456|organizations/456789/roles/envZeroDeployer" = ["folders/123456", "organizations/456789/roles/envZeroDeployer"]
    }
    error_message = "one folder member per role, custom organization roles included"
  }
  assert {
    condition = alltrue([
      for grant in values(google_folder_iam_member.deploy) :
      grant.member == "serviceAccount:env-zero-ab12cd-${substr(sha1("folders/123456"), 0, 6)}@identity-prj.iam.gserviceaccount.com"
    ])
    error_message = "the folder's roles go to the folder's service account"
  }
}

run "grants_every_role_of_an_organization_target_on_the_organization" {
  command = plan
  assert {
    condition = {
      for key, grant in google_organization_iam_member.deploy : key => [grant.org_id, grant.role]
      } == {
      "organizations/456789|roles/resourcemanager.folderViewer" = ["456789", "roles/resourcemanager.folderViewer"]
      "organizations/456789|roles/iam.securityReviewer"         = ["456789", "roles/iam.securityReviewer"]
      "organizations/456789|roles/logging.viewer"               = ["456789", "roles/logging.viewer"]
    }
    error_message = "one organization member per role, on the organization number"
  }
}

run "applies_and_returns_the_outputs" {
  command = apply
  assert {
    condition     = toset(keys(output.service_account_emails)) == toset(["folders/123456", "organizations/456789", "projects/app-prod"])
    error_message = "service_account_emails holds every target"
  }
  assert {
    condition     = output.service_account_emails["projects/app-prod"] == google_service_account.deploy["projects/app-prod"].email
    error_message = "service_account_emails gives each target its service account's email"
  }
  assert {
    condition     = output.workload_identity_provider == "projects/123456789012/locations/global/workloadIdentityPools/env-zero/providers/env-zero-8c5b3f6e"
    error_message = "workload_identity_provider is env zero's provider"
  }
  assert {
    condition     = output.identity_project_number == "123456789012"
    error_message = "identity_project_number comes from the provider's name"
  }
  assert {
    condition     = output.read_service_account_email == null && output.cloudquery_project_number == null
    error_message = "no read outputs without read access"
  }
}

run "removing_a_role_removes_only_its_member" {
  command = apply
  variables {
    targets = {
      "projects/app-prod" = {
        kind         = "project"
        roles        = ["roles/storage.admin"]
        display_name = "App production"
      }
      "folders/123456" = {
        kind  = "folder"
        roles = ["roles/editor", "organizations/456789/roles/envZeroDeployer"]
      }
      "organizations/456789" = {
        kind  = "organization"
        roles = ["roles/resourcemanager.folderViewer", "roles/iam.securityReviewer", "roles/logging.viewer"]
      }
    }
  }
  assert {
    condition     = toset(keys(google_project_iam_member.deploy)) == toset(["projects/app-prod|roles/storage.admin"])
    error_message = "the dropped role's member goes, the other stays"
  }
}

run "removing_a_target_removes_its_service_account_and_members" {
  command = apply
  variables {
    targets = {
      "projects/app-prod" = {
        kind  = "project"
        roles = ["roles/storage.admin"]
      }
    }
  }
  assert {
    condition = (
      toset(keys(google_service_account.deploy)) == toset(["projects/app-prod"]) &&
      length(google_folder_iam_member.deploy) == 0 &&
      length(google_organization_iam_member.deploy) == 0 &&
      toset(keys(output.service_account_emails)) == toset(["projects/app-prod"])
    )
    error_message = "a dropped target loses its service account, its members and its output"
  }
}

run "refuses_a_kind_that_disagrees_with_the_key" {
  command = plan
  variables {
    targets = { "projects/app-prod" = { kind = "folder", roles = ["roles/editor"] } }
  }
  expect_failures = [var.targets]
}

run "refuses_an_unknown_kind" {
  command = plan
  variables {
    targets = { "projects/app-prod" = { kind = "projects", roles = ["roles/editor"] } }
  }
  expect_failures = [var.targets]
}

run "refuses_a_malformed_target_key" {
  command = plan
  variables {
    targets = { "project/app-prod" = { kind = "project", roles = ["roles/editor"] } }
  }
  expect_failures = [var.targets]
}

run "refuses_a_project_id_google_would_refuse" {
  command = plan
  variables {
    targets = { "projects/App-Prod" = { kind = "project", roles = ["roles/editor"] } }
  }
  expect_failures = [var.targets]
}

run "refuses_a_role_without_its_prefix" {
  command = plan
  variables {
    targets = { "projects/app-prod" = { kind = "project", roles = ["storage.admin"] } }
  }
  expect_failures = [var.targets]
}

run "refuses_a_malformed_custom_role" {
  command = plan
  variables {
    targets = { "projects/app-prod" = { kind = "project", roles = ["folders/123456/roles/deployer"] } }
  }
  expect_failures = [var.targets]
}

run "refuses_a_target_without_roles" {
  command = plan
  variables {
    targets = { "projects/app-prod" = { kind = "project", roles = [] } }
  }
  expect_failures = [var.targets]
}

run "refuses_a_repeated_role" {
  command = plan
  variables {
    targets = { "projects/app-prod" = { kind = "project", roles = ["roles/editor", "roles/editor"] } }
  }
  expect_failures = [var.targets]
}

run "refuses_more_than_20_roles_on_a_target" {
  command = plan
  variables {
    targets = { "projects/app-prod" = { kind = "project", roles = [for n in range(21) : "roles/custom.role${n}"] } }
  }
  expect_failures = [var.targets]
}

run "refuses_two_targets_whose_names_would_collide" {
  command = plan
  variables {
    targets = {
      "folders/5874" = { kind = "folder", roles = ["roles/editor"] }
      "folders/7339" = { kind = "folder", roles = ["roles/editor"] }
    }
  }
  expect_failures = [var.targets]
}

run "refuses_a_setup_with_neither_targets_nor_read_access" {
  command = plan
  variables {
    targets = {}
  }
  expect_failures = [output.service_account_emails]
}
