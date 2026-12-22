locals {
  read_keys = var.read_access.enabled ? toset(["read"]) : toset([])
  read_roles = [
    "roles/viewer",
    "roles/iam.securityReviewer",
    "roles/cloudasset.viewer",
    "roles/firebaserules.viewer",
  ]

  read_email = one([
    for account in values(google_service_account.read) :
    "${account.account_id}@${account.project}.iam.gserviceaccount.com"
  ])

  read_targets = var.read_access.enabled ? var.read_access.targets : {}

  read_grants = {
    for grant in flatten([
      for target, settings in local.read_targets : [
        for role in local.read_roles : { target = target, kind = settings.kind, role = role }
      ]
    ]) : "${grant.target}|${grant.role}" => grant
  }
}

data "google_iam_workload_identity_pool" "cloudquery" {
  for_each                  = local.read_keys
  project                   = var.identity_project_id
  workload_identity_pool_id = var.read_access.cloudquery_pool_id
}

data "google_iam_workload_identity_pool_provider" "cloudquery" {
  for_each                           = local.read_keys
  project                            = var.identity_project_id
  workload_identity_pool_id          = data.google_iam_workload_identity_pool.cloudquery[each.key].workload_identity_pool_id
  workload_identity_pool_provider_id = var.read_access.cloudquery_provider_id

  lifecycle {
    postcondition {
      condition = (
        self.attribute_condition == "google.subject == '${var.read_access.cloudquery_subject}'" &&
        one(self.oidc[*].issuer_uri) == var.read_access.cloudquery_issuer_url
      )
      error_message = "CloudQuery's provider in the identity project must trust its issuer for its subject alone. Run the connect script with read access again."
    }
  }
}

resource "google_service_account" "read" {
  for_each     = local.read_keys
  project      = var.identity_project_id
  account_id   = "env-zero-${var.name_suffix}-read"
  display_name = "env zero Cloud Compass read"
  description  = "${local.description} for=cloudquery"
}

resource "google_service_account_iam_member" "read_trust" {
  for_each           = local.read_keys
  service_account_id = "projects/${var.identity_project_id}/serviceAccounts/${local.read_email}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "principal://iam.googleapis.com/projects/${local.identity_project_number}/locations/global/workloadIdentityPools/${data.google_iam_workload_identity_pool.cloudquery[each.key].workload_identity_pool_id}/subject/${var.read_access.cloudquery_subject}"
}

resource "google_project_iam_member" "read_pool_viewer" {
  for_each = local.read_keys
  project  = var.identity_project_id
  role     = "roles/iam.workloadIdentityPoolViewer"
  member   = "serviceAccount:${local.read_email}"
}

resource "google_project_iam_member" "read_service_usage_viewer" {
  for_each = local.read_keys
  project  = var.identity_project_id
  role     = "roles/serviceusage.serviceUsageViewer"
  member   = "serviceAccount:${local.read_email}"
}

resource "google_service_account_iam_member" "read_self_viewer" {
  for_each           = local.read_keys
  service_account_id = "projects/${var.identity_project_id}/serviceAccounts/${local.read_email}"
  role               = "roles/iam.serviceAccountViewer"
  member             = "serviceAccount:${local.read_email}"
}

resource "google_project_iam_member" "read" {
  for_each = { for key, grant in local.read_grants : key => grant if grant.kind == "project" }
  project  = trimprefix(each.value.target, "projects/")
  role     = each.value.role
  member   = "serviceAccount:${local.read_email}"
}

resource "google_folder_iam_member" "read" {
  for_each = { for key, grant in local.read_grants : key => grant if grant.kind == "folder" }
  folder   = each.value.target
  role     = each.value.role
  member   = "serviceAccount:${local.read_email}"
}

resource "google_organization_iam_member" "read" {
  for_each = { for key, grant in local.read_grants : key => grant if grant.kind == "organization" }
  org_id   = trimprefix(each.value.target, "organizations/")
  role     = each.value.role
  member   = "serviceAccount:${local.read_email}"
}
