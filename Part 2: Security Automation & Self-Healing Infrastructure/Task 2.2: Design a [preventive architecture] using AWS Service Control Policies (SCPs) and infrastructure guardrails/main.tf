# variables.tf
variable "org_root_id" {
  description = "AWS Organizations Root ID"
  type        = string
}

variable "prod_ou_id" {
  description = "Production OU ID"
  type        = string
}

variable "dev_ou_id" {
  description = "Development OU ID"
  type        = string
}

variable "approved_cicd_role_arns" {
  description = "List of CI/CD role ARNs allowed to bypass SCP restrictions"
  type        = list(string)
  default     = ["arn:aws:iam::*:role/terraform-deploy-role"]
}

variable "approved_regions" {
  description = "List of AWS regions where security group changes are allowed"
  type        = list(string)
  default     = ["us-east-1", "us-west-2", "eu-west-1"]
}

variable "organization_id" {
  description = "AWS Organization ID"
  type        = string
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
  region = "us-east-1"
}

# ===== SERVICE CONTROL POLICY 1: DenyOpenSecurityGroups =====
# This policy prevents developers from opening security groups to 0.0.0.0/0
# while allowing approved changes through tagged workflows or CI/CD roles.
# Condition logic: 
# - Base deny on AuthorizeSecurityGroupIngress/Egress with 0.0.0.0/0 CIDR
# - Exception 1: If request has tag "ApprovedChange" = "true", allow
# - Exception 2: If requester is approved CI/CD role, allow
# - Region constraint: Only allow in approved regions (prevents shadow IT)
resource "aws_organizations_policy" "deny_open_security_groups" {
  name        = "DenyOpenSecurityGroups"
  description = "Prevent opening security groups to 0.0.0.0/0 except through approved workflow"
  type        = "SERVICE_CONTROL_POLICY"

  content = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DenySecurityGroupIngressToOpenInternet"
        Effect = "Deny"
        Principal = "*"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress"
        ]
        Resource = "arn:aws:ec2:*:*:security-group/*"
        Condition = {
          StringEquals = {
            # This condition matches when the IpRanges parameter contains 0.0.0.0/0
            # The aws:RequestParameters context key contains the raw API parameters
            "ec2:Cidr" = "0.0.0.0/0"
          }
        }
      },
      {
        Sid    = "AllowApprovedChangeTag"
        Effect = "Allow"
        Principal = "*"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress"
        ]
        Resource = "arn:aws:ec2:*:*:security-group/*"
        Condition = {
          StringEquals = {
            # If the request includes a tag "ApprovedChange" = "true", bypass the deny
            # This supports the approved change workflow
            "aws:RequestTag/ApprovedChange" = "true"
          }
        }
      },
      {
        Sid    = "AllowApprovedCICDRoles"
        Effect = "Allow"
        Principal = "*"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress"
        ]
        Resource = "arn:aws:ec2:*:*:security-group/*"
        Condition = {
          ArnLike = {
            # Terraform or GitHub Actions roles can bypass SCP when using assumed role session
            "aws:SourceArn" = var.approved_cicd_role_arns
          }
        }
      },
      {
        Sid    = "RestrictToApprovedRegions"
        Effect = "Deny"
        Principal = "*"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress"
        ]
        Resource = "*"
        Condition = {
          StringNotLike = {
            # Even approved changes must happen in allowed regions
            # Prevents accidental/malicious activity in unapproved regions
            "aws:RequestedRegion" = var.approved_regions
          }
        }
      }
    ]
  })

  tags = {
    Purpose = "Security control"
    Layer   = "Preventive"
  }
}

# ===== SERVICE CONTROL POLICY 2: DenySecurityGroupChangesWithoutTag =====
# Production OU specific: Require ApprovedChange tag on all SG modifications.
# This ensures every SG change goes through the CAB + Jira workflow.
# Condition logic:
# - Deny all SG modifications (*SecurityGroup*)
# - Exception 1: If request has ApprovedChange=true tag
# - Exception 2: If requester is an approved CI/CD role (terraform-deploy-role)
# The two-path exception allows both manual approved changes (tagged) and 
# automated changes (CI/CD role assumption) without double-tagging CI/CD calls
resource "aws_organizations_policy" "deny_sg_changes_without_tag" {
  name        = "DenySecurityGroupChangesWithoutTag"
  description = "Require ApprovedChange tag for all security group modifications in Production"
  type        = "SERVICE_CONTROL_POLICY"

  content = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DenySecurityGroupModificationWithoutApproval"
        Effect = "Deny"
        Principal = "*"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupEgress",
          "ec2:ModifySecurityGroupRules"
        ]
        Resource = "arn:aws:ec2:*:*:security-group/*"
        Condition = {
          StringNotEquals = {
            # This is a negative condition: "if tag is NOT approved, deny"
            # Allows the action only when ApprovedChange tag is present and true
            "aws:RequestTag/ApprovedChange" = "true"
          }
        }
      },
      {
        Sid    = "AllowApprovedCICDRolesProduction"
        Effect = "Allow"
        Principal = "*"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress",
          "ec2:AuthorizeSecurityGroupEgress",
          "ec2:RevokeSecurityGroupIngress",
          "ec2:RevokeSecurityGroupEgress",
          "ec2:ModifySecurityGroupRules"
        ]
        Resource = "arn:aws:ec2:*:*:security-group/*"
        Condition = {
          ArnLike = {
            # CI/CD pipeline assumed role bypass
            # When terraform-deploy-role is assumed, it can modify SGs without tag
            # This avoids requiring Terraform to add tags to all resources
            "aws:SourceArn" = [
              "arn:aws:iam::*:role/terraform-deploy-role",
              "arn:aws:iam::*:assumed-role/terraform-deploy-role/*"
            ]
          }
        }
      }
    ]
  })

  tags = {
    Purpose = "Security control"
    Layer   = "Preventive"
    Scope   = "Production"
  }
}

# ===== SERVICE CONTROL POLICY 3: DenySecurityToolingTampering =====
# Applied to entire organization (Root).
# Prevents ANY account from disabling critical security tools.
# This is the highest-priority guard: no exceptions, no conditions.
# Covers: GuardDuty deletion, Security Hub disabling, Config rule deletion,
# CloudTrail deletion/stopping. These actions would be catastrophic for compliance.
resource "aws_organizations_policy" "deny_security_tooling_tampering" {
  name        = "DenySecurityToolingTampering"
  description = "Prevent disabling or deleting critical security services organization-wide"
  type        = "SERVICE_CONTROL_POLICY"

  content = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DenyGuardDutyDisablement"
        Effect = "Deny"
        Principal = "*"
        Action = [
          "guardduty:DeleteDetector",
          "guardduty:DisassociateFromMasterAccount",
          "guardduty:DisassociateMembers",
          "guardduty:UpdateDetector"
        ]
        Resource = "*"
        # No Condition clause: absolute deny, applies universally
        # This prevents even root users from disabling GuardDuty
      },
      {
        Sid    = "DenySecurityHubDisablement"
        Effect = "Deny"
        Principal = "*"
        Action = [
          "securityhub:DisableSecurityHub",
          "securityhub:BatchDisableStandards",
          "securityhub:DeleteInvitations"
        ]
        Resource = "*"
        # No Condition clause: absolute deny
        # Ensures Security Hub aggregation cannot be disrupted
      },
      {
        Sid    = "DenyConfigRuleDeletion"
        Effect = "Deny"
        Principal = "*"
        Action = [
          "config:DeleteConfigRule",
          "config:DeleteConfigRules",
          "config:DeleteConfigurationAggregator",
          "config:StopConfigurationRecorder",
          "config:DeleteRecorder"
        ]
        Resource = "*"
        # No Condition clause: absolute deny
        # Prevents removal of Config rules that validate resource compliance
      },
      {
        Sid    = "DenyCloudTrailTampering"
        Effect = "Deny"
        Principal = "*"
        Action = [
          "cloudtrail:DeleteTrail",
          "cloudtrail:StopLogging",
          "cloudtrail:PutEventSelectors",
          "cloudtrail:DeleteEventDataStore"
        ]
        Resource = "*"
        # No Condition clause: absolute deny
        # Ensures audit trail cannot be modified or stopped
      },
      {
        Sid    = "DenyAccessAnalyzerDisablement"
        Effect = "Deny"
        Principal = "*"
        Action = [
          "access-analyzer:DeleteAnalyzer",
          "access-analyzer:ValidatePolicy"
        ]
        Resource = "*"
        # No Condition clause: absolute deny
        # Ensures Access Analyzer cannot be removed (validates IAM security)
      }
    ]
  })

  tags = {
    Purpose = "Security control"
    Layer   = "Preventive"
    Criticality = "High"
  }
}

# ===== SCP ATTACHMENTS =====
# Attach DenyOpenSecurityGroups to Root (all accounts inherit)
resource "aws_organizations_policy_attachment" "deny_open_sg_root" {
  policy_id = aws_organizations_policy.deny_open_security_groups.id
  target_id = var.org_root_id
}

# Attach DenySecurityGroupChangesWithoutTag to Production OU
# This adds stricter controls on Prod accounts beyond the Root-level DenyOpenSG
resource "aws_organizations_policy_attachment" "deny_sg_changes_prod" {
  policy_id = aws_organizations_policy.deny_sg_changes_without_tag.id
  target_id = var.prod_ou_id
}

# Attach DenySecurityToolingTampering to Root (all accounts inherit)
resource "aws_organizations_policy_attachment" "deny_tooling_tampering_root" {
  policy_id = aws_organizations_policy.deny_security_tooling_tampering.id
  target_id = var.org_root_id
}

# ===== AWS CONFIG RULES =====
# Config Rules provide continuous compliance evaluation of security group configurations
# These are detective controls that work alongside preventive SCPs

resource "aws_config_rule" "restricted_common_ports" {
  name            = "restricted-common-ports"
  description     = "Checks whether security groups allow unrestricted ingress to common ports (22, 3389, 3306, 5432)"
  source_owner    = "AWS"
  source_identifier = "RESTRICTED_INCOMING_TRAFFIC"

  input_parameters = jsonencode({
    blockedPort1 = "22"      # SSH
    blockedPort2 = "3389"    # RDP
    blockedPort3 = "3306"    # MySQL
    blockedPort4 = "5432"    # PostgreSQL
  })

  tags = {
    Compliance = "SOC2"
    Purpose    = "Security monitoring"
  }
}

resource "aws_config_rule" "vpc_sg_open_only_authorized_ports" {
  name            = "vpc-sg-open-only-to-authorized-ports"
  description     = "Checks whether security groups allow ingress only to authorized ports"
  source_owner    = "AWS"
  source_identifier = "VPC_SG_OPEN_ONLY_TO_AUTHORIZED_PORTS"

  input_parameters = jsonencode({
    authorizedTcpPorts = "80,443"
    authorizedUdpPorts = "53"
  })

  tags = {
    Compliance = "SOC2"
    Purpose    = "Security monitoring"
  }
}

# ===== SECURITY HUB SETUP =====
# Security Hub aggregates findings from Config Rules and other AWS services
# Creates a single pane of glass for compliance posture across the organization

resource "aws_securityhub_account" "organization" {
  depends_on = [
    aws_config_rule.restricted_common_ports,
    aws_config_rule.vpc_sg_open_only_authorized_ports
  ]

  tags = {
    Name        = "Organization Security Hub"
    Environment = "production"
    Purpose     = "Compliance aggregation"
  }
}

# Subscribe to AWS Foundational Security Best Practices standard
resource "aws_securityhub_standards_subscription" "aws_foundational_security" {
  depends_on    = [aws_securityhub_account.organization]
  standards_arn = "arn:aws:securityhub:${data.aws_region.current.name}::standards/aws-foundational-security-best-practices/v/1.0.0"
}

# Subscribe to CIS AWS Foundations Benchmark standard
resource "aws_securityhub_standards_subscription" "cis_aws_foundations" {
  depends_on    = [aws_securityhub_account.organization]
  standards_arn = "arn:aws:securityhub:${data.aws_region.current.name}::standards/cis-aws-foundations-benchmark/v/1.2.0"
}

# ===== AWS FIREWALL MANAGER (Organization Policy) =====
# Enables centralized WAF and security group policy management
# Can enforce baseline SG configurations across all accounts in an OU

resource "aws_fms_admin_account" "organization" {
  account_id = data.aws_caller_identity.current.account_id
}

# ===== DATA SOURCES =====
data "aws_caller_identity" "current" {}

data "aws_region" "current" {
  provider = aws
}

# ===== OUTPUTS =====
output "deny_open_sg_policy_arn" {
  description = "ARN of DenyOpenSecurityGroups SCP"
  value       = aws_organizations_policy.deny_open_security_groups.arn
}

output "deny_sg_changes_policy_arn" {
  description = "ARN of DenySecurityGroupChangesWithoutTag SCP"
  value       = aws_organizations_policy.deny_sg_changes_without_tag.arn
}

output "deny_tooling_tampering_policy_arn" {
  description = "ARN of DenySecurityToolingTampering SCP"
  value       = aws_organizations_policy.deny_security_tooling_tampering.arn
}

output "restricted_common_ports_rule_arn" {
  description = "ARN of restricted-common-ports Config Rule"
  value       = aws_config_rule.restricted_common_ports.arn
}

output "vpc_sg_open_only_authorized_ports_rule_arn" {
  description = "ARN of vpc-sg-open-only-to-authorized-ports Config Rule"
  value       = aws_config_rule.vpc_sg_open_only_authorized_ports.arn
}

output "security_hub_arn" {
  description = "ARN of Security Hub account"
  value       = aws_securityhub_account.organization.arn
}

output "fms_admin_account_id" {
  description = "AWS Firewall Manager admin account ID"
  value       = aws_fms_admin_account.organization.account_id
}