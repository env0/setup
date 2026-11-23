locals {
  provider_parts          = regex("^(projects/(\\d+)/locations/global/workloadIdentityPools/([a-z0-9-]+))/providers/[a-z0-9-]+$", var.workload_identity_provider)
  env_zero_pool           = local.provider_parts[0]
  identity_project_number = local.provider_parts[1]
  env_zero_pool_id        = local.provider_parts[2]
  description             = "created-by=env-zero env-zero-organization=${var.env0_organization_id} env-zero-setup=${var.setup_id}"

  deploy_emails = {
    for target, account in google_service_account.deploy :
    target => "${account.account_id}@${account.project}.iam.gserviceaccount.com"
  }

  deploy_grants = {
    for grant in flatten([
      for target, settings in var.targets : [
        for role in settings.roles : { target = target, kind = settings.kind, role = role }
      ]
    ]) : "${grant.target}|${grant.role}" => grant
  }
}

resource "google_service_account" "deploy" {
  for_each     = var.targets
  project      = var.identity_project_id
  account_id   = "env-zero-${var.name_suffix}-${substr(sha1(each.key), 0, 6)}"
  display_name = substr("env zero deploy: ${coalesce(each.value.display_name, each.key)}", 0, 100)
  description  = "${local.description} target=${each.key}"
}

resource "google_project_iam_member" "deploy" {
  for_each = { for key, grant in local.deploy_grants : key => grant if grant.kind == "project" }
  project  = trimprefix(each.value.target, "projects/")
  role     = each.value.role
  member   = "serviceAccount:${local.deploy_emails[each.value.target]}"
}

resource "google_folder_iam_member" "deploy" {
  for_each = { for key, grant in local.deploy_grants : key => grant if grant.kind == "folder" }
  folder   = each.value.target
  role     = each.value.role
  member   = "serviceAccount:${local.deploy_emails[each.value.target]}"
}

resource "google_organization_iam_member" "deploy" {
  for_each = { for key, grant in local.deploy_grants : key => grant if grant.kind == "organization" }
  org_id   = trimprefix(each.value.target, "organizations/")
  role     = each.value.role
  member   = "serviceAccount:${local.deploy_emails[each.value.target]}"
}
