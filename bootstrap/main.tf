# One-time, admin-only stack. Run by a human with admin credentials, NEVER by CI.
# Creates the IAM role GitHub Actions assumes to deploy, scoped to the existing site resources only.
# (The Terraform state bucket and the GitHub OIDC provider already exist in this account;
#  they are owned by the 1319-yorkshire bootstrap stack and only referenced here.)
#
# The deploy role can read/update the resources ../infra manages and upload site files.
# It cannot create buckets, distributions, certificates, DNS zones or IAM anything, or touch
# DNS records other than this site's hostname
# (and its ACM validation record).


terraform {
  required_version = ">= 1.10"

  backend "s3" {
    bucket       = "ygrz-1319-tfstate-036230538254"
    key          = "rogueai/bootstrap/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = {
      Project   = "rogue-ai"
      ManagedBy = "terraform-bootstrap"
    }
  }
}

variable "github_repo" {
  description = "owner/name of the GitHub repo allowed to deploy."
  type        = string
}

variable "github_sub_prefix" {
  description = "OIDC subject prefix GitHub issues for the repo (immutable IDs). See: gh api repos/OWNER/REPO/actions/oidc/customization/sub"
  type        = string
}

variable "github_branch" {
  description = "Only workflows running on this branch may assume the deploy role."
  type        = string
  default     = "main"
}


# The site stack's outputs, read straight from its state (apply ../infra first).
data "terraform_remote_state" "site" {
  backend = "s3"
  config = {
    bucket = "ygrz-1319-tfstate-036230538254"
    key    = "rogueai/site/terraform.tfstate"
    region = "us-east-1"
  }
}

data "aws_caller_identity" "current" {}

locals {
  account_id    = data.aws_caller_identity.current.account_id
  site          = data.terraform_remote_state.site.outputs
  domain_name   = local.site.site_host
  state_bucket  = "arn:aws:s3:::ygrz-1319-tfstate-${local.account_id}"
  site_state    = "rogueai/site/terraform.tfstate"
  dist_arn      = "arn:aws:cloudfront::${local.account_id}:distribution/${local.site.cloudfront_distribution_id}"
  oac_arn       = "arn:aws:cloudfront::${local.account_id}:origin-access-control/${local.site.origin_access_control_id}"
  zone_arn      = "arn:aws:route53:::hostedzone/${local.site.hosted_zone_id}"
  site_bucket   = "arn:aws:s3:::${local.site.bucket}"
  oidc_url      = "token.actions.githubusercontent.com"
  oidc_provider = data.aws_iam_openid_connect_provider.github.arn
}

# ---------------------------------------------------------------- GitHub OIDC


data "aws_iam_openid_connect_provider" "github" {
  url = "https://${local.oidc_url}"
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_url}:sub"
      values   = ["${var.github_sub_prefix}:ref:refs/heads/${var.github_branch}"]
    }
  }
}

resource "aws_iam_role" "deploy" {
  name                 = "github-actions-rogueai-site-deploy"
  description          = "GitHub Actions deploy for ${var.github_repo} (${var.github_branch}): update existing ${local.domain_name} resources only"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600
}

# ---------------------------------------------------------------- Least-privilege deploy policy

data "aws_iam_policy_document" "deploy" {
  # --- Terraform state: only the site stack's state + lock file (not this bootstrap stack's)
  statement {
    sid       = "StateList"
    actions   = ["s3:ListBucket"]
    resources = [local.state_bucket]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["rogueai/site/*"]
    }
  }
  statement {
    sid     = "StateReadWrite"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [
      "${local.state_bucket}/${local.site_state}",
      "${local.state_bucket}/${local.site_state}.tflock",
    ]
  }

  # --- Site bucket: read its config, update config of the EXISTING bucket, manage objects
  statement {
    sid       = "SiteBucketRead"
    actions   = ["s3:Get*", "s3:List*"]
    resources = [local.site_bucket, "${local.site_bucket}/*"]
  }
  statement {
    sid = "SiteBucketUpdate"
    actions = [
      "s3:PutBucketPolicy",
      "s3:PutBucketPublicAccessBlock",
      "s3:PutBucketOwnershipControls",
      "s3:PutBucketTagging",
      "s3:PutEncryptionConfiguration",
    ]
    resources = [local.site_bucket]
  }
  statement {
    sid       = "SiteObjects"
    actions   = ["s3:PutObject", "s3:PutObjectTagging", "s3:DeleteObject", "s3:DeleteObjectTagging"]
    resources = ["${local.site_bucket}/*"]
  }

  # --- CloudFront: the existing distribution + OAC only
  statement {
    sid = "Distribution"
    actions = [
      "cloudfront:GetDistribution",
      "cloudfront:GetDistributionConfig",
      "cloudfront:UpdateDistribution",
      "cloudfront:ListTagsForResource",
      "cloudfront:TagResource",
      "cloudfront:UntagResource",
      "cloudfront:CreateInvalidation",
      "cloudfront:GetInvalidation",
    ]
    resources = [local.dist_arn]
  }
  statement {
    sid       = "OriginAccessControl"
    actions   = ["cloudfront:GetOriginAccessControl", "cloudfront:UpdateOriginAccessControl"]
    resources = [local.oac_arn]
  }

  # --- ACM: read + retag the existing certificate (no RequestCertificate)
  statement {
    sid = "Certificate"
    actions = [
      "acm:DescribeCertificate",
      "acm:ListTagsForCertificate",
      "acm:AddTagsToCertificate",
      "acm:RemoveTagsFromCertificate",
    ]
    resources = [local.site.certificate_arn]
  }
  statement {
    sid       = "CertificateList"
    actions   = ["acm:ListCertificates"]
    resources = ["*"]
  }

  # --- Route 53: read the zone; change ONLY records for the site hostname (+ its ACM validation name)
  statement {
    sid       = "ZoneList"
    actions   = ["route53:ListHostedZones", "route53:ListHostedZonesByName"]
    resources = ["*"]
  }
  statement {
    sid       = "ZoneRead"
    actions   = ["route53:GetHostedZone", "route53:ListResourceRecordSets", "route53:ListTagsForResource"]
    resources = [local.zone_arn]
  }
  statement {
    sid       = "ZoneChangeStatus"
    actions   = ["route53:GetChange"]
    resources = ["arn:aws:route53:::change/*"]
  }
  statement {
    sid       = "SiteRecordsOnly"
    actions   = ["route53:ChangeResourceRecordSets"]
    resources = [local.zone_arn]
    condition {
      test     = "ForAllValues:StringLike"
      variable = "route53:ChangeResourceRecordSetsNormalizedRecordNames"
      values   = [local.domain_name, "_*.${local.domain_name}"]
    }
  }
}

resource "aws_iam_role_policy" "deploy" {
  name   = "deploy-existing-rogueai-site-resources"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.deploy.json
}

output "deploy_role_arn" {
  value = aws_iam_role.deploy.arn
}
