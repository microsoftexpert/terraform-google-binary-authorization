# Output-ordering deviation from the library default ("id then self_link, then name/child maps"),
# documented here rather than silently applied — see README Architecture Notes / SCOPE.md Emits:
#
# 1. No `self_link` on either resource: neither `google_binary_authorization_policy` nor
# `google_binary_authorization_attestor` exposes a `self_link` attribute in the live schema —
# Binary Authorization is a REST-only API surface, the same documented deviation this library
# applies to terraform-google-kms-keyring and (per its own SCOPE.md) terraform-google-vpc-service-controls.
# 2. No `name` on the POLICY resource: SCOPE.md's original draft assumed a `name` output could
# stand in for `self_link` here (the pattern used elsewhere in this library when self_link is
# absent but name is present). The live, resolved `hashicorp/google ~> 7.0` schema was checked
# directly and shows `google_binary_authorization_policy` exposes only `deletion_policy`,
# `description`, `global_policy_evaluation_mode`, `id`, and `project` — there is no `name`
# attribute on this resource at all (it is a singleton; there is nothing to name). This module
# therefore emits only `id` for the policy — a corrected deviation from SCOPE.md's draft,
# finalized to match the actual schema/code (see SCOPE.md's updated Emits table).
# `google_binary_authorization_attestor`, by contrast, DOES have `name` — but it is always
# identical to the `attestors` map key the caller supplied (`name = each.key` in main.tf), so no
# separate `attestor_names` output is emitted; the keys of `attestor_ids` below already serve
# that purpose.

output "id" {
 description = <<-EOT
 `google_binary_authorization_policy.this.id` — the project's Binary Authorization policy
 resource id. Based on Binary Authorization's documented project-scoped path convention this is
 expected to take the form `projects/{project}/policy`; this exact format was not independently
 re-verified against a live API response in this authoring session (the schema marks `id` as an
 opaque computed string without encoding its literal format) — treat this output as opaque and
 prefer it over hand-building the path yourself.
 EOT
 value = google_binary_authorization_policy.this.id
}

output "attestor_ids" {
 description = <<-EOT
 Map of attestor name (the `attestors` map key) => `google_binary_authorization_attestor.id`
 (fully-qualified `projects/{{project}}/attestors/{{name}}` form). This is the load-bearing
 cross-module output — a `terraform-google-gke-cluster` composition (or a CI/CD pipeline's own
 `require_attestations_by`-style configuration) referencing an attestor created by this module
 should consume this map's values, not hand-build the resource-name string itself.
 EOT
 value = { for k, v in google_binary_authorization_attestor.attestors: k => v.id }
}
