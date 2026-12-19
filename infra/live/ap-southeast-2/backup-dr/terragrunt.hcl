# Second backup bucket (pgBackRest repo2, MinIO mirror). The cross-region copy lives in ../../ap-southeast-1;
# this account's service control policy denies ap-southeast-1, so cloud runs use this bucket instead.
include "root" { path = find_in_parent_folders("root.hcl") }
terraform { source = "${get_repo_root()}/infra/modules/aws-backup" }
inputs = { name = "hcol-backup-dr" }
