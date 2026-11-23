locals {
  trust = {
    for pair in flatten([
      for target in keys(var.targets) : [
        for project_id in lookup(var.deploy_project_ids_by_target, target, []) : { target = target, project_id = project_id }
      ]
    ]) : "${pair.target}|${pair.project_id}" => pair
  }
}

resource "google_service_account_iam_member" "trust" {
  for_each           = local.trust
  service_account_id = "projects/${var.identity_project_id}/serviceAccounts/${local.deploy_emails[each.value.target]}"
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${local.env_zero_pool}/attribute.project_id/${each.value.project_id}"
}
