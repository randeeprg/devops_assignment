output "role_arns" {
  description = "roleA and roleB in Account A, roleC in Account B."
  value = {
    roleA = aws_iam_role.roleA.arn
    roleB = aws_iam_role.roleB.arn
    roleC = aws_iam_role.roleC.arn
  }
}

output "roleC_bucket" {
  description = "The only bucket roleC can use."
  value       = aws_s3_bucket.shared.bucket
}
