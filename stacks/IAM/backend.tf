# Same bucket and lock table as the fleet stack, different state key.
# The lock id is the bucket/key pair, so an EC2 apply and an IAM apply
# do not block each other, and two IAM applies do.
terraform {
  backend "s3" {
    bucket         = "tfstate-000000000000-us-east-1"
    key            = "stacks/iam/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tfstate-locks"
    encrypt        = true
  }
}
