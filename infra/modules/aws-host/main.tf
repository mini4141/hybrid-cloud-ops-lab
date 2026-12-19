# One EC2 host reached only through SSM (no key pair, no SSH), with an instance role for SSM, S3 backups and
# CloudWatch Logs, and optionally an ALB in front of it.
terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

variable "name" { type = string }
variable "vpc_id" { type = string }
variable "subnet_ids" { type = list(string) }
variable "instance_type" { type = string }
variable "ami_id" {
  type        = string
  default     = ""
  description = "Empty: latest Ubuntu 24.04 from the public SSM parameter."
}
variable "root_volume_gb" {
  type    = number
  default = 30
}
variable "nested_virtualization" {
  type    = bool
  default = false
}
variable "data_volume_gb" {
  type        = number
  default     = 0
  description = "Extra unformatted EBS disk (MicroCeph OSD for OpenStack volumes); 0 = none."
}
variable "user_data" {
  type    = string
  default = ""
}
variable "bucket_arns" {
  type        = list(string)
  description = "Backup buckets the host may read and write."
}
variable "alb" {
  type = object({
    enabled       = bool
    operator_cidr = optional(string, "")
    ports         = optional(map(object({ port = number, health = string, public = bool })), {})
  })
  default = { enabled = false }
}

data "aws_ssm_parameter" "ubuntu" {
  count = var.ami_id == "" ? 1 : 0
  name  = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  ami = var.ami_id != "" ? var.ami_id : data.aws_ssm_parameter.ubuntu[0].value
}

resource "aws_cloudwatch_log_group" "host" {
  name              = "/hcol/${var.name}"
  retention_in_days = 1
}

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "host" {
  statement {
    sid       = "Backups"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation", "s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = flatten([for a in var.bucket_arns : [a, "${a}/*"]])
  }
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["${aws_cloudwatch_log_group.host.arn}:*"]
  }
}

resource "aws_iam_role" "host" {
  name               = "${var.name}-host"
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.host.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "host" {
  name   = "backups-and-logs"
  role   = aws_iam_role.host.id
  policy = data.aws_iam_policy_document.host.json
}

resource "aws_iam_instance_profile" "host" {
  name = "${var.name}-host"
  role = aws_iam_role.host.name
}

resource "aws_security_group" "host" {
  name        = "${var.name}-host"
  description = "No inbound except from the ALB"
  vpc_id      = var.vpc_id
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "host" {
  ami                    = local.ami
  instance_type          = var.instance_type
  subnet_id              = var.subnet_ids[0]
  vpc_security_group_ids = [aws_security_group.host.id]
  iam_instance_profile   = aws_iam_instance_profile.host.name
  user_data              = var.user_data == "" ? null : var.user_data

  metadata_options {
    http_tokens = "required"
    # 2 hops so LXD guests behind the host's NAT can use the instance role (pgBackRest key-type=auto).
    http_put_response_hop_limit = 2
  }

  dynamic "cpu_options" {
    for_each = var.nested_virtualization ? [1] : []
    content {
      nested_virtualization = "enabled"
    }
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_gb
    encrypted   = true
  }

  tags = { Name = var.name }
}

resource "aws_ebs_volume" "data" {
  count             = var.data_volume_gb > 0 ? 1 : 0
  availability_zone = aws_instance.host.availability_zone
  size              = var.data_volume_gb
  type              = "gp3"
  encrypted         = true
  tags              = { Name = "${var.name}-data" }
}

resource "aws_volume_attachment" "data" {
  count        = var.data_volume_gb > 0 ? 1 : 0
  device_name  = "/dev/sdf"
  volume_id    = aws_ebs_volume.data[0].id
  instance_id  = aws_instance.host.id
  force_detach = true
}

# --- optional ALB -------------------------------------------------------------------------------
resource "aws_security_group" "alb" {
  count       = var.alb.enabled ? 1 : 0
  name        = "${var.name}-alb"
  description = "Public app port; dashboards from the operator only"
  vpc_id      = var.vpc_id

  dynamic "ingress" {
    for_each = var.alb.ports
    content {
      description = ingress.key
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = "tcp"
      cidr_blocks = [ingress.value.public ? "0.0.0.0/0" : var.alb.operator_cidr]
    }
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_vpc_security_group_ingress_rule" "from_alb" {
  for_each                     = var.alb.enabled ? var.alb.ports : {}
  security_group_id            = aws_security_group.host.id
  referenced_security_group_id = aws_security_group.alb[0].id
  from_port                    = each.value.port
  to_port                      = each.value.port
  ip_protocol                  = "tcp"
  description                  = "ALB to ${each.key}"
}

resource "aws_lb" "this" {
  count              = var.alb.enabled ? 1 : 0
  name               = var.name
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb[0].id]
  subnets            = var.subnet_ids
}

resource "aws_lb_target_group" "this" {
  for_each = var.alb.enabled ? var.alb.ports : {}
  name     = "${var.name}-${each.key}"
  port     = each.value.port
  protocol = "HTTP"
  vpc_id   = var.vpc_id
  health_check {
    path    = each.value.health
    matcher = "200-399"
  }
}

resource "aws_lb_target_group_attachment" "this" {
  for_each         = aws_lb_target_group.this
  target_group_arn = each.value.arn
  target_id        = aws_instance.host.id
  port             = var.alb.ports[each.key].port
}

resource "aws_lb_listener" "this" {
  for_each          = aws_lb_target_group.this
  load_balancer_arn = aws_lb.this[0].arn
  port              = var.alb.ports[each.key].port
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = each.value.arn
  }
}

output "instance_id" { value = aws_instance.host.id }
output "private_ip" { value = aws_instance.host.private_ip }
output "log_group" { value = aws_cloudwatch_log_group.host.name }
output "alb_dns" { value = var.alb.enabled ? aws_lb.this[0].dns_name : "" }
