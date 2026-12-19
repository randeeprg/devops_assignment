locals {
  all_instances = merge(aws_instance.standard, aws_instance.protected)
}

output "instance_ids" {
  description = "Map of instance name to instance ID."
  value       = { for name, inst in local.all_instances : name => inst.id }
}

output "private_ips" {
  description = "Map of instance name to private IP."
  value       = { for name, inst in local.all_instances : name => inst.private_ip }
}
