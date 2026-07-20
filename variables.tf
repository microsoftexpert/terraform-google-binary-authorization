# Universal-tail `labels` note (Rule 6 escape clause, precedent: terraform-google-kms-keyring):
# Verified against the live, resolved `hashicorp/google ~> 7.0` schema
# (`terraform providers schema -json`, cross-checked against the live provider documentation's
# Argument Reference for both resources): NEITHER `google_binary_authorization_policy` NOR
# `google_binary_authorization_attestor` exposes a `labels` attribute at all. This is a genuine,
# total omission across this entire resource family — not a per-resource split the way
# terraform-google-kms-keyring scopes `labels` onto only its child resource. Binary Authorization simply
# has no label surface on either resource in the live schema. Per this module suite's
# checklist ("labels + timeouts present... or explicitly documented as N/A with a reason"), this
# module intentionally declares NO `labels` variable anywhere. See README Architecture Notes for
# the same call-out.
#
# `timeouts`, by contrast, IS supported by both resources (create/update/delete, verified
# independently for each): the policy gets a single module-level `timeouts` variable below; each
# `attestors` map entry carries its own `timeouts` field, mirroring the terraform-google-kms-keyring
# `crypto_keys.timeouts` pattern for a for_each child collection.

# ------------------------------------------------------------------------------------------------
# google_binary_authorization_policy.this (project-wide singleton keystone)
# ------------------------------------------------------------------------------------------------

variable "description" {
 description = "A descriptive comment for the project's Binary Authorization policy (`google_binary_authorization_policy.this.description`)."
 type = string
 default = null
}

variable "global_policy_evaluation_mode" {
 description = <<-EOT
 Controls whether Google's own Google-maintained global admission policy for common
 system-level images (e.g. GKE system components) is evaluated ahead of this project's policy.
 One of `"ENABLE"` or `"DISABLE"`.

 Defaults to `"ENABLE"`, matching Binary Authorization's own documented default behavior (the
 Google-maintained system-image policy applies unless explicitly turned off). This mirrors
 Rule 2 (bake in the provider's own default) rather than this module suite's secure-default override —
 the live schema marks this field `computed` (server-assigned when omitted) without encoding the
 literal default value in the schema JSON itself, so this default is grounded in Binary
 Authorization's documented product behavior, not an independently re-verified live API
 response, and is flagged here per house honesty standards rather than presented as
 schema-confirmed.

 **Operational note (see Architecture Notes)**: even with `global_policy_evaluation_mode =
 "DISABLE"` — or with `default_admission_rule.evaluation_mode = "ALWAYS_DENY"` — some
 Google-maintained system images can still be admitted; the two settings interact in ways that
 can surprise an operator expecting a fully closed posture.
 EOT
 type = string
 default = "ENABLE"

 validation {
 condition = contains(["ENABLE", "DISABLE"], var.global_policy_evaluation_mode)
 error_message = "global_policy_evaluation_mode: must be one of \"ENABLE\" or \"DISABLE\"."
 }
}

variable "deletion_policy" {
 description = <<-EOT
 Whether Terraform is allowed to destroy/reset `google_binary_authorization_policy.this`. One of
 `"DELETE"`, `"ABANDON"`, or `"PREVENT"`.

 **Secure-by-default extension (this module suite does not already cover Binary Authorization)**:
 defaults to `"PREVENT"` here, NOT the provider's own `"DELETE"` default. Because this resource
 is a project-wide singleton (see SCOPE.md Classification nuance and README Architecture Notes),
 an accidental `terraform destroy` — or a `for_each`/module-removal mistake — would reset the
 *entire project's* Binary Authorization posture, not just tear down one freely-recreatable
 resource. This mirrors the same reasoning terraform-google-kms-keyring applies to
 `crypto_keys.deletion_policy` (defends against consequential, project-wide state loss). Opt out
 explicitly by setting `"DELETE"` (accept the provider's native destroy semantics) or
 `"ABANDON"` (remove from Terraform state without touching the live policy).
 EOT
 type = string
 default = "PREVENT"

 validation {
 condition = contains(["DELETE", "ABANDON", "PREVENT"], var.deletion_policy)
 error_message = "deletion_policy: must be one of \"DELETE\", \"ABANDON\", or \"PREVENT\"."
 }
}

variable "default_admission_rule" {
 description = <<-EOT
 Default admission rule applied to any cluster without a matching entry in
 `cluster_admission_rules`. Required, with **no default value** — see Design decisions below and
 in SCOPE.md.

 {
 evaluation_mode = "REQUIRE_ATTESTATION" # ALWAYS_ALLOW | REQUIRE_ATTESTATION | ALWAYS_DENY
 enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG" # ENFORCED_BLOCK_AND_AUDIT_LOG | DRYRUN_AUDIT_LOG_ONLY
 require_attestations_by = ["build-provenance"] # keys into var.attestors — see below
 }

 Field reference (verified against the live `hashicorp/google ~> 7.0` schema):

 - `evaluation_mode` (required) — one of `ALWAYS_ALLOW`, `REQUIRE_ATTESTATION`, `ALWAYS_DENY`.
 - `enforcement_mode` (required) — one of `ENFORCED_BLOCK_AND_AUDIT_LOG` (deny + log) or
 `DRYRUN_AUDIT_LOG_ONLY` (log only, never blocks — useful for staging a new policy).
 - `require_attestations_by` (optional, default `[]`) — **this module deliberately does not
 accept raw `projects/*/attestors/*` strings here.** Each entry must be a map key present in
 `var.attestors` (this module's own `for_each` child collection); `main.tf` resolves each key
 to `google_binary_authorization_attestor.attestors[key].id` so the reference is a genuine
 Terraform dependency edge (guaranteeing the attestor is created/updated before the policy
 references it — Binary Authorization requires the attestor to already exist when the policy
 is written) rather than a hand-built string a caller could typo. **Design limitation**:
 referencing an attestor that lives in a different Terraform configuration or a different GCP
 project is out of scope for v1 — see SCOPE.md "Out of scope / consumed by id". Must be
 non-empty when `evaluation_mode = "REQUIRE_ATTESTATION"`, and must be empty for any other
 `evaluation_mode` (enforced below; the live schema documents exactly this constraint).

 **No default value** (deliberate): the house "empty call produces the safe resource" rule would
 suggest defaulting `evaluation_mode` to `"ALWAYS_DENY"`, but a misconfigured default-deny policy
 can block **all** pod creation cluster-wide — including system pods — with no plan-time
 warning. Requiring this as an explicit, non-defaulted input forces a conscious caller decision
 instead of a silently-applied guess. This is a documented, deliberate extension to this module suite's
 Secure-by-default table (Binary Authorization is not already covered there) — state this
 explicitly rather than silently deviating from the "safe empty call" house norm.
 EOT
 type = object({
 evaluation_mode = string
 enforcement_mode = string
 require_attestations_by = optional(set(string), [])
 })

 validation {
 condition = contains(["ALWAYS_ALLOW", "REQUIRE_ATTESTATION", "ALWAYS_DENY"], var.default_admission_rule.evaluation_mode)
 error_message = "default_admission_rule.evaluation_mode: must be one of \"ALWAYS_ALLOW\", \"REQUIRE_ATTESTATION\", or \"ALWAYS_DENY\"."
 }

 validation {
 condition = contains(["ENFORCED_BLOCK_AND_AUDIT_LOG", "DRYRUN_AUDIT_LOG_ONLY"], var.default_admission_rule.enforcement_mode)
 error_message = "default_admission_rule.enforcement_mode: must be one of \"ENFORCED_BLOCK_AND_AUDIT_LOG\" or \"DRYRUN_AUDIT_LOG_ONLY\"."
 }

 validation {
 condition = ((var.default_admission_rule.evaluation_mode == "REQUIRE_ATTESTATION" && length(var.default_admission_rule.require_attestations_by) > 0) ||
 (var.default_admission_rule.evaluation_mode != "REQUIRE_ATTESTATION" && length(var.default_admission_rule.require_attestations_by) == 0))
 error_message = "default_admission_rule: require_attestations_by must be non-empty when evaluation_mode = \"REQUIRE_ATTESTATION\", and must be empty for every other evaluation_mode (per the live API's documented constraint)."
 }

 validation {
 condition = alltrue([for a in var.default_admission_rule.require_attestations_by: contains(keys(var.attestors), a)])
 error_message = "default_admission_rule.require_attestations_by: every entry must be a key present in var.attestors — this module resolves attestors by map key, never a hand-built provider-format string."
 }
}

variable "cluster_admission_rules" {
 description = <<-EOT
 Map of GKE cluster identifier => per-cluster admission rule override. Map keys use Binary
 Authorization's own identifier convention, `{{location}}.{{clusterId}}` (a compute zone, e.g.
 `us-central1-a`, or a region, e.g. `us-central1`, dot-joined with the cluster's name) — this is
 the `cluster_admission_rules.cluster` argument in the live schema, sourced by naming convention
 from `terraform-google-gke-cluster`, not a Terraform resource reference (see SCOPE.md Consumes).

 {
 "us-central1.non-prod-sandbox" = {
 evaluation_mode = "ALWAYS_ALLOW"
 enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"
 }
 "us-central1.prod-primary" = {
 evaluation_mode = "REQUIRE_ATTESTATION"
 enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"
 require_attestations_by = ["build-provenance", "vuln-scan"]
 }
 }

 Each entry has the identical shape (and the identical `require_attestations_by`-must-be-a-
 `var.attestors`-key constraint) as `default_admission_rule` above — see that variable's
 description for the full field reference. Defaults to `{}` (no per-cluster overrides; every
 cluster falls back to `default_admission_rule`), which is itself the safe/inert choice — an
 empty map changes nothing about the default posture.

 **GCP prerequisite timing** (see SCOPE.md): the referenced cluster does not need to exist at
 `plan`/`apply` time — Binary Authorization enforcement happens at pod-admission time against a
 running cluster, not at Terraform apply time. A dangling or misspelled cluster identifier will
 not fail `plan`/`apply`; it will simply never match a real cluster's admission checks.
 EOT
 type = map(object({
 evaluation_mode = string
 enforcement_mode = string
 require_attestations_by = optional(set(string), [])
 }))
 default = {}

 validation {
 condition = alltrue([for k, v in var.cluster_admission_rules: can(regex("^[a-z0-9-]+\\.[a-zA-Z0-9_-]+$", k))])
 error_message = "cluster_admission_rules: each map key must follow Binary Authorization's {{location}}.{{clusterId}} identifier convention (e.g. \"us-central1-a.my-cluster\")."
 }

 validation {
 condition = alltrue([for k, v in var.cluster_admission_rules: contains(["ALWAYS_ALLOW", "REQUIRE_ATTESTATION", "ALWAYS_DENY"], v.evaluation_mode)])
 error_message = "cluster_admission_rules: evaluation_mode must be one of \"ALWAYS_ALLOW\", \"REQUIRE_ATTESTATION\", or \"ALWAYS_DENY\" for every entry."
 }

 validation {
 condition = alltrue([for k, v in var.cluster_admission_rules: contains(["ENFORCED_BLOCK_AND_AUDIT_LOG", "DRYRUN_AUDIT_LOG_ONLY"], v.enforcement_mode)])
 error_message = "cluster_admission_rules: enforcement_mode must be one of \"ENFORCED_BLOCK_AND_AUDIT_LOG\" or \"DRYRUN_AUDIT_LOG_ONLY\" for every entry."
 }

 validation {
 condition = alltrue([
 for k, v in var.cluster_admission_rules:
 (v.evaluation_mode == "REQUIRE_ATTESTATION" && length(v.require_attestations_by) > 0) ||
 (v.evaluation_mode != "REQUIRE_ATTESTATION" && length(v.require_attestations_by) == 0)
 ])
 error_message = "cluster_admission_rules: require_attestations_by must be non-empty when evaluation_mode = \"REQUIRE_ATTESTATION\", and empty for every other evaluation_mode, for every entry."
 }

 validation {
 condition = alltrue(flatten([
 for k, v in var.cluster_admission_rules: [
 for a in v.require_attestations_by: contains(keys(var.attestors), a)
 ]
 ]))
 error_message = "cluster_admission_rules: every require_attestations_by entry must be a key present in var.attestors — this module resolves attestors by map key, never a hand-built provider-format string."
 }
}

variable "admission_whitelist_patterns" {
 description = <<-EOT
 List of image-name patterns to exempt entirely from every admission rule (default and
 per-cluster alike) — an image whose name matches one of these patterns is always permitted,
 regardless of policy. Use sparingly and only for known-trusted registries (e.g. base-image
 mirrors); every entry here is a deliberate carve-out of this project's Binary Authorization
 posture.

 [
 { name_pattern = "gcr.io/my-project/base-images/*" },
 ]

 - `name_pattern` (required) — `registry/path/to/image` form; a trailing `*` wildcard is
 supported only in the path segment after `registry/`, per the live schema.

 Defaults to `[]` (no whitelist carve-outs) — the safe/inert choice.
 EOT
 type = list(object({
 name_pattern = string
 }))
 default = []

 validation {
 condition = alltrue([for p in var.admission_whitelist_patterns: length(trimspace(p.name_pattern)) > 0])
 error_message = "admission_whitelist_patterns: each name_pattern must be a non-empty string."
 }
}

variable "timeouts" {
 description = <<-EOT
 Optional create/update/delete timeouts for `google_binary_authorization_policy.this`. Verified
 independently against the live schema: the policy resource supports all three operations
 (unlike some GCP resources that support only a subset).
 EOT
 type = object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 })
 default = null
}

# ------------------------------------------------------------------------------------------------
# google_binary_authorization_attestor.attestors (for_each child collection)
# ------------------------------------------------------------------------------------------------

variable "attestors" {
 description = <<-EOT
 Map of attestor name => configuration. Each entry creates one `google_binary_authorization_attestor`
 (map key = the attestor's `name` argument, and the same key referenced from
 `default_admission_rule.require_attestations_by` / `cluster_admission_rules[*].require_attestations_by`
 above). Defaults to `{}` — a policy using only `ALWAYS_ALLOW`/`ALWAYS_DENY` evaluation modes
 needs no attestors at all.

 {
 "build-provenance" = {
 description = "Attests that the image was produced by the approved CI pipeline."
 attestation_authority_note = {
 note_reference = "projects/casey-security-tooling/notes/build-provenance" # caller-supplied, out-of-catalog — see below
 public_keys = [
 {
 ascii_armored_pgp_public_key = "-----BEGIN PGP PUBLIC KEY BLOCK-----\n...\n-----END PGP PUBLIC KEY BLOCK-----\n"
 }
 ]
 }
 }
 "vuln-scan" = {
 attestation_authority_note = {
 note_reference = "projects/casey-security-tooling/notes/vuln-scan"
 public_keys = [
 {
 pkix_public_key = {
 public_key_pem = "-----BEGIN PUBLIC KEY-----\n...\n-----END PUBLIC KEY-----\n"
 signature_algorithm = "ECDSA_P256_SHA256"
 }
 }
 ]
 }
 }
 }

 Field reference (verified against the live `hashicorp/google ~> 7.0` schema):

 - `description` (optional, default `null`) — descriptive comment; may be updated in place.
 - `attestation_authority_note` (required) — mirrors the provider's own nested block
 field-for-field:
 - `note_reference` (required) — the resource name of a Container Analysis
 `ATTESTATION_AUTHORITY` Note, in `projects/*/notes/*` (or legacy `providers/*/notes/*`)
 form. **Out-of-catalog prerequisite** (see SCOPE.md): no `google_container_analysis_note`
 equivalent exists in the module catalog today, so this is accepted as a plain
 caller-supplied string — the caller creates/owns the Note outside this module (e.g. via a
 bare `google_container_analysis_note` resource in the composing root module, or a
 pre-existing Note managed elsewhere). **Immutable**: this field may not be updated once
 set — changing it forces recreation of the attestor (see Architecture Notes).
 - `public_keys` (optional, default `[]`) — list of public keys that can satisfy this
 attestor. An empty list means this attestor can never be satisfied (Binary Authorization
 always treats it as having no valid attestations) — a deliberate "fail closed" starting
 point matching the provider's own behavior; add at least one key before referencing this
 attestor from a `REQUIRE_ATTESTATION` rule. Each entry:
 - `comment` (optional, default `null`).
 - `id` (optional, default `null`) — leave blank for
 `ascii_armored_pgp_public_key` (BinAuthz computes the OpenPGP V4 fingerprint
 automatically); may be explicitly set as an RFC3986 URI for `pkix_public_key`.
 - `ascii_armored_pgp_public_key` (optional) — **exactly one** of this field or
 `pkix_public_key` must be set per entry (validated below) — these are alternative
 public-key encodings, not independent fields.
 - `pkix_public_key` (optional) — object with `public_key_pem` (optional) and
 `signature_algorithm` (optional). `signature_algorithm` is deliberately NOT validated
 against a hardcoded enum — Cloud KMS/BinAuthz's signature-algorithm list is large and
 evolving (same reasoning `terraform-google-kms-keyring` applies to
 `version_template.algorithm`); an invalid value is rejected by the API at `apply`.
 - `deletion_policy` (optional, **secure-by-default extension**, default `"PREVENT"`) — mirrors
 the module-level `deletion_policy` reasoning above, applied per attestor: prevents an
 accidental `for_each` key removal (e.g. a typo'd rename) from silently deleting an attestor
 that a running `cluster_admission_rules` entry still depends on. Opt out per entry with
 `"DELETE"` or `"ABANDON"`.
 - `timeouts` (optional, default `null`) — per-attestor create/update/delete timeouts, verified
 independently against the live schema (attestor supports all three, same as the policy).

 **Note on the `name` argument itself**: the live schema documents no character-class constraint
 beyond "(Required) The resource name" — unlike `google_kms_crypto_key.name`, there is no
 confirmed regex to enforce here. This module deliberately does NOT fabricate one; it only
 rejects a map key containing `/` (which would collide with the `projects/{{project}}/attestors/{{name}}`
 import-path separator) as a defensive minimum, not an API-confirmed rule.
 EOT
 type = map(object({
 description = optional(string)
 attestation_authority_note = object({
 note_reference = string
 public_keys = optional(list(object({
 comment = optional(string)
 id = optional(string)
 ascii_armored_pgp_public_key = optional(string)
 pkix_public_key = optional(object({
 public_key_pem = optional(string)
 signature_algorithm = optional(string)
 }))
 })), [])
 })
 deletion_policy = optional(string, "PREVENT")
 timeouts = optional(object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 }))
 }))
 default = {}

 validation {
 condition = alltrue([for k, v in var.attestors: can(regex("^[^/\\s]+$", k))])
 error_message = "attestors: each map key (attestor name) must be non-empty and must not contain \"/\" or whitespace."
 }

 validation {
 condition = alltrue([
 for k, v in var.attestors: can(regex("^(projects/[^/]+/notes/[^/]+|providers/[^/]+/notes/[^/]+)$",
 v.attestation_authority_note.note_reference))
 ])
 error_message = "attestors: attestation_authority_note.note_reference must be in \"projects/{project}/notes/{note}\" form (or the legacy \"providers/{provider}/notes/{note}\" form)."
 }

 validation {
 condition = alltrue([for k, v in var.attestors: contains(["DELETE", "ABANDON", "PREVENT"], v.deletion_policy)])
 error_message = "attestors: deletion_policy must be one of \"DELETE\", \"ABANDON\", or \"PREVENT\" for every entry."
 }

 validation {
 condition = alltrue(flatten([
 for k, v in var.attestors: [
 for pk in v.attestation_authority_note.public_keys:
 (pk.ascii_armored_pgp_public_key != null ? 1: 0) + (pk.pkix_public_key != null ? 1: 0) == 1
 ]
 ]))
 error_message = "attestors: every public_keys entry must set exactly one of ascii_armored_pgp_public_key or pkix_public_key (never both, never neither)."
 }
}
