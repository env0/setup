mock_provider "google" {}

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

run "declares_only_non_authoritative_iam_resources" {
  command = plan
  assert {
    condition = length([
      for type in flatten([
        for name in fileset(path.module, "*.tf") :
        regexall("resource\\s+\"(google_[a-z0-9_]+)\"", file("${path.module}/${name}"))
      ]) : type if can(regex("_iam_(binding|policy|audit_config)$", type))
    ]) == 0
    error_message = "every IAM resource is an _iam_member: no _iam_binding or _iam_policy replaces a policy env zero did not write"
  }
  assert {
    condition = toset(flatten([
      for name in fileset(path.module, "*.tf") :
      regexall("resource\\s+\"(google_[a-z0-9_]+_iam_[a-z_]+)\"", file("${path.module}/${name}"))
      ])) == toset([
      "google_project_iam_member",
      "google_folder_iam_member",
      "google_organization_iam_member",
      "google_service_account_iam_member",
    ])
    error_message = "the module declares exactly the four _iam_member types"
  }
  assert {
    condition = length(flatten([
      for name in fileset(path.module, "*.tf") :
      regexall("data\\s+\"google_iam_policy\"", file("${path.module}/${name}"))
    ])) == 0
    error_message = "no google_iam_policy document, which only an authoritative _iam_policy resource takes"
  }
}
