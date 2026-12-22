variable "identity_project_id" {
  description = "ID of the Google Cloud project that holds env zero's workload identity pool and every service account this module creates."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{4,28}[a-z0-9]$", var.identity_project_id))
    error_message = "identity_project_id must be a Google Cloud project ID: 6 to 30 lowercase letters, digits or hyphens, starting with a letter."
  }
}

variable "workload_identity_provider" {
  description = "Full name of env zero's workload identity provider in the identity project: projects/<project number>/locations/global/workloadIdentityPools/<pool>/providers/<provider>. Its tokens carry the env zero project ID as attribute.project_id."
  type        = string

  validation {
    condition     = can(regex("^projects/\\d{1,30}/locations/global/workloadIdentityPools/[a-z0-9-]{4,32}/providers/[a-z0-9-]{4,32}$", var.workload_identity_provider))
    error_message = "workload_identity_provider must be projects/<project number>/locations/global/workloadIdentityPools/<pool>/providers/<provider>."
  }
}

variable "name_suffix" {
  description = "The setup's name suffix, kept per setup so a redeploy never renames. Deploy service accounts are env-zero-<suffix>-<6 characters of the target's hash>, the read one env-zero-<suffix>-read; both stay within Google's 30 characters."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9]{1,14}$", var.name_suffix))
    error_message = "name_suffix must be 1 to 14 lowercase letters or digits, so every service account ID stays within 30 characters."
  }
}

variable "env0_organization_id" {
  description = "The env zero organization ID, written into the description of everything this module creates."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.env0_organization_id))
    error_message = "env0_organization_id must be an env zero organization ID."
  }
}

variable "setup_id" {
  description = "ID of the env zero environment that runs this setup, written into the description of everything this module creates."
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.setup_id))
    error_message = "setup_id must be an env zero environment ID."
  }
}

variable "targets" {
  description = "Where env zero deploys, by target key (projects/<project ID>, folders/<folder number> or organizations/<organization number>). Each target gets its own deploy service account, granted each of its roles there: predefined roles/<name>, or a custom role projects/<project ID>/roles/<name> or organizations/<number>/roles/<name>."
  type = map(object({
    kind         = string
    roles        = list(string)
    display_name = optional(string)
  }))
  default = {}

  validation {
    condition     = length(var.targets) <= 90
    error_message = "targets must hold at most 90 targets, so the identity project stays within Google's 100 service accounts."
  }

  validation {
    condition = alltrue([
      for key, target in var.targets :
      can(regex("^(projects/[a-z][a-z0-9-]{4,28}[a-z0-9]|folders/\\d{1,30}|organizations/\\d{1,30})$", key)) &&
      contains(["project", "folder", "organization"], target.kind) &&
      split("/", key)[0] == "${target.kind}s"
    ])
    error_message = "Each target key must be projects/<project ID>, folders/<number> or organizations/<number>, and its kind project, folder or organization to match."
  }

  validation {
    condition = alltrue([
      for target in values(var.targets) :
      length(target.roles) >= 1 &&
      length(target.roles) <= 20 &&
      length(distinct(target.roles)) == length(target.roles) &&
      alltrue([
        for role in target.roles :
        can(regex("^(roles/[A-Za-z0-9_.]{1,128}|(projects/[a-z][a-z0-9-]{4,28}[a-z0-9]|organizations/\\d{1,30})/roles/[A-Za-z0-9_.]{3,64})$", role))
      ])
    ])
    error_message = "Each target must hold 1 to 20 distinct role IDs: roles/<name>, projects/<project ID>/roles/<name> or organizations/<number>/roles/<name>."
  }

  validation {
    condition     = length(distinct([for key in keys(var.targets) : substr(sha1(key), 0, 6)])) == length(var.targets)
    error_message = "Two targets hash to the same service account name; set one of them up in another setup."
  }
}

variable "deploy_project_ids_by_target" {
  description = "The env zero projects whose deployments may act as each target's deploy service account, by target key. A target missing here, or with an empty list, trusts no project."
  type        = map(list(string))
  default     = {}

  validation {
    condition = alltrue([
      for key, ids in var.deploy_project_ids_by_target :
      can(regex("^(projects/[a-z][a-z0-9-]{4,28}[a-z0-9]|folders/\\d{1,30}|organizations/\\d{1,30})$", key)) &&
      length(ids) <= 1500 &&
      length(distinct(ids)) == length(ids) &&
      alltrue([for id in ids : can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", id))])
    ])
    error_message = "deploy_project_ids_by_target must map target keys to up to 1,500 distinct env zero project IDs, Google's limit of principals on one service account."
  }
}

variable "read_access" {
  description = "Cloud Compass read access: a workload identity pool and provider with CloudQuery's IDs that trust its issuer for its subject alone, and a read service account it may act as, granted roles/viewer, roles/iam.securityReviewer, roles/cloudasset.viewer and roles/firebaserules.viewer at each read target (keyed as in targets)."
  type = object({
    enabled = bool
    targets = map(object({
      kind = string
    }))
    cloudquery_issuer_url  = optional(string)
    cloudquery_subject     = optional(string)
    cloudquery_pool_id     = optional(string)
    cloudquery_provider_id = optional(string)
  })
  default = {
    enabled = false
    targets = {}
  }

  validation {
    condition = !var.read_access.enabled ? true : (
      can(regex("^https://[^\\s'\"\\\\]+$", var.read_access.cloudquery_issuer_url)) &&
      can(regex("^[^\\s'\"\\\\]{1,127}$", var.read_access.cloudquery_subject)) &&
      can(regex("^[a-z0-9-]{4,32}$", var.read_access.cloudquery_pool_id)) &&
      !can(regex("^gcp-", var.read_access.cloudquery_pool_id)) &&
      can(regex("^[a-z0-9-]{4,32}$", var.read_access.cloudquery_provider_id)) &&
      !can(regex("^gcp-", var.read_access.cloudquery_provider_id))
    )
    error_message = "Read access needs CloudQuery's https issuer URL, its subject (up to 127 characters, no quotes, backslashes or spaces), and pool and provider IDs of 4 to 32 lowercase letters, digits or hyphens, not starting with gcp-."
  }

  validation {
    condition = !var.read_access.enabled ? true : (
      length(var.read_access.targets) >= 1 &&
      length(var.read_access.targets) <= 90 &&
      alltrue([
        for key, target in var.read_access.targets :
        can(regex("^(projects/[a-z][a-z0-9-]{4,28}[a-z0-9]|folders/\\d{1,30}|organizations/\\d{1,30})$", key)) &&
        contains(["project", "folder", "organization"], target.kind) &&
        split("/", key)[0] == "${target.kind}s"
      ])
    )
    error_message = "Read access needs 1 to 90 read targets, each keyed projects/<project ID>, folders/<number> or organizations/<number>, with the kind to match."
  }
}
