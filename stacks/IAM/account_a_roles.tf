data "aws_iam_policy_document" "roleA_trust" {
  provider = aws.account_a

  statement {
    sid     = "Group2HumansWithMfa"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type = "AWS"
      identifiers = [
        "arn:aws:iam::${var.account_a_id}:user/priya.shah",
        "arn:aws:iam::${var.account_a_id}:user/owen.blake",
      ]
    }

    condition {
      test     = "Bool"
      variable = "aws:MultiFactorAuthPresent"
      values   = ["true"]
    }
  }
}

data "aws_iam_policy_document" "roleA" {
  provider = aws.account_a

  statement {
    sid         = "EveryServiceExceptIam"
    effect      = "Allow"
    not_actions = ["iam:*"]
    resources   = ["*"]
  }

  # A blanket ban on iam:* cannot launch EC2 with an instance profile or
  # register an ECS task, because those APIs call iam:PassRole. The carve-out
  # is read, pass, and service-linked roles. Identity administration is denied
  # below, and an explicit deny beats any other policy attached later.
  statement {
    sid    = "IamNeededByOtherServices"
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:GetRolePolicy",
      "iam:ListRoles",
      "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies",
      "iam:ListInstanceProfiles",
      "iam:ListInstanceProfilesForRole",
      "iam:GetInstanceProfile",
      "iam:CreateServiceLinkedRole",
      "iam:DeleteServiceLinkedRole",
      "iam:GetServiceLinkedRoleDeletionStatus",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "PassRoleOnlyToAwsServices"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = ["*"]

    condition {
      test     = "StringLike"
      variable = "iam:PassedToService"
      values   = ["*.amazonaws.com"]
    }
  }

  statement {
    sid    = "DenyIdentityAdministration"
    effect = "Deny"
    actions = [
      "iam:CreateUser",
      "iam:DeleteUser",
      "iam:UpdateUser",
      "iam:CreateGroup",
      "iam:DeleteGroup",
      "iam:UpdateGroup",
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
      "iam:PutRolePolicy",
      "iam:DeleteRolePolicy",
      "iam:AttachUserPolicy",
      "iam:DetachUserPolicy",
      "iam:PutUserPolicy",
      "iam:DeleteUserPolicy",
      "iam:AttachGroupPolicy",
      "iam:DetachGroupPolicy",
      "iam:PutGroupPolicy",
      "iam:DeleteGroupPolicy",
      "iam:CreatePolicy",
      "iam:DeletePolicy",
      "iam:CreatePolicyVersion",
      "iam:DeletePolicyVersion",
      "iam:SetDefaultPolicyVersion",
      "iam:AddUserToGroup",
      "iam:RemoveUserFromGroup",
      "iam:CreateAccessKey",
      "iam:DeleteAccessKey",
      "iam:UpdateAccessKey",
      "iam:CreateLoginProfile",
      "iam:UpdateLoginProfile",
      "iam:DeleteLoginProfile",
      "iam:ChangePassword",
      "iam:PutRolePermissionsBoundary",
      "iam:DeleteRolePermissionsBoundary",
      "iam:PutUserPermissionsBoundary",
      "iam:DeleteUserPermissionsBoundary",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role" "roleA" {
  provider           = aws.account_a
  name               = "roleA"
  assume_role_policy = data.aws_iam_policy_document.roleA_trust.json
}

resource "aws_iam_role_policy" "roleA" {
  provider = aws.account_a
  name     = "roleA-admin-except-iam"
  role     = aws_iam_role.roleA.name
  policy   = data.aws_iam_policy_document.roleA.json
}

data "aws_iam_policy_document" "roleB_trust" {
  provider = aws.account_a

  statement {
    sid     = "OnlyRoleA"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [local.role_a_arn]
    }
  }
}

data "aws_iam_policy_document" "roleB" {
  provider = aws.account_a

  statement {
    sid       = "AssumeRoleCAndNothingElse"
    effect    = "Allow"
    actions   = ["sts:AssumeRole"]
    resources = [local.role_c_arn]
  }
}

resource "aws_iam_role" "roleB" {
  provider           = aws.account_a
  name               = "roleB"
  assume_role_policy = data.aws_iam_policy_document.roleB_trust.json
}

resource "aws_iam_role_policy" "roleB" {
  provider = aws.account_a
  name     = "roleB-assume-roleC"
  role     = aws_iam_role.roleB.name
  policy   = data.aws_iam_policy_document.roleB.json
}
