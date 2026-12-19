include "root" { path = find_in_parent_folders("root.hcl") }
terraform { source = "${get_repo_root()}/infra/modules/aws-rds" }
dependency "network" {
  config_path                             = "../network"
  mock_outputs                            = { vpc_id = "vpc-00000000", vpc_cidr = "10.70.0.0/16", subnet_ids = ["subnet-0000000a", "subnet-0000000b"] }
  mock_outputs_allowed_terraform_commands = ["validate", "plan", "init", "providers"]
}
inputs = {
  name       = "hcol-managed-pg"
  vpc_id     = dependency.network.outputs.vpc_id
  vpc_cidr   = dependency.network.outputs.vpc_cidr
  subnet_ids = dependency.network.outputs.subnet_ids
}
