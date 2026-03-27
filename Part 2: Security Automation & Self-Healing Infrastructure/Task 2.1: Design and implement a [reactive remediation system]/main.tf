# variables.tf
variable "security_team_email" {
  description = "Email address for security team notifications"
  type        = string
}

variable "organization_id" {
  description = "AWS Organization ID for cross-account remediation"
  type        = string
}

variable "member_account_ids" {
  description = "List of member account IDs that require remediation"
  type        = list(string)
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
  default     = "us-east-1"
}

variable "lambda_timeout" {
  description = "Lambda function timeout in seconds"
  type        = number
  default     = 60
}

variable "log_retention_days" {
  description = "CloudWatch log retention in days"
  type        = number
  default     = 365
}

# main.tf
terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ===== S3 AUDIT BUCKET =====
resource "aws_s3_bucket" "sg_audit_logs" {
  bucket = "sg-remediation-audit-logs-${data.aws_caller_identity.current.account_id}-${var.aws_region}"

  tags = {
    Name        = "SG Remediation Audit Logs"
    Environment = "production"
    Purpose     = "Compliance audit trail"
  }
}

resource "aws_s3_bucket_versioning" "sg_audit_logs" {
  bucket = aws_s3_bucket.sg_audit_logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "sg_audit_logs" {
  bucket = aws_s3_bucket.sg_audit_logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.s3_key.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_public_access_block" "sg_audit_logs" {
  bucket = aws_s3_bucket.sg_audit_logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "sg_audit_logs" {
  bucket = aws_s3_bucket.sg_audit_logs.id

  rule {
    id     = "archive-after-90-days"
    status = "Enabled"

    transition {
      days          = 90
      storage_class = "GLACIER"
    }

    expiration {
      days = 2555
    }
  }
}

# KMS Key for S3 Encryption
resource "aws_kms_key" "s3_key" {
  description             = "KMS key for SG audit logs S3 bucket"
  deletion_window_in_days = 10
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM policies"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow S3 to use the key"
        Effect = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
      },
      {
        Sid    = "Allow Lambda to encrypt/decrypt"
        Effect = "Allow"
        Principal = {
          AWS = aws_iam_role.lambda_role.arn
        }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_kms_alias" "s3_key_alias" {
  name          = "alias/sg-remediation-audit"
  target_key_id = aws_kms_key.s3_key.key_id
}

# ===== CLOUDWATCH LOG GROUP =====
resource "aws_cloudwatch_log_group" "sg_remediation_logs" {
  name              = "/aws/lambda/sg-remediation"
  retention_in_days = var.log_retention_days

  kms_key_id = aws_kms_key.log_key.arn

  tags = {
    Name        = "SG Remediation Logs"
    Environment = "production"
  }
}

resource "aws_kms_key" "log_key" {
  description             = "KMS key for CloudWatch Logs encryption"
  deletion_window_in_days = 10
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM policies"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow CloudWatch Logs"
        Effect = "Allow"
        Principal = {
          Service = "logs.amazonaws.com"
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:CreateGrant",
          "kms:DescribeKey"
        ]
        Resource = "*"
        Condition = {
          ArnLike = {
            "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:*"
          }
        }
      }
    ]
  })
}

# ===== SNS TOPIC & SUBSCRIPTIONS =====
resource "aws_sns_topic" "sg_remediation_alerts" {
  name              = "sg-remediation-alerts"
  kms_master_key_id = "alias/aws/sns"

  tags = {
    Name        = "SG Remediation Alerts"
    Environment = "production"
  }
}

resource "aws_sns_topic_policy" "sg_remediation_alerts" {
  arn = aws_sns_topic.sg_remediation_alerts.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
        Action   = "SNS:Publish"
        Resource = aws_sns_topic.sg_remediation_alerts.arn
        Condition = {
          ArnEquals = {
            "aws:SourceArn" = aws_lambda_function.sg_remediation.arn
          }
        }
      }
    ]
  })
}

resource "aws_sns_topic_subscription" "security_team_email" {
  topic_arn = aws_sns_topic.sg_remediation_alerts.arn
  protocol  = "email"
  endpoint  = var.security_team_email
}

# ===== IAM ROLE FOR LAMBDA =====
resource "aws_iam_role" "lambda_role" {
  name = "sg-remediation-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Principal"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = {
    Name = "SG Remediation Lambda Role"
  }
}

resource "aws_iam_role_policy" "lambda_policy" {
  name = "sg-remediation-lambda-policy"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CloudWatchLogs"
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:${var.aws_region}:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/sg-remediation:*"
      },
      {
        Sid    = "SNSPublish"
        Effect = "Allow"
        Action = [
          "sns:Publish"
        ]
        Resource = aws_sns_topic.sg_remediation_alerts.arn
      },
      {
        Sid    = "S3WriteAuditLogs"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject"
        ]
        Resource = "${aws_s3_bucket.sg_audit_logs.arn}/*"
      },
      {
        Sid    = "KMSDecryptEncrypt"
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = [
          aws_kms_key.s3_key.arn,
          aws_kms_key.log_key.arn
        ]
      },
      {
        Sid    = "AssumeRoleAcrossAccounts"
        Effect = "Allow"
        Action = [
          "sts:AssumeRole"
        ]
        Resource = [for account_id in var.member_account_ids : "arn:aws:iam::${account_id}:role/sg-remediation-cross-account-role"]
      },
      {
        Sid    = "SecurityGroupRevoke"
        Effect = "Allow"
        Action = [
          "ec2:RevokeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupEgress"
        ]
        Resource = "arn:aws:ec2:${var.aws_region}:${data.aws_caller_identity.current.account_id}:security-group/*"
      }
    ]
  })
}

# ===== LAMBDA FUNCTION =====
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = "${path.module}/sg_remediation.py"
  output_path = "${path.module}/sg_remediation.zip"
}

resource "aws_lambda_function" "sg_remediation" {
  filename         = data.archive_file.lambda_zip.output_path
  function_name    = "sg-remediation-handler"
  role             = aws_iam_role.lambda_role.arn
  handler          = "sg_remediation.handler"
  runtime          = "python3.12"
  timeout          = var.lambda_timeout
  memory_size      = 256

  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  environment {
    variables = {
      SNS_TOPIC_ARN        = aws_sns_topic.sg_remediation_alerts.arn
      S3_AUDIT_BUCKET      = aws_s3_bucket.sg_audit_logs.id
      LOG_GROUP_NAME       = aws_cloudwatch_log_group.sg_remediation_logs.name
      ORGANIZATION_ID      = var.organization_id
      CROSS_ACCOUNT_ROLE   = "sg-remediation-cross-account-role"
      COMPLIANCE_STANDARD  = "SOC2"
    }
  }

  tags = {
    Name = "SG Remediation Handler"
  }

  depends_on = [
    aws_iam_role_policy.lambda_policy,
    aws_cloudwatch_log_group.sg_remediation_logs
  ]
}

# ===== EVENTBRIDGE RULE =====
resource "aws_cloudwatch_event_rule" "sg_changes" {
  name        = "detect-sg-changes"
  description = "Detect security group rule changes"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["AWS API Call via CloudTrail"]
    detail = {
      eventSource = ["ec2.amazonaws.com"]
      eventName = [
        "AuthorizeSecurityGroupIngress",
        "AuthorizeSecurityGroupEgress"
      ]
    }
  })
}

resource "aws_cloudwatch_event_target" "lambda" {
  rule      = aws_cloudwatch_event_rule.sg_changes.name
  target_id = "SGRemediationLambda"
  arn       = aws_lambda_function.sg_remediation.arn

  input_transformer {
    input_paths = {
      detail = "$.detail"
    }
    input_template = jsonencode({
      source     = "eventbridge"
      detail     = "<detail>"
      account_id = data.aws_caller_identity.current.account_id
      region     = var.aws_region
    })
  }
}

resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.sg_remediation.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.sg_changes.arn
}

# ===== CLOUDWATCH METRIC ALARM =====
resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  alarm_name          = "sg-remediation-lambda-errors"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  alarm_description   = "Alert when SG remediation Lambda fails"
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.sg_remediation.function_name
  }

  alarm_actions = [aws_sns_topic.sg_remediation_alerts.arn]
}

# ===== DATA SOURCES =====
data "aws_caller_identity" "current" {}

# ===== OUTPUTS =====
output "lambda_function_arn" {
  description = "ARN of the SG remediation Lambda function"
  value       = aws_lambda_function.sg_remediation.arn
}

output "lambda_function_name" {
  description = "Name of the SG remediation Lambda function"
  value       = aws_lambda_function.sg_remediation.function_name
}

output "sns_topic_arn" {
  description = "ARN of the SNS topic for alerts"
  value       = aws_sns_topic.sg_remediation_alerts.arn
}

output "s3_audit_bucket_name" {
  description = "Name of the S3 audit log bucket"
  value       = aws_s3_bucket.sg_audit_logs.id
}

output "cloudwatch_log_group_name" {
  description = "Name of the CloudWatch log group"
  value       = aws_cloudwatch_log_group.sg_remediation_logs.name
}

output "eventbridge_rule_name" {
  description = "Name of the EventBridge rule"
  value       = aws_cloudwatch_event_rule.sg_changes.name
}