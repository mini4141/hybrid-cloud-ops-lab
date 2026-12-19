# OpenStack as a consumer: a tenant network with a subnet and router, a CirrOS server and a volume attached to it.
terraform {
  required_providers {
    openstack = { source = "terraform-provider-openstack/openstack", version = "~> 3.0" }
  }
}

variable "name" { type = string }
variable "external_network" {
  type    = string
  default = "external-network"
}
variable "image" {
  type    = string
  default = "cirros-0.6.3"
}
variable "image_file" {
  type        = string
  default     = "/opt/hcol/cirros.img"
  description = "CirrOS qcow2 downloaded on the host before apply."
}
variable "create_server" {
  type        = bool
  default     = true
  description = "False when instances cannot boot (no nested virtualisation): network and volume stay."
}

data "openstack_networking_network_v2" "external" {
  name = var.external_network
}

resource "openstack_images_image_v2" "cirros" {
  name             = var.image
  local_file_path  = var.image_file
  container_format = "bare"
  disk_format      = "qcow2"
  visibility       = "private"
}

resource "openstack_compute_flavor_v2" "tiny" {
  name      = "${var.name}.tiny"
  vcpus     = 1
  ram       = 256
  disk      = 1
  is_public = true
}

resource "openstack_networking_network_v2" "app" {
  name = "${var.name}-net"
}

resource "openstack_networking_subnet_v2" "app" {
  name            = "${var.name}-subnet"
  network_id      = openstack_networking_network_v2.app.id
  cidr            = "192.168.77.0/24"
  dns_nameservers = ["1.1.1.1"]
}

resource "openstack_networking_router_v2" "app" {
  name                = "${var.name}-router"
  external_network_id = data.openstack_networking_network_v2.external.id
}

resource "openstack_networking_router_interface_v2" "app" {
  router_id = openstack_networking_router_v2.app.id
  subnet_id = openstack_networking_subnet_v2.app.id
}

resource "openstack_networking_secgroup_v2" "app" {
  name        = "${var.name}-sg"
  description = "ICMP and HTTP inside the tenant"
}

resource "openstack_networking_secgroup_rule_v2" "icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  security_group_id = openstack_networking_secgroup_v2.app.id
}

resource "openstack_blockstorage_volume_v3" "data" {
  name = "${var.name}-data"
  size = 1
}

resource "openstack_compute_instance_v2" "app" {
  count           = var.create_server ? 1 : 0
  name            = "${var.name}-server"
  image_id        = openstack_images_image_v2.cirros.id
  flavor_id       = openstack_compute_flavor_v2.tiny.id
  security_groups = [openstack_networking_secgroup_v2.app.name]
  network {
    uuid = openstack_networking_network_v2.app.id
  }
  depends_on = [openstack_networking_router_interface_v2.app]
}

resource "openstack_compute_volume_attach_v2" "data" {
  count       = var.create_server ? 1 : 0
  instance_id = openstack_compute_instance_v2.app[0].id
  volume_id   = openstack_blockstorage_volume_v3.data.id
}

output "network_id" { value = openstack_networking_network_v2.app.id }
output "volume_id" { value = openstack_blockstorage_volume_v3.data.id }
output "server_id" { value = var.create_server ? openstack_compute_instance_v2.app[0].id : "" }
output "server_ip" { value = var.create_server ? openstack_compute_instance_v2.app[0].access_ip_v4 : "" }
