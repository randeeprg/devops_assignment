# No unaliased provider. Every resource has to say which account it belongs to.
# Credentials for each alias come from the environment (profile or assumed role)
# of whoever applies this stack. allowed_account_ids refuses to apply if those
# credentials are for a different account than the brief.

#provider "aws" {
#  alias               = "account_a"
#  region              = var.region
#  allowed_account_ids = [var.account_a_id]
#}

#provider "aws" {
#  alias               = "account_b"
#  region              = var.region
#  allowed_account_ids = [var.account_b_id]
#}
