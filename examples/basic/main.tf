# Basic example — matches the README Quick Start.
#
# The caller's root module is responsible for configuring the `google` provider (ADC, WIF, or a
# service-account key per our authentication model); this example intentionally omits a
# `provider "google" {}` block for the same reason the module itself omits one.

terraform {
 required_version = ">= 1.12.0"

 required_providers {
 google = {
 source = "hashicorp/google"
 version = "~> 7.0"
 }
 }
}

module "binary_authorization" {
 source = "git::https://github.com/microsoftexpert/terraform-google-binary-authorization.git?ref=v1.0.0"

 default_admission_rule = {
 evaluation_mode = "ALWAYS_ALLOW"
 enforcement_mode = "ENFORCED_BLOCK_AND_AUDIT_LOG"
 }
}

output "policy_id" {
 value = module.binary_authorization.id
}

output "attestor_ids" {
 value = module.binary_authorization.attestor_ids
}
