resource "aws_iam_user" "group1" {
  for_each = local.group1_users
  provider = aws.account_a
  name     = each.key
}

resource "aws_iam_user" "group2" {
  for_each = local.group2_users
  provider = aws.account_a
  name     = each.key
}

resource "aws_iam_group" "group1" {
  provider = aws.account_a
  name     = "group1"
}

resource "aws_iam_group" "group2" {
  provider = aws.account_a
  name     = "group2"
}

resource "aws_iam_group_membership" "group1" {
  provider = aws.account_a
  name     = "group1-members"
  group    = aws_iam_group.group1.name
  users    = sort([for user in aws_iam_user.group1 : user.name])
}

resource "aws_iam_group_membership" "group2" {
  provider = aws.account_a
  name     = "group2-members"
  group    = aws_iam_group.group2.name
  users    = sort([for user in aws_iam_user.group2 : user.name])
}

# Programmatic only. There is no aws_iam_user_login_profile for these users,
# and no aws_iam_access_key either — see NOTES.md for why keys are not minted.
# This deny stops engine and ci from creating a console password for themselves.
# It does not stop an IAM admin from creating one; not having a login profile is the real control.
data "aws_iam_policy_document" "group1_no_console" {
  provider = aws.account_a

  statement {
    sid    = "DenyOwnConsolePassword"
    effect = "Deny"
    actions = [
      "iam:CreateLoginProfile",
      "iam:UpdateLoginProfile",
      "iam:ChangePassword",
      "iam:DeleteLoginProfile",
    ]
    resources = [
      "arn:aws:iam::${var.account_a_id}:user/engine",
      "arn:aws:iam::${var.account_a_id}:user/ci",
    ]
  }
}

resource "aws_iam_group_policy" "group1_no_console" {
  provider = aws.account_a
  name     = "group1-no-console"
  group    = aws_iam_group.group1.name
  policy   = data.aws_iam_policy_document.group1_no_console.json
}

# ci's allows are on the user, not the group, so engine does not inherit the pipeline.
resource "aws_iam_user_policy" "ci_pipeline" {
  provider = aws.account_a
  name     = "ci-pipeline"
  user     = aws_iam_user.group1["ci"].name
  policy   = file("${path.module}/../../policies/ci-pipeline.json")
}

resource "aws_iam_group_policy_attachment" "group2_admin" {
  provider   = aws.account_a
  group      = aws_iam_group.group2.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_iam_user_login_profile" "group2" {
  for_each = var.console_user_pgp_keys
  provider = aws.account_a

  user                    = aws_iam_user.group2[each.key].name
  pgp_key                 = each.value
  password_reset_required = true
}
