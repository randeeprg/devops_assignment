output "state_bucket" {
  description = "Value for backend \"s3\" bucket."
  value       = aws_s3_bucket.tfstate.id
}

output "lock_table" {
  description = "Value for backend \"s3\" dynamodb_table. Hash key is LockID."
  value       = aws_dynamodb_table.locks.name
}
