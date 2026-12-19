# What this repo actually does

This is the Terraform for a five-instance fleet and the two-account IAM path that can reach one bucket in the other account. It is not a sample of "some EC2 and some roles". Each task in the brief is a directory, and the directories are applied in a fixed order because the later ones store their state in a bucket the first one creates.

| Directory | What it owns | State |
| --- | --- | --- |
| `bootstrap/` | The state bucket and the lock table | Local, on purpose. It cannot use a bucket that does not exist yet. |
| `modules/ec2-fleet/` | The reusable fleet. No backend, no provider, no account id. | Called by the fleet stack. |
| `stacks/fleet/` | One call of that module, with the five instances in one map | S3 key `stacks/fleet/terraform.tfstate` |
| `stacks/iam/` | Account A users, groups, roleA, roleB. Account B roleC and its one bucket. | S3 key `stacks/iam/terraform.tfstate` |
| `policies/ci-pipeline.json` | The only policy attached to the user `ci` | Data, not a stack. |

Account ids in the code are the ones from the brief: Account A `000000000000`, Account B `111111111111`, region `us-east-1`. Replace them before this is applied anywhere real. The same goes for the placeholder AMI and subnet in `stacks/fleet/fleet.auto.tfvars`.

## Apply order

1. **Bootstrap, once, from one machine.** Creates `tfstate-000000000000-us-east-1` and DynamoDB table `tfstate-locks` (hash key `LockID`). Versioning, encryption, and a TLS-only bucket policy are part of the bucket, not optional extras.

   ```bash
   cd bootstrap
   terraform init
   terraform apply
   ```

2. **Init the other stacks** so they use that bucket. Do not copy `terraform.tfstate` between laptops after this.

   ```bash
   cd stacks/fleet && terraform init
   cd stacks/iam && terraform init
   ```

3. **Apply fleet and IAM.** They lock different keys, so they do not block each other. Two applies of the same stack do: the second one stops until the first releases the lock. What used to happen with a local file — both applies read the same snapshot and the second write silently wins — is the thing this prevents. The longer version is in [NOTES.md](NOTES.md).

## The fleet

`stacks/fleet` passes one variable, `instances`, into `modules/ec2-fleet`. There are not five handwritten resource blocks. The module splits that map into two resources only because `prevent_destroy` must be a literal: `aws_instance.standard` for four instances, `aws_instance.protected` for `payments-ledger`.

| Name | Type | Root volume | Size | IOPS | Key pair | Tags |
| --- | --- | --- | --- | --- | --- | --- |
| payments-ledger | m6i.large | io2 | 100 | 3000 | payments-ledger | prod / payments |
| checkout-api | c6i.large | gp3 | 40 | default | checkout-api | prod / payments |
| edge-proxy | t3.small | gp2 | 20 | default | edge-proxy | prod / platform |
| ledger-worker | m5.xlarge | io1 | 80 | 4000 | ledger-worker | prod / payments |
| metrics | t3.medium | standard | 30 | default | metrics | staging / observability |

Every instance is tagged `Name`, `Environment`, and `Owner`. Root volumes are encrypted. None of them get a public IP. IMDSv2 is required. The module rejects the plan if the five instances do not all differ in type, volume type, volume size, and key name, if a volume type cannot boot an instance, or if `io1`/`io2` is missing IOPS. `payments-ledger` also has API termination protection, and its root volume is not deleted with the instance. Why that one: [NOTES.md](NOTES.md).

Outputs, from the stack and from the module:

- `instance_ids` — name to instance id
- `private_ips` — name to private IP

Key pairs are referenced by name. This stack does not generate them and does not put private key material in state. Create the five key pairs in the account first, or change `key_name` to pairs you already have.

## IAM, in one paragraph plus the chain

Account A has `group1` (`engine`, `ci`) and `group2` (`priya.shah`, `owen.blake`). `group1` has no console password and no access key. `ci` alone gets [policies/ci-pipeline.json](policies/ci-pipeline.json): push to ECR repo `ci-app`, register a task definition, update ECS service `ci-cluster/ci-app`, pass only the two task roles to ECS, read bucket `ci-build-artifacts`. `group2` is `AdministratorAccess`, and a console password is created only if you pass a PGP key. `roleA` is admin of every service except IAM identity administration, and only those two humans can assume it, and only with MFA. `roleB` can do one thing: assume `roleC`. `roleC` lives in Account B, trusts `roleB`'s role ARN (not `user/roleB`, and not the account root), and can use bucket `account-b-shared-data` only.

```
priya.shah or owen.blake   (MFA required)
        |
        v
      roleA                admin except IAM identity changes
        |
        v
      roleB                sts:AssumeRole on roleC, and nothing else
        |
        v
      roleC                s3:* on one bucket and its objects
        |
        v
  account-b-shared-data
```

`engine` is not on that chain. Neither is `ci`. Why the users exist at all but do not get keys, and why trusting the Account A root would punch a hole through this, is in [NOTES.md](NOTES.md).

## The bug that was already in the roleC snippet

The snippet in the brief does not work, for two independent reasons. `stacks/iam/account_b.tf` is the fix.

1. The trust principal was `arn:aws:iam::000000000000:user/roleB`. roleB is a role. STS will never see a caller with that user ARN, so `AssumeRole` is denied even when roleB is the caller.
2. The permissions policy was `s3:*` on `Resource "*"`. That is every bucket in Account B. Full access to one bucket is the bucket ARN plus `bucket-arn/*`.

## Plan without the real accounts

`terraform init` on `stacks/fleet` and `stacks/iam` talks to the state bucket. Until bootstrap has been applied, that init cannot succeed, and `terraform plan` will not run against an uninitialized S3 backend. `terraform init -backend=false` is only enough for `terraform validate`. A plan needs a configured backend, which is why the offline script below swaps in a local backend for the duration of the plan.

`allowed_account_ids` calls STS and refuses to plan if the credentials are not the account in the brief. There are no credentials in this repo on purpose. `bin/plan-offline.sh` writes a temporary `override.tf` (local backend, plus provider endpoints aimed at a small STS stand-in), runs fmt, validate, and plan for all three roots, then deletes the override. The stand-in returns `000000000000` or `111111111111` from the access key each provider signs with, so the account check still runs. It does not talk to AWS and it does not modify the committed providers. The S3 backend block stays in the real configuration; the override only swaps it for a local file for that one plan.

```bash
bin/plan-offline.sh
```

A real plan, after bootstrap, looks like this:

```bash
cd stacks/fleet
terraform init
terraform plan

cd ../iam
terraform init
terraform plan \
  -var 'account_a_profile=account-a' \
  -var 'account_b_profile=account-b'
```

The two IAM providers do not share a profile. One set of credentials cannot satisfy both `allowed_account_ids` checks. Leave the profile variables null only if the process environment already has a credential source for each alias; the usual way is the two profiles above.

`terraform fmt -recursive -check` is clean from the repo root. Do not run fmt against files Terraform has not seen yet and then assume a backend error is a syntax error. Backend errors during init are "the bucket is not there yet" or "no credentials". Syntax and type errors show up in `terraform validate`, which the offline script runs before the plan.
