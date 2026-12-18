#!/usr/bin/env bash
# One-time first deploy. Run with admin AWS credentials and the gh CLI signed in.
# Creates the site (bucket, certificate, CloudFront, DNS), then the CI deploy role,
# then tells GitHub which role to use. After this, pushes to main deploy themselves.
set -euo pipefail
cd "$(dirname "$0")/.."

(cd infra && terraform init -input=false && terraform apply -input=false)
(cd bootstrap && terraform init -input=false && terraform apply -input=false)
gh variable set AWS_DEPLOY_ROLE_ARN --repo rgreisemer/rogue-ai --body "$(cd bootstrap && terraform output -raw deploy_role_arn)"
echo "Live at $(cd infra && terraform output -raw site_url)"
