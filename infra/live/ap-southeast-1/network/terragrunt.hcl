include "root" { path = find_in_parent_folders("root.hcl") }
terraform { source = "${get_repo_root()}/infra/modules/aws-network" }
inputs = {
  name = "hcol-sin"
  cidr = "10.71.0.0/16"
  azs  = ["ap-southeast-1a"]
}
