# Shared Terragrunt settings: local state under .local/, generated providers with the project tags.
# TG_OFFLINE=true plans without credentials or API calls (local Phase 1 and CI).
locals {
  project = "hybrid-cloud-ops-lab"
  offline = get_env("TG_OFFLINE", "false") == "true"
  tags = {
    Project   = local.project
    Ephemeral = "true"
    ManagedBy = "terragrunt"
    Owner     = "alvieirvansyah"
  }
  region_vars  = try(read_terragrunt_config(find_in_parent_folders("region.hcl")).locals, { region = "", kind = "openstack" })
  offline_aws  = <<-EOT
    access_key                  = "offline"
    secret_key                  = "offline"
    skip_credentials_validation = true
    skip_requesting_account_id  = true
    skip_metadata_api_check     = true
    skip_region_validation      = true
  EOT
  aws_provider = <<-EOT
    provider "aws" {
      region  = "${local.region_vars.region}"
      ${local.offline ? local.offline_aws : "profile = \"${get_env("AWS_PROFILE", "deployer")}\""}
      default_tags {
        tags = ${jsonencode(local.tags)}
      }
    }
  EOT
  # Credentials come from OS_* environment variables (Sunbeam admin openrc on the host).
  openstack_provider = <<-EOT
    provider "openstack" {}
  EOT
}

remote_state {
  backend = "local"
  config = {
    path = "${get_repo_root()}/.local/state/${path_relative_to_include()}/terraform.tfstate"
  }
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = local.region_vars.kind == "aws" ? local.aws_provider : local.openstack_provider
}

inputs = {
  name = "hcol"
}
