locals {
  # payments-ledger is the one this module will not destroy. See NOTES.md.
  # lifecycle.prevent_destroy has to be a literal — Terraform reads it
  # before it can evaluate variables — so this key is split out of the
  # same map. Its type, volume, and key pair still come from var.instances.
  protected_instance_name = "payments-ledger"

  protected = {
    for name, cfg in var.instances : name => cfg
    if name == local.protected_instance_name
  }

  standard = {
    for name, cfg in var.instances : name => cfg
    if name != local.protected_instance_name
  }
}

resource "terraform_data" "protected_instance_must_exist" {
  input = local.protected_instance_name

  lifecycle {
    precondition {
      condition     = contains(keys(var.instances), local.protected_instance_name)
      error_message = "var.instances is missing \"${local.protected_instance_name}\", the instance this module refuses to destroy."
    }
  }
}

resource "aws_instance" "standard" {
  for_each = local.standard

  ami                         = var.ami_id
  instance_type               = each.value.instance_type
  key_name                    = each.value.key_name
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = var.vpc_security_group_ids
  associate_public_ip_address = false

  root_block_device {
    volume_type = each.value.root_volume_type
    volume_size = each.value.root_volume_size
    iops = (
      contains(["io1", "io2"], each.value.root_volume_type)
      ? each.value.root_volume_iops
      : null
    )
    encrypted             = true
    delete_on_termination = true

    tags = {
      Name = "${each.key}-root"
    }
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = {
    Name        = each.key
    Environment = each.value.environment
    Owner       = each.value.owner
  }
}

resource "aws_instance" "protected" {
  for_each = local.protected

  ami                         = var.ami_id
  instance_type               = each.value.instance_type
  key_name                    = each.value.key_name
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = var.vpc_security_group_ids
  associate_public_ip_address = false
  disable_api_termination     = true

  root_block_device {
    volume_type = each.value.root_volume_type
    volume_size = each.value.root_volume_size
    iops = (
      contains(["io1", "io2"], each.value.root_volume_type)
      ? each.value.root_volume_iops
      : null
    )
    encrypted             = true
    delete_on_termination = false

    tags = {
      Name = "${each.key}-root"
    }
  }

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  tags = {
    Name        = each.key
    Environment = each.value.environment
    Owner       = each.value.owner
  }

  lifecycle {
    prevent_destroy = true
  }
}
