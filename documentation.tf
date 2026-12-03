resource "aws_s3_bucket" "project_docs" {
  bucket = "${var.project_name}-project-docs"
}

resource "aws_s3_bucket_versioning" "docs" {
  bucket = aws_s3_bucket.project_docs.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "docs" {
  bucket = aws_s3_bucket.project_docs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "docs" {
  bucket = aws_s3_bucket.project_docs.id

  block_public_acls       = false
  ignore_public_acls      = false
  block_public_policy     = false
  restrict_public_buckets = false
}

resource "aws_s3_bucket_lifecycle_configuration" "docs" {
  bucket = aws_s3_bucket.project_docs.id

  rule {
    id     = "archive-old-docs"
    status = "Enabled"

    filter {}

    noncurrent_version_transition {
      noncurrent_days = 90
      storage_class   = "GLACIER"
    }

    noncurrent_version_expiration {
      noncurrent_days = 365
    }
  }
}

# Public read for the documentation hub and the .tf copies - but Terraform
# state, plans and tfvars must NEVER be readable: they contain secrets in
# plaintext (e.g. the RDS master password and the admin API token).
# The explicit Deny also overrides any public object ACL.
resource "aws_s3_bucket_policy" "docs" {
  bucket = aws_s3_bucket.project_docs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "PublicReadDocs"
        Effect    = "Allow"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource = [
          "${aws_s3_bucket.project_docs.arn}/docs/*",
          "${aws_s3_bucket.project_docs.arn}/terraform-backup/*"
        ]
      },
      {
        Sid       = "DenyStateAndPlanFiles"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:GetObject"
        Resource = [
          "${aws_s3_bucket.project_docs.arn}/*.tfstate",
          "${aws_s3_bucket.project_docs.arn}/*.tfstate.*",
          "${aws_s3_bucket.project_docs.arn}/*.tfvars",
          "${aws_s3_bucket.project_docs.arn}/*tfplan*"
        ]
      }
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.docs]
}
