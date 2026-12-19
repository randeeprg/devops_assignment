variable "instances" {
  description = "Every instance in the fleet, keyed by Name. One map — instance type, root volume, and key pair are not repeated as separate resources."
  type = map(object({
    instance_type    = string
    root_volume_type = string
    root_volume_size = number
    root_volume_iops = optional(number)
    key_name         = string
    environment      = string
    owner            = string
  }))

  validation {
    condition     = length(var.instances) == 5
    error_message = "This fleet is five instances, all declared in var.instances."
  }

  validation {
    condition = length(distinct([
      for cfg in values(var.instances) : cfg.instance_type
    ])) == length(var.instances)
    error_message = "Each instance needs its own instance_type."
  }

  validation {
    condition = length(distinct([
      for cfg in values(var.instances) : cfg.root_volume_type
    ])) == length(var.instances)
    error_message = "Each instance needs its own root_volume_type."
  }

  validation {
    condition = length(distinct([
      for cfg in values(var.instances) : cfg.root_volume_size
    ])) == length(var.instances)
    error_message = "Each instance needs its own root_volume_size."
  }

  validation {
    condition = length(distinct([
      for cfg in values(var.instances) : cfg.key_name
    ])) == length(var.instances)
    error_message = "Each instance needs its own key_name."
  }

  validation {
    condition = alltrue([
      for cfg in values(var.instances) :
      contains(["standard", "gp2", "gp3", "io1", "io2"], cfg.root_volume_type)
    ])
    error_message = "Root volumes must be standard, gp2, gp3, io1, or io2. st1 and sc1 cannot boot an instance."
  }

  validation {
    condition = alltrue([
      for cfg in values(var.instances) :
      !contains(["io1", "io2"], cfg.root_volume_type) || coalesce(cfg.root_volume_iops, 0) >= 100
    ])
    error_message = "io1 and io2 root volumes require root_volume_iops of at least 100."
  }

  validation {
    condition = alltrue([
      for cfg in values(var.instances) :
      length(trimspace(cfg.environment)) > 0 && length(trimspace(cfg.owner)) > 0
    ])
    error_message = "Every instance needs a non-empty environment and owner. Both are applied as tags."
  }
}

variable "ami_id" {
  description = "AMI shared by the fleet. The caller looks this up so the module does not hide a region-specific data source."
  type        = string
}

variable "subnet_id" {
  description = "Subnet for every instance. No public address is assigned."
  type        = string
}

variable "vpc_security_group_ids" {
  description = "Security groups for every instance."
  type        = list(string)
  default     = []
}
