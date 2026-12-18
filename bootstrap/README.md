# Bootstrap (admin only)

A one-time stack, applied by a human with admin AWS credentials. **CI never runs it.**

It creates the IAM role `github-actions-rogueai-site-deploy`. Only workflows on `main` in `rgreisemer/rogue-ai` can assume it
(the trust policy pins GitHub's immutable OIDC subject for the repo).
The Terraform state bucket and the GitHub OIDC provider already exist in the account
(they belong to the 1319-yorkshire bootstrap stack) and are only referenced here.

Unlike the christening and shower stacks, the site's bucket, distribution, certificate and zone ids are read
from the `../infra` state rather than copied into `terraform.tfvars`, so apply `../infra` first.

## What the deploy role can do
- Read and write only the site stack's state file and lock file (`rogueai/site/`).
- Read the site bucket's settings, update its policy, public-access block, ownership, tags and encryption, and upload or delete site files.
- Get and update the one existing CloudFront distribution and its OAC, and invalidate its cache.
- Read and retag the existing ACM certificate.
- Change DNS records in `ygrz.me` only when every record name is `rogueai.ygrz.me` or `_*.rogueai.ygrz.me`.

## What it cannot do
- Create or delete buckets, distributions, certificates, hosted zones or IAM resources.
- Touch any other DNS record in `ygrz.me`, or any other site's resources or state.
- Change its own permissions.

## Applying
`scripts/first-deploy.sh` does this for you. By hand: apply `../infra`, then here `terraform init` and `terraform apply`, then

    gh variable set AWS_DEPLOY_ROLE_ARN --repo rgreisemer/rogue-ai --body "$(terraform output -raw deploy_role_arn)"
