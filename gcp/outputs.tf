output "service_account_emails" {
  description = "Email of the deploy service account per target key, for every target."
  value       = { for target, account in google_service_account.deploy : target => account.email }

  precondition {
    condition     = length(var.targets) > 0 || var.read_access.enabled
    error_message = "A setup needs at least one target or read access."
  }

  precondition {
    condition     = alltrue([for key in keys(var.deploy_project_ids_by_target) : contains(keys(var.targets), key)])
    error_message = "deploy_project_ids_by_target names a target that targets does not hold."
  }
}

output "workload_identity_provider" {
  description = "Full name of env zero's workload identity provider, which the deploy credentials sign in through."
  value       = var.workload_identity_provider
}

output "identity_project_number" {
  description = "Number of the identity project, which holds env zero's pool and the service accounts."
  value       = local.identity_project_number
}

output "read_service_account_email" {
  description = "Email of the Cloud Compass read service account. Null without read access."
  value       = one(values(google_service_account.read)[*].email)
}

output "cloudquery_project_number" {
  description = "Number of the project that holds CloudQuery's pool and provider, the identity project. Null without read access."
  value       = var.read_access.enabled ? local.identity_project_number : null

  precondition {
    condition     = var.read_access.enabled ? var.read_access.cloudquery_pool_id != local.env_zero_pool_id : true
    error_message = "CloudQuery's pool ID must differ from env zero's pool."
  }
}
