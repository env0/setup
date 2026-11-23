# env-zero-gcp-identities

The OpenTofu module env zero's Google Cloud setup environment runs. In the identity project it creates one deploy service account per target, grants each one its roles at its target, and lets the picked env zero projects act as it. With read access it adds CloudQuery's pool, provider and read service account for Cloud Compass.

It writes only non-authoritative `*_iam_member` resources, so it never replaces a policy env zero did not write.

## What it creates

| Resource | Address | Name |
|---|---|---|
| Deploy service account, one per target, in the identity project | `google_service_account.deploy["<target>"]` | `env-zero-<name_suffix>-<first 6 hex of sha1(target)>` |
| Each role of a target, at the target | `google_{project,folder,organization}_iam_member.deploy["<target>\|<role>"]` | – |
| Trust: an env zero project may act as the target's account (`roles/iam.workloadIdentityUser`) | `google_service_account_iam_member.trust["<target>\|<env zero project ID>"]` | member `principalSet://iam.googleapis.com/<env zero pool>/attribute.project_id/<project ID>` |
| Read access: CloudQuery's pool and provider, which the connect script creates in the identity project; the module only reads them, and fails the plan unless the provider trusts CloudQuery's issuer for its subject alone | `data.google_iam_workload_identity_pool.cloudquery["read"]`, `data.google_iam_workload_identity_pool_provider.cloudquery["read"]` | CloudQuery's IDs; condition `assertion.sub == '<subject>'` |
| Read access: read service account and its trust | `google_service_account.read["read"]`, `google_service_account_iam_member.read_trust["read"]` | `env-zero-<name_suffix>-read`; member `principal://…/subject/<subject>` |
| Read access: `roles/viewer` and `roles/iam.securityReviewer` at each read target | `google_{project,folder,organization}_iam_member.read["<target>\|<role>"]` | – |

Target keys are `projects/<project ID>`, `folders/<number>` or `organizations/<number>`. Every description reads `created-by=env-zero env-zero-organization=<org> env-zero-setup=<setup_id>`, plus the target.

## Inputs

| Variable | Type | Checked |
|---|---|---|
| `identity_project_id` | string | Google project ID |
| `workload_identity_provider` | string | `projects/<number>/locations/global/workloadIdentityPools/<pool>/providers/<provider>` |
| `name_suffix` | string | 1–14 lowercase letters or digits, so every account ID stays within 30 characters (a 6-character suffix gives 22) |
| `env0_organization_id`, `setup_id` | string | UUIDs |
| `targets` | `map(object({ kind, roles, display_name? }))` | ≤ 90 targets; key matches `kind`; 1–20 distinct roles: `roles/<name>`, `projects/<id>/roles/<name>` or `organizations/<n>/roles/<name>`; no two keys with the same name hash |
| `deploy_project_ids_by_target` | `map(list(string))` | keys are targets in `targets`; ≤ 1,500 distinct env zero project IDs each. A missing key or empty list trusts no project |
| `read_access` | `object({ enabled, targets, cloudquery_issuer_url?, cloudquery_subject?, cloudquery_pool_id?, cloudquery_provider_id? })` | when enabled: https issuer, a subject with no quotes or spaces, pool and provider IDs `[a-z0-9-]{4,32}` not starting `gcp-`, a pool ID other than env zero's, 1–90 read targets |

The plan fails before it creates anything when no target and no read access is given.

Maps and objects go in as HCL variables, JSON-encoded, as for the AWS setup.

## Outputs contract

| Output | Value | The backend |
|---|---|---|
| `service_account_emails` | map of target key → `env-zero-<name_suffix>-<6 hex>@<identity_project_id>.iam.gserviceaccount.com`; `{}` without targets | requires one per target and checks the email shape; each becomes a `GCP_OIDC` credential's service account |
| `workload_identity_provider` | the input, unchanged | required; each credential signs in through it |
| `identity_project_number` | the number in `workload_identity_provider` | required |
| `read_service_account_email` | `env-zero-<name_suffix>-read@<identity_project_id>.iam.gserviceaccount.com`, or null | sends it to CloudQuery's `complete` |
| `cloudquery_project_number` | the identity project's number, or null | sends it to CloudQuery's `complete`, with the pool and provider IDs it passed in |

Plan addresses the backend relies on:

- A trust-only change creates or deletes only addresses matching `^google_service_account_iam_member\.trust\["[^"]+"\]$`. `read_trust` does not match it.
- Removing a target destroys its service account, its role members and its trust members; nothing else changes.

## Destroy

`env0.yml` lists the setup's service accounts and targets before the destroy. After it, the agent's `gcloud` removes any `deleted:serviceAccount:<email>?uid=<id>` member of those accounts from the targets' policies, which Google leaves when an account is deleted with grants still on it. A failure there is logged and never fails the destroy.

A deleted service account's name can be reused at once. A destroyed CloudQuery pool keeps its ID for 30 days; a new Cloud Compass draft brings new IDs.

## Permissions of the setup service account

- Identity project: create and delete service accounts and set their IAM policies, limited by the connect script's condition to granting `roles/iam.workloadIdentityUser`; use the project for quota (the provider sends it as the billing project). It cannot create workload identity pools: with read access the connect script creates CloudQuery's.
- Targets: set IAM policies, limited by the connect script's condition to the picked roles and, with read access, the two read roles.

## Tests

```bash
tofu init -backend=false && tofu test
```

OpenTofu 1.13.1, as CI. The five files in `tests/` run on a mocked `google` provider. Terraform 1.5.7 validates only.
