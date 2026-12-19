# NOTES

Answers the brief asks for, in the order of the tasks. The code that goes with each answer is under `modules/ec2-fleet`, `bootstrap`, `stacks/fleet`, `stacks/iam`, and `policies/ci-pipeline.json`.

## Task 1 — Which instance Terraform will not destroy

`payments-ledger`.

That instance is the system of record for payment state. Deleting the machine, or deleting the disk that is mounted as its root volume, is not a scale-in decision. The other four instances (`checkout-api`, `edge-proxy`, `ledger-worker`, `metrics`) can be replaced from the same map. This one cannot.

`lifecycle.prevent_destroy` has to be a literal. Terraform reads lifecycle meta-arguments before it can evaluate a variable, so it cannot be `prevent_destroy = each.value.protect` inside one `for_each`. The module still takes a single `var.instances` map. It splits that map into `local.protected` (only the key `payments-ledger`) and `local.standard` (everything else), and only the protected resource carries:

```hcl
lifecycle {
  prevent_destroy = true
}
```

A `terraform_data` precondition fails the plan if that key is missing from the map, so the protection cannot be "forgotten" by renaming it away.

Two AWS-side settings sit next to the lifecycle block, because `prevent_destroy` only stops Terraform. `disable_api_termination = true` stops `ec2:TerminateInstances` from the console or the CLI. `delete_on_termination = false` on its root volume means a later replacement, if someone edits the lifecycle block on purpose, does not throw the volume away with the instance. The other four volumes are deleted with their instances.

Removing `payments-ledger` from `var.instances`, or running `terraform destroy` on the fleet stack, stops with an error. The way through is to edit that lifecycle block in the same change that intends the deletion.

## Task 2 — Two applies at once

Today, with local state, `terraform.tfstate` is a file on one disk. Two people, or two CI jobs, can both run apply against it. Both read the same snapshot, both compute a plan from that snapshot, and both write the file when they finish. The second write replaces the first. Nothing locks the file across two laptops. State then disagrees with the account: resources the overwritten run created are forgotten, and the next plan may create them again or destroy something the lost run was tracking.

The backend change is an S3 object plus a DynamoDB lock, not a copy of the file on a shared drive.

- Bucket `tfstate-000000000000-us-east-1`, versioning on, AES256, public access blocked, TLS required. `encrypt = true` on the backend so the state object is written encrypted even if someone removes the bucket default later.
- Table `tfstate-locks`, hash key `LockID`, on-demand, point-in-time recovery on. Terraform's lock id is `bucket/key`.
- Fleet state key: `stacks/fleet/terraform.tfstate`.
- IAM state key: `stacks/iam/terraform.tfstate`.

Before either apply writes, Terraform puts a lock item at that id. The second apply of the same stack sees the item and stops. It does not plan against a stale snapshot and it does not overwrite the object. A fleet apply and an IAM apply use different keys, so they do not block each other. Two fleet applies do. Two IAM applies do. Versioning on the bucket keeps the previous state object if a write is corrupted.

Bootstrap stays on local state. It is the stack that creates the bucket. It cannot store its own state in a bucket that does not exist yet. Apply it once, from one machine, then `terraform init` the other two stacks so they migrate onto the backend.

## Task 3 — Would `engine` and `ci` get access keys?

No.

The brief asks for two programmatic users, so this stack creates `engine` and `ci` and puts them in `group1`. It does not create `aws_iam_access_key` for either of them, and it does not create a login profile. An access key resource would write the secret into Terraform state, which is the wrong place for a long-lived credential, and a key created outside Terraform has the same problem a week later: it does not expire, it gets copied into a laptop or a CI log, and you cannot tell which human or which job used it.

What I would do instead:

- `ci` would not be a user. The pipeline (GitHub Actions, GitLab, CodeBuild — whatever actually builds the image) would assume a role with OIDC. The trust policy would pin the issuer and the repository, the session would last an hour, and there would be no access key to rotate. The statements in `policies/ci-pipeline.json` would be attached to that role.
- `engine` would not be a shared user either. A person gets IAM Identity Center, a permission set, and short-lived credentials. A shared user named `engine` means every job and every human is the same principal in CloudTrail.

The group policy `group1-no-console` is only a backstop. It denies `engine` and `ci` from creating a console password for themselves. An administrator can still create one. The real control is that this stack never creates a login profile and never mints a key.

`group2` (`priya.shah`, `owen.blake`) is the console path. A login profile is created only when a PGP key is passed in `console_user_pgp_keys`, and the password in state is the ciphertext, with `password_reset_required = true`.

## Task 3 — Account A root versus roleB's ARN

Trusting `arn:aws:iam::000000000000:root` does not mean "only the root user". In a role trust policy, the account root principal means any principal in Account A that is also allowed to call `sts:AssumeRole` on roleC. The decision moves out of Account B. A user, another role, or a CI key in Account A can assume roleC the moment someone attaches that permission, including a year from now, including by mistake.

Trusting `arn:aws:iam::000000000000:role/roleB` means the caller has to be that role. A user in Account A cannot assume roleC directly. The chain in this stack is:

1. `priya.shah` or `owen.blake`, and only with MFA, may assume `roleA`.
2. `roleA` is the only principal that may assume `roleB`.
3. `roleB`'s identity policy allows `sts:AssumeRole` on `roleC` and nothing else.
4. `roleC`'s trust allows `roleB` and nothing else.

roleB and roleC name each other. The ARNs are written out as locals (`arn:aws:iam::…:role/roleB`) instead of `aws_iam_role.roleB.arn` and `aws_iam_role.roleC.arn`, because interpolating both attributes is a cycle: each role's policy would depend on the other role already existing.

## Task 4 — What the CI policy deliberately does not allow

`policies/ci-pipeline.json` is attached to the user `ci` only. It is not on `group1`, so `engine` does not inherit it.

It allows only the API calls the brief names:

- Push layers and `ecr:PutImage` on repository `ci-app`. `ecr:GetAuthorizationToken` is on `*` because that API does not accept a repository ARN.
- `ecs:RegisterTaskDefinition` on `*` because that API does not accept a task-definition ARN (the definition does not exist yet). `ecs:UpdateService` and `ecs:DescribeServices` are limited to service `ci-cluster/ci-app`.
- `iam:PassRole` only for `ci-app-execution` and `ci-app-task`, and only when the role is passed to `ecs-tasks.amazonaws.com`. Registering a task definition fails without this, and an unrestricted `iam:PassRole` is how a CI principal becomes administrator.
- `s3:ListBucket` and `s3:GetBucketLocation` on bucket `ci-build-artifacts`, and `s3:GetObject` on its keys. List and get are different resources; one ARN does not cover both.

Left out, on purpose:

- **ECR pull and ECR admin.** No `BatchGetImage`, no `GetDownloadUrlForLayer`, no `CreateRepository`, no `DeleteRepository`, no `SetRepositoryPolicy`, no `BatchDeleteImage`. The brief is push to one repo that already exists.
- **Every other ECS mutation.** No `CreateService`, `DeleteService`, `RunTask`, `StopTask`, `DeregisterTaskDefinition`, `CreateCluster`, `UpdateService` on any other service. `ecs:DescribeTaskDefinition` is also absent: the APIs the brief names do not need it, and on `*` it lets the pipeline read every task definition in the account. If a particular CLI fails closed without it, add that one action and nothing else.
- **`iam:PassRole` on `*`**, and every identity API (`CreateRole`, `AttachRolePolicy`, `CreateUser`, `CreateAccessKey`, …). Passing an admin role to a new task definition is full admin.
- **Writes to the artifact bucket.** No `s3:PutObject`, `s3:DeleteObject`, `s3:PutBucketPolicy`, no `s3:*`. A compromised pipeline should not be able to replace the artifact it just claimed to have read, or empty the bucket. No `s3:ListAllMyBuckets` either; the pipeline already knows the bucket name, and the list call would show every other bucket.
- **Everything the brief does not mention.** No EC2, no CloudWatch Logs, no SSM, no Secrets Manager, no second account.

## Task 5 — Why the roleC snippet failed

Two separate mistakes. Either one is enough to make the design wrong.

**Trust policy.** The principal was `arn:aws:iam::000000000000:user/roleB`. roleB is not a user. IAM user ARNs look like `arn:aws:iam::ACCOUNT:user/NAME`. IAM role ARNs look like `arn:aws:iam::ACCOUNT:role/NAME`. STS does not fuzzy-match those. When roleB calls `AssumeRole`, the caller ARN is the role ARN, the trust policy is looking for a user ARN, and the call is denied before roleB's identity policy is even the interesting part. A trust policy and an identity policy are both required. This one broke the trust side, and it broke it in a way that can never succeed, because nothing that is actually roleB will ever present itself as `user/roleB`.

**Permissions policy.** `s3:*` on `Resource: "*"` is every bucket and every object in Account B. The brief is full access to one named bucket. That takes two resource ARNs, not one. Bucket-level actions (`ListBucket`, `GetBucketLocation`, the bucket configuration calls) are authorized against the bucket ARN. Object actions (`GetObject`, `PutObject`, `DeleteObject`) are authorized against `bucket-arn/*`. Granting only the bucket ARN leaves you unable to read an object. Granting only the object ARN leaves you unable to list. Granting `*` leaves you able to read every other bucket in the account, which is the bug. The fixed policy attaches both statements to `aws_s3_bucket.shared` and to nothing else. The bucket also blocks public access and defaults to AES256, so "full access to this bucket" is not "this bucket is public".

The original `role = aws_iam_role.roleC.id` was not one of the two bugs. For this resource the id is the name. The fixed code uses `.name` anyway so it is obvious which attribute is intended.
