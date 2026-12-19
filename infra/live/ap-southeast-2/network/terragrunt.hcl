include "root" { path = find_in_parent_folders("root.hcl") }
terraform { source = "${get_repo_root()}/infra/modules/aws-network" }
inputs = {
  name = "hcol-syd"
  cidr = "10.70.0.0/16"
  azs  = ["ap-southeast-2a", "ap-southeast-2b"]
}
