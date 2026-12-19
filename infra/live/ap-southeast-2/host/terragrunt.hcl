# The lab host: LXD fleet, the LXD VM running MicroShift, the OpenStack single node and observability.
# Biggest cost of the lab: created last and destroyed first (see scripts/deploy.sh and destroy.sh).
include "root" { path = find_in_parent_folders("root.hcl") }
terraform { source = "${get_repo_root()}/infra/modules/aws-host" }
locals { offline = get_env("TG_OFFLINE", "false") == "true" }
dependency "network" {
  config_path                             = "../network"
  mock_outputs                            = { vpc_id = "vpc-00000000", subnet_ids = ["subnet-0000000a", "subnet-0000000b"] }
  mock_outputs_allowed_terraform_commands = ["validate", "plan", "init", "providers"]
}
dependency "backup" {
  config_path                             = "../backup"
  mock_outputs                            = { bucket_arn = "arn:aws:s3:::hcol-backup-syd-mock" }
  mock_outputs_allowed_terraform_commands = ["validate", "plan", "init", "providers"]
}
dependency "dr_backup" {
  config_path                             = "../../ap-southeast-1/backup"
  mock_outputs                            = { bucket_arn = "arn:aws:s3:::hcol-backup-sin-mock" }
  mock_outputs_allowed_terraform_commands = ["validate", "plan", "init", "providers"]
}
inputs = {
  name                  = "hcol-lab"
  vpc_id                = dependency.network.outputs.vpc_id
  subnet_ids            = dependency.network.outputs.subnet_ids
  instance_type         = get_env("HOST_INSTANCE_TYPE", "m8i.4xlarge")
  ami_id                = local.offline ? "ami-00000000000000000" : ""
  root_volume_gb        = 200
  data_volume_gb        = 60
  nested_virtualization = true
  user_data             = file("${get_repo_root()}/infra/cloud-init/host.yaml")
  bucket_arns           = [dependency.backup.outputs.bucket_arn, dependency.dr_backup.outputs.bucket_arn]
  alb = {
    enabled       = true
    operator_cidr = "${get_env("OPERATOR_IP", "127.0.0.1")}/32"
    ports = {
      app     = { port = 30080, health = "/healthz", public = true }
      grafana = { port = 3000, health = "/api/health", public = false }
      kibana  = { port = 5601, health = "/api/status", public = false }
    }
  }
}
