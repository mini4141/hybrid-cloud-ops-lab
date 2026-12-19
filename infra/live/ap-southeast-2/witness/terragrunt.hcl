# DR witness next to the DR bucket (stand-in for the ap-southeast-1 witness, which the account SCP blocks): a t3.small that checks the cross-region pgBackRest copy and logs it to CloudWatch.
include "root" { path = find_in_parent_folders("root.hcl") }
terraform { source = "${get_repo_root()}/infra/modules/aws-host" }
locals { offline = get_env("TG_OFFLINE", "false") == "true" }
dependency "network" {
  config_path                             = "../network"
  mock_outputs                            = { vpc_id = "vpc-00000000", subnet_ids = ["subnet-0000000a"] }
  mock_outputs_allowed_terraform_commands = ["validate", "plan", "init", "providers"]
}
dependency "backup" {
  config_path                             = "../backup-dr"
  mock_outputs                            = { bucket_arn = "arn:aws:s3:::hcol-backup-dr-mock", bucket = "hcol-backup-dr-mock" }
  mock_outputs_allowed_terraform_commands = ["validate", "plan", "init", "providers"]
}
inputs = {
  name           = "hcol-dr-witness"
  vpc_id         = dependency.network.outputs.vpc_id
  subnet_ids     = dependency.network.outputs.subnet_ids
  instance_type  = "t3.small"
  ami_id         = local.offline ? "ami-00000000000000000" : ""
  root_volume_gb = 10
  bucket_arns    = [dependency.backup.outputs.bucket_arn]
  user_data = templatefile("${get_repo_root()}/infra/cloud-init/witness.yaml", {
    bucket = dependency.backup.outputs.bucket, region = "ap-southeast-2", log_group = "/hcol/hcol-dr-witness"
  })
}
