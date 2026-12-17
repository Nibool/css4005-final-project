# The Learner Lab SCP denies s3:GetBucketObjectLockConfiguration, which the AWS provider
# calls when it reads an aws_s3_bucket. So the bucket itself is created with the AWS CLI;
# versioning, encryption, public access block and lifecycle are normal Terraform resources.
resource "terraform_data" "bucket" {
  input = local.bucket

  provisioner "local-exec" {
    command = "aws s3api create-bucket --bucket ${self.input} --region us-east-1"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "${path.module}/../scripts/s3-empty.sh ${self.input}"
  }
}

resource "aws_s3_bucket_versioning" "files" {
  bucket = terraform_data.bucket.output
  versioning_configuration { status = "Enabled" }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "files" {
  bucket = terraform_data.bucket.output
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_public_access_block" "files" {
  bucket                  = terraform_data.bucket.output
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "files" {
  bucket = terraform_data.bucket.output
  rule {
    id     = "backups-retention"
    status = "Enabled"
    filter { prefix = "backups/" }
    expiration { days = 7 }
    noncurrent_version_expiration { noncurrent_days = 7 }
  }
  rule {
    id     = "attachments"
    status = "Enabled"
    filter { prefix = "items/" }
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    noncurrent_version_expiration { noncurrent_days = 30 }
  }
}

resource "aws_ecr_repository" "app" {
  name                 = "${local.p}-app"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
  image_scanning_configuration { scan_on_push = true }
}
