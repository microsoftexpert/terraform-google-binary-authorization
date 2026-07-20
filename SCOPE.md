# SCOPE.md — terraform-google-binary-authorization

## Design intent
Provisions the project-level Binary Authorization policy — a project-wide singleton governing
default and per-cluster container-image admission rules — together with one or more
separately-managed attestors, since attestors are a genuine `for_each`-managed child collection
(referenced by resource name from the policy's own admission rules) even though the policy resource
itself has no natural multiplicity within a project.

## In scope
- `google_binary_authorization_policy.this` (single — see **Classification nuance** below: this
  resource is itself a project-wide singleton in the underlying GCP API, not merely "single by
  convention" the way most `this` keystones are)
- `google_binary_authorization_attestor.attestors` (`for_each` over `var.attestors`)

### Classification nuance (mandatory call-out)
Unlike a typical composite keystone (a VPC network, a GKE cluster — resources the API happily lets
you create many of), `google_binary_authorization_policy` is a **project-scoped singleton**: the
API auto-provisions a default-deny policy the moment Binary Authorization is enabled on a project,
and Terraform's `resource "google_binary_authorization_policy" "this"` block effectively *takes
ownership* of that one existing object rather than creating a genuinely new one. This is similar
in spirit to `google_project_iam_policy` being authoritative over a project's entire IAM policy —
a pattern this module suite explicitly excludes from this library.

The difference that keeps this module in scope as designed: `google_project_iam_policy` is
excluded because IAM bindings are an *additive-by-design* domain with a non-authoritative
alternative already preferred house-wide (`_iam_member`/`_iam_binding`). Binary Authorization's
policy resource has **no such non-authoritative alternative** — there is no
"binary_authorization_policy_rule" style additive resource to fall back on; the API itself models
exactly one policy object per project, full stop. Given that, the recommended call is to **keep
this module composite**, keep `google_binary_authorization_policy` as its singleton keystone
`this`, and document the resulting operational hazard prominently (see Provider gotchas) rather
than attempt to route around a constraint the API itself imposes.

## Out of scope / consumed by id
- Container Analysis Notes backing each attestor's `attestation_authority_note.note_reference` —
  no `google_container_analysis_note`-equivalent resource exists in the current Casey's catalog. The
  caller must create/reference a Note (`projects/{project}/notes/{note_id}`) outside this module
  and supply the reference as a plain string variable. **Documented as a known catalog gap.**
- KMS keys or PGP public key material backing an attestor's `public_keys` — optionally sourced from
  `terraform-google-kms-keyring` for a PKIX key, but this module never creates key material itself; it
  only accepts the public key value/reference as a variable.
- GKE clusters whose admission is governed by `cluster_admission_rules` — owned by
  `terraform-google-gke-cluster`, referenced by the `{{location}}.{{clusterId}}` identifier string, not a
  Terraform resource reference.

## Consumes
| Input | Type | Source module |
|---|---|---|
| Container Analysis Note resource name, per attestor | `string` | Caller-supplied (out-of-catalog prerequisite) |
| Public key material (ASCII-armored PGP or PKIX PEM), per attestor | `string` | Caller-supplied; optionally sourced from `terraform-google-kms-keyring` for a PKIX key |
| GKE cluster identifiers for per-cluster admission rules | `string` (`{{location}}.{{clusterId}}` convention, not a Terraform id) | terraform-google-gke-cluster (by naming convention only) |

## 🔑 Required IAM Roles
- `roles/binaryauthorization.policyEditor` — create/modify the project policy and attestors. (If a
  narrower split between policy-only and attestor-only administration is desired, GCP may expose a
  more granular predefined role for attestor management specifically — role name to be confirmed
  via `gcloud` before relying on it; this SCOPE.md only asserts the role given above.)

## ☁️ GCP Prerequisites
- `binaryauthorization.googleapis.com` enabled on the target project.
- `containeranalysis.googleapis.com` enabled on the target project — Container Analysis is the
  backing store for the Notes/Occurrences attestors reference, and is required even though this
  module does not create Notes directly.
- GKE clusters referenced in `cluster_admission_rules` must exist for the identifier to resolve at
  *enforcement* time. Binary Authorization enforcement happens at pod-admission time, not at
  Terraform apply time — a dangling cluster identifier will not fail `plan`/`apply`, only real pod
  creation against that cluster later.

## Emits
| Output | Description | Consumed by |
|---|---|---|
| `id` | Policy resource id (project-scoped path, expected `projects/{project}/policy` per Binary Authorization's documented convention — not independently re-verified against a live API response this session) | Reporting/compliance tooling |
| `attestor_ids` | Map of attestor key → attestor resource id (`projects/{{project}}/attestors/{{name}}`) | `terraform-google-gke-cluster` or CI/CD pipeline configuration referencing `require_attestations_by` |

**Correction from the pre-authoring draft (finalized against the actual live schema, not assumed)**:
the draft above originally expected a `name` output to stand in for the missing `self_link`, mirroring
the pattern used elsewhere in this library. The live, resolved `hashicorp/google ~> 7.0` schema
(`terraform providers schema -json`) was checked directly during authoring and shows
`google_binary_authorization_policy` exposes only `deletion_policy`, `description`,
`global_policy_evaluation_mode`, `id`, and `project` — **there is no `name` attribute on the policy
resource at all** (it is a project-wide singleton; there is nothing to name). This module therefore
emits only `id` for the policy. `google_binary_authorization_attestor` does have `name`, but it is
always identical to the `attestors` map key the caller supplied, so no separate `attestor_names`
output is emitted — the keys of `attestor_ids` already serve that purpose.

**Also confirmed against the live schema**: neither resource in this family exposes a `labels`
attribute at all (a total omission, not a per-resource split) — this module declares no `labels`
variable anywhere. Both resources DO support `create`/`update`/`delete` `timeouts`.

## Provider gotchas
- `google_binary_authorization_policy` is a project-wide singleton (see Classification nuance) —
  two instances of this module, or any other Terraform configuration, targeting the same project
  conflict destructively at `apply`: last-apply-wins, not a merge. This is an **operational
  warning, not a code bug** to fix in this module.
- An attestor's `attestation_authority_note.note_reference` is documented as **not updatable**
  once set — changing it forces recreation of the attestor.
- `global_policy_evaluation_mode` interacts with `default_admission_rule`: Google's own
  system-image admission policy can still apply even when the project's `default_admission_rule`
  is `ALWAYS_DENY`, which can surprise an operator expecting a fully closed posture. Call this out
  explicitly in the README's Architecture Notes.
- No `self_link` attribute on either resource in this family (see Emits).

## Design decisions
- **Composite, not aggregation**, despite the singleton keystone: attestors are a genuine
  `for_each` child collection with independent create/update/delete lifecycles, matching the
  "keystone + for_each children" shape this house standard reserves for composite modules. An
  aggregation classification would incorrectly imply no natural keystone exists, when one does —
  it is simply singleton-shaped rather than multiplicit-shaped.
- The field with deliberately **no** default is `default_admission_rule.evaluation_mode` (and
  `enforcement_mode`) — `global_policy_evaluation_mode` DOES get a baked-in default per Rule 2, see
  the next bullet. The house "empty call produces the safe resource" rule would suggest defaulting
  `evaluation_mode` to `ALWAYS_DENY`, but Binary Authorization's operational reality — a
  misconfigured default-deny policy can block **all** pod creation cluster-wide, including system
  pods, with no plan-time warning — makes an opinionated default riskier than an explicit
  required field. `default_admission_rule` is therefore required with no default, forcing a
  conscious caller decision instead of a silently-applied guess.
- `global_policy_evaluation_mode` defaults to `"ENABLE"`, mirroring Binary Authorization's own
  documented product default (Rule 2 — bake in the provider's own default) rather than a
  this module suite's secure-default override. The live schema marks this field `computed` without encoding
  the literal default value, so this default is grounded in documented product behavior, not an
  independently re-verified live API response — flagged per house honesty standards.
- **`deletion_policy` secure-by-default extension** (this module suite does not already cover Binary
  Authorization): both the policy-level `deletion_policy` and each `attestors` entry's
  `deletion_policy` default to `"PREVENT"`, not the provider's own `"DELETE"` default — mirroring
  the same reasoning `terraform-google-kms-keyring` applies to `crypto_keys.deletion_policy`. Because the
  policy is a project-wide singleton, an accidental destroy/reset carries project-wide blast
  radius, not just the loss of one freely-recreatable resource.
- **`require_attestations_by` accepts only keys into this module's own `var.attestors`, never a
  raw `projects/*/attestors/*` string.** `main.tf` resolves each key to
  `google_binary_authorization_attestor.attestors[key].id`, creating a genuine Terraform dependency
  edge (the API requires the attestor to exist before the policy references it) and giving a
  plan-time validation error instead of an apply-time API rejection for a typo'd key. **Design
  limitation, accepted deliberately**: an attestor owned by a different Terraform configuration or
  a different GCP project cannot be referenced from `require_attestations_by` in v1 — only
  attestors this same module instance creates. A future revision could add an
  `external_attestor_ids` passthrough list for the cross-project case without a breaking change.
- **No `labels` variable anywhere** (a stronger version of the `terraform-google-kms-keyring` escape
  clause): verified against the live schema that NEITHER resource in this family exposes a `labels`
  attribute — not even a partial, per-resource split. `timeouts` is supported by both resources
  (create/update/delete) and is exposed at both levels (module-level for the policy, per-entry for
  each attestor).
