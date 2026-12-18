# One-time first deploy. Run with admin AWS credentials and the gh CLI signed in.
# Creates the site (bucket, certificate, CloudFront, DNS), then the CI deploy role,
# then tells GitHub which role to use. After this, pushes to main deploy themselves.
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot -Parent

Push-Location "$root/infra"
try { terraform init -input=false; if ($LASTEXITCODE) { throw "init failed" }; terraform apply -input=false; if ($LASTEXITCODE) { throw "apply failed" }; $url = terraform output -raw site_url } finally { Pop-Location }
Push-Location "$root/bootstrap"
try { terraform init -input=false; if ($LASTEXITCODE) { throw "init failed" }; terraform apply -input=false; if ($LASTEXITCODE) { throw "apply failed" }; $role = terraform output -raw deploy_role_arn } finally { Pop-Location }
gh variable set AWS_DEPLOY_ROLE_ARN --repo rgreisemer/rogue-ai --body $role
Write-Host "Live at $url"
