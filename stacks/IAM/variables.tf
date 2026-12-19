variable "region" {
  type    = string
  default = "us-east-1"
}

variable "account_a_id" {
  type    = string
  default = "000000000000"
}

variable "account_b_id" {
  type    = string
  default = "111111111111"
}

variable "shared_bucket_name" {
  type        = string
  description = "The one bucket roleC can use."
  default     = "account-b-shared-data"
}

variable "console_user_pgp_keys" {
  type        = map(string)
  default     = {}
  description = "group2 username to a PGP public key or keybase:name. Login profiles are created only for entries here, so the console password is never written to state in cleartext. group1 never gets one."

  validation {
    condition = alltrue([
      for name in keys(var.console_user_pgp_keys) :
      contains(["priya.shah", "owen.blake"], name)
    ])
    error_message = "Only the group2 users priya.shah and owen.blake can be given a console password."
  }
}
