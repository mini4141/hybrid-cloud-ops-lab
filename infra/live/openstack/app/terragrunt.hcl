# OpenStack target (Sunbeam single node on the lab host). Same Terragrunt root, different provider.
include "root" { path = find_in_parent_folders("root.hcl") }
terraform { source = "${get_repo_root()}/infra/modules/openstack-app" }
inputs = {
  name          = "hcol"
  create_server = get_env("OS_CREATE_SERVER", "true") == "true"
}
