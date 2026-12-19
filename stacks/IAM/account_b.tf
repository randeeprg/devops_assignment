# Fixed replacement for the broken roleC snippet.
#
# Bug 1, trust policy. The principal was
#   arn:aws:iam::000000000000:user/roleB
# roleB is a role. Its ARN uses /role/, not /user/. STS compares the caller
# to that principal and will never see a match, so AssumeRole is denied.
#
# Bug 2, permissions policy. s3:* on Resource "*" is every bucket in the
# account. roleC is full access to one named bucket: the bucket ARN for
# bucket-level actions and the bucket/* ARN for objects. One of those
# without the other is not full access to that bucket.

data "aws_iam_policy_document" "roleC_trust" {
  provider = aws.account_b

  statement {
    sid     = "OnlyRoleBFromAccountA"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [local.role_b_arn]
    }
  }
}

resource "aws_iam_role" "roleC" {
  provider           = aws.account_b
  name               = "roleC"
  assume_role_policy = data.aws_iam_policy_document.roleC_trust.json
}

resource "aws_s3_bucket" "shared" {
  provider = aws.account_b
  bucket   = var.shared_bucket_name
}

resource "aws_s3_bucket_public_access_block" "shared" {
  provider                = aws.account_b
  bucket                  = aws_s3_bucket.shared.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "shared" {
  provider = aws.account_b
  bucket   = aws_s3_bucket.shared.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

data "aws_iam_policy_document" "roleC_s3" {
  provider = aws.account_b

  statement {
    sid       = "FullAccessOnTheBucket"
    effect    = "Allow"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.shared.arn]
  }

  statement {
    sid       = "FullAccessOnObjectsInTheBucket"
    effect    = "Allow"
    actions   = ["s3:*"]
    resources = ["${aws_s3_bucket.shared.arn}/*"]
  }
}

resource "aws_iam_role_policy" "roleC_s3" {
  provider = aws.account_b
  name     = "roleC-s3-access"
  role     = aws_iam_role.roleC.name
  policy   = data.aws_iam_policy_document.roleC_s3.json
}
