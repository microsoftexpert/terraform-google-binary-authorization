# google_binary_authorization_policy.this is a PROJECT-WIDE SINGLETON (see SCOPE.md Classification
# nuance, reproduced in full in README Architecture Notes): the underlying GCP API auto-provisions
# exactly one policy object per project the moment Binary Authorization is enabled, and this
# resource block takes ownership of that one existing object rather than creating a genuinely new
# one. Two Terraform configurations (or two instances of this module) targeting the same project
# conflict destructively at apply — last-apply-wins, not a merge. This is an operational hazard to
# document and guard against organizationally (one composition owns one project's policy), not a
# code bug this module can fix — see README Troubleshooting.
resource "google_binary_authorization_policy" "this" {
 description = var.description
 global_policy_evaluation_mode = var.global_policy_evaluation_mode
 deletion_policy = var.deletion_policy

 # Required, min/max_items = 1 in the live schema — always emit exactly one block, never
 # conditionally, since var.default_admission_rule has no default and is always present.
 dynamic "default_admission_rule" {
 for_each = [var.default_admission_rule]
 content {
 evaluation_mode = default_admission_rule.value.evaluation_mode
 enforcement_mode = default_admission_rule.value.enforcement_mode

 # Cross-reference by the attestor resource's own primary identity (.id), never a hand-built
 # "projects/x/attestors/y" string — this creates a genuine Terraform dependency edge so the
 # attestor is created/updated before the policy references it (required by the API: "Each
 # attestor must exist before a policy can reference it").
 require_attestations_by = [
 for a in default_admission_rule.value.require_attestations_by:
 google_binary_authorization_attestor.attestors[a].id
 ]
 }
 }

 # Optional, nesting_mode = "set" in the live schema — for_each over the caller-supplied map keyed
 # by the {{location}}.{{clusterId}} identifier, never count.
 dynamic "cluster_admission_rules" {
 for_each = var.cluster_admission_rules
 content {
 cluster = cluster_admission_rules.key
 evaluation_mode = cluster_admission_rules.value.evaluation_mode
 enforcement_mode = cluster_admission_rules.value.enforcement_mode

 require_attestations_by = [
 for a in cluster_admission_rules.value.require_attestations_by:
 google_binary_authorization_attestor.attestors[a].id
 ]
 }
 }

 # Optional, nesting_mode = "list" in the live schema.
 dynamic "admission_whitelist_patterns" {
 for_each = var.admission_whitelist_patterns
 content {
 name_pattern = admission_whitelist_patterns.value.name_pattern
 }
 }

 dynamic "timeouts" {
 for_each = var.timeouts != null ? [var.timeouts]: []
 content {
 create = try(timeouts.value.create, null)
 update = try(timeouts.value.update, null)
 delete = try(timeouts.value.delete, null)
 }
 }
}

# google_binary_authorization_attestor.attestors — genuine for_each child collection (independent
# create/update/delete lifecycle per entry), keyed by attestor name. Unlike the policy above, this
# resource has ordinary multiplicity within a project — nothing project-singleton about it.
resource "google_binary_authorization_attestor" "attestors" {
 for_each = var.attestors

 name = each.key
 description = try(each.value.description, null)
 deletion_policy = each.value.deletion_policy

 # Required, min/max_items = 1 in the live schema — always a static (non-dynamic) block.
 attestation_authority_note {
 # note_reference references a Container Analysis Note by name (out-of-catalog prerequisite —
 # see SCOPE.md and variables.tf); this module accepts it as a plain caller-supplied string and
 # never attempts to create the Note itself. Immutable once set — changing it forces recreation
 # of this attestor (see README Architecture Notes / Provider gotchas).
 note_reference = each.value.attestation_authority_note.note_reference

 # Optional, nesting_mode = "list", no max_items — repeatable.
 dynamic "public_keys" {
 for_each = each.value.attestation_authority_note.public_keys
 content {
 comment = try(public_keys.value.comment, null)
 id = try(public_keys.value.id, null)
 ascii_armored_pgp_public_key = try(public_keys.value.ascii_armored_pgp_public_key, null)

 # Optional, max_items = 1 — mutually exclusive with ascii_armored_pgp_public_key above
 # (enforced by a variables.tf validation block: exactly one of the two per entry).
 dynamic "pkix_public_key" {
 for_each = public_keys.value.pkix_public_key != null ? [public_keys.value.pkix_public_key]: []
 content {
 public_key_pem = try(pkix_public_key.value.public_key_pem, null)
 signature_algorithm = try(pkix_public_key.value.signature_algorithm, null)
 }
 }
 }
 }
 }

 dynamic "timeouts" {
 for_each = each.value.timeouts != null ? [each.value.timeouts]: []
 content {
 create = try(timeouts.value.create, null)
 update = try(timeouts.value.update, null)
 delete = try(timeouts.value.delete, null)
 }
 }
}
