terraform {
  required_version = ">= 1.10"

  backend "s3" {
    bucket       = "ygrz-1319-tfstate-036230538254"
    key          = "rogueai/site/terraform.tfstate"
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

# Everything lives in us-east-1: CloudFront requires its ACM certificate there.
provider "aws" {
  region = "us-east-1"
  default_tags {
    tags = {
      Project   = "rogue-ai"
      ManagedBy = "terraform"
    }
  }
}

variable "domain_name" {
  description = "Hostname the site is served on."
  type        = string
  default     = "slopslayer.ygrz.me"
}

variable "zone_name" {
  description = "Existing public Route 53 hosted zone the hostname lives under."
  type        = string
  default     = "ygrz.me"
}

variable "site_dir" {
  description = "Folder with the static site to upload."
  type        = string
  default     = "../site"
}

data "aws_caller_identity" "current" {}

data "aws_route53_zone" "zone" {
  name         = var.zone_name
  private_zone = false
}

# ---------------------------------------------------------------- S3 (private)

resource "aws_s3_bucket" "site" {
  bucket = "ygrz-rogueai-site-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "site" {
  bucket                  = aws_s3_bucket.site.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "site" {
  bucket = aws_s3_bucket.site.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Only this CloudFront distribution may read the bucket.
data "aws_iam_policy_document" "site" {
  statement {
    sid       = "AllowCloudFrontRead"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.site.arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.site.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "site" {
  bucket     = aws_s3_bucket.site.id
  policy     = data.aws_iam_policy_document.site.json
  depends_on = [aws_s3_bucket_public_access_block.site]
}

# ---------------------------------------------------------------- TLS certificate

resource "aws_acm_certificate" "site" {
  domain_name       = var.domain_name
  validation_method = "DNS"
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cert_validation" {
  for_each = {
    for o in aws_acm_certificate.site.domain_validation_options : o.domain_name => {
      name   = o.resource_record_name
      type   = o.resource_record_type
      record = o.resource_record_value
    }
  }
  zone_id         = data.aws_route53_zone.zone.zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 300
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "site" {
  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}

# ---------------------------------------------------------------- CloudFront

resource "aws_cloudfront_origin_access_control" "site" {
  name                              = "ygrz-rogueai-site"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_distribution" "site" {
  enabled             = true
  is_ipv6_enabled     = true
  http_version        = "http2and3"
  comment             = "Rogue AI game site"
  aliases             = [var.domain_name]
  default_root_object = "index.html"
  price_class         = "PriceClass_100"

  origin {
    origin_id                = "s3-site"
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  default_cache_behavior {
    target_origin_id           = "s3-site"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = "658327ea-f89d-4fab-a63d-7e88639e58f6" # Managed-CachingOptimized (honors object Cache-Control)
    response_headers_policy_id = "67f7725c-6f97-4210-82d7-5512b31e9d03" # Managed-SecurityHeadersPolicy
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.site.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}

# ---------------------------------------------------------------- DNS

resource "aws_route53_record" "site" {
  for_each = toset(["A", "AAAA"])
  zone_id  = data.aws_route53_zone.zone.zone_id
  name     = var.domain_name
  type     = each.value
  alias {
    name                   = aws_cloudfront_distribution.site.domain_name
    zone_id                = aws_cloudfront_distribution.site.hosted_zone_id
    evaluate_target_health = false
  }
}

# ---------------------------------------------------------------- Site files

locals {
  mime = {
    html = "text/html; charset=utf-8"
    css  = "text/css; charset=utf-8"
    js   = "application/javascript; charset=utf-8"
    json = "application/json"
    jpg  = "image/jpeg"
    jpeg = "image/jpeg"
    png  = "image/png"
    webp = "image/webp"
    svg  = "image/svg+xml"
    ico  = "image/x-icon"
    mp4  = "video/mp4"
  }
  site_files = toset([for f in fileset(var.site_dir, "**") : f if f != "README.md"])
}

resource "aws_s3_object" "site" {
  for_each     = local.site_files
  bucket       = aws_s3_bucket.site.id
  key          = each.value
  source       = "${var.site_dir}/${each.value}"
  source_hash  = filemd5("${var.site_dir}/${each.value}")
  content_type = lookup(local.mime, lower(regex("[^.]+$", each.value)), "application/octet-stream")
  # Pages/scripts refresh within 5 minutes of a deploy; photos/video cache for a week.
  cache_control = startswith(each.value, "assets/") ? "public, max-age=604800" : "public, max-age=300"
}

# ---------------------------------------------------------------- Outputs

output "site_host" {
  value = var.domain_name
}

output "site_url" {
  value = "https://${var.domain_name}"
}

output "cloudfront_distribution_id" {
  value = aws_cloudfront_distribution.site.id
}

output "cloudfront_domain" {
  value = aws_cloudfront_distribution.site.domain_name
}

output "bucket" {
  value = aws_s3_bucket.site.id
}

output "origin_access_control_id" {
  value = aws_cloudfront_origin_access_control.site.id
}

output "certificate_arn" {
  value = aws_acm_certificate.site.arn
}

output "hosted_zone_id" {
  value = data.aws_route53_zone.zone.zone_id
}
