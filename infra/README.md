# Infrastructure: https://slopslayer.ygrz.me

Same layout as the christening and shower sites. Terraform in `main.tf` creates all of this in **us-east-1**:

- A **private S3 bucket**, `ygrz-rogueai-site-<account-id>`. Only CloudFront can read it, through Origin Access Control.
- A **CloudFront** distribution with HTTPS, HTTP/2 and HTTP/3, compression, security headers, and PriceClass_100.
- An **ACM certificate** for `slopslayer.ygrz.me`, validated through DNS.
- **Route 53** A and AAAA alias records in the existing `ygrz.me` zone.
- Every file in `../site`, uploaded as an S3 object.

State: `s3://ygrz-1319-tfstate-<account>/rogueai/site/terraform.tfstate`, using S3-native locking.

## Deploying
**First time:** run `scripts/first-deploy.sh` (or `scripts/first-deploy.ps1`) with admin credentials. It applies this stack, then `../bootstrap`, then sets the repo variable the workflow reads.

**After that:** push to `main` with changes under `site/` or `infra/`.
GitHub Actions (`.github/workflows/deploy.yml`) assumes the scoped role from `../bootstrap` through OIDC, so no AWS keys are stored in GitHub.
It runs `terraform plan` and `terraform apply`, then invalidates the CloudFront cache. The job is skipped until the role variable is set.

The CI role can only modify the resources that already exist here. Adding new resources needs an admin apply.
