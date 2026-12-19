locals {
  # Literal ARNs, not role.arn attributes. roleB's policy names roleC and
  # roleC's trust names roleB; interpolating both .arn values cycles.
  role_a_arn = "arn:aws:iam::${var.account_a_id}:role/roleA"
  role_b_arn = "arn:aws:iam::${var.account_a_id}:role/roleB"
  role_c_arn = "arn:aws:iam::${var.account_b_id}:role/roleC"

  group1_users = toset(["engine", "ci"])
  group2_users = toset(["priya.shah", "owen.blake"])
}
