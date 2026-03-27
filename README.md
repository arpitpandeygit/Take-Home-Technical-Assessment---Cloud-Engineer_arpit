# Cloud Engineer Technical Assessment

## Compliance Foundry — IC4/IC5 Submission

**Candidate:** Arpit Pandey  
**Position:** Cloud Engineer — IC4/IC5  
**Company:** Compliance Foundry

---

## Overview

This repository contains all deliverables for the Compliance Foundry Cloud Engineer take-home technical assessment. The assessment covers three domains: AWS network architecture design, security automation and self-healing infrastructure, and client-facing technical communication.

All architecture diagrams are in Mermaid.js format and render natively in GitHub. All infrastructure code is written in Terraform (v1.7+) with the AWS provider (~> 5.0). All documentation is in markdown format.

---

## Repository Structure

compliance-foundry-assessment/  
├── part1/          # Network architecture design + critique  
├── part2/          # Security automation (reactive + preventive)  
├── part3/          # Client proposal: IAM Identity Center migration  
└── transcript/     # Complete AI interaction transcript

---

## Part 1 — Network Architecture & Documentation

### What Was Built

A production-grade AWS Hub-and-Spoke network topology designed for a multi-environment enterprise deployment with centralized security inspection.

### Key Design Decisions

- **Transit Gateway** as the central hub — chosen over VPC peering mesh because TGW scales linearly (1 attachment per VPC) vs. peering's quadratic growth (N×(N-1)/2 connections)
- **Dedicated Inspection VPC** with AWS Network Firewall — all traffic (north-south AND east-west) is hair-pinned through a single inspection point, making policy enforcement consistent and auditable
- **Dedicated Egress VPC** — centralizes NAT Gateway costs, Elastic IP management, and outbound traffic logging to a single point
- **Security zones** enforced at the TGW route table layer — not just logically labeled, but structurally enforced so violations cannot occur through SG misconfiguration alone
- **Database subnets with no TGW route** — data tier is unreachable from the network layer; access requires application-tier traversal with security group enforcement

### CIDR Allocation Summary


| VPC             | CIDR        | Zone       | Purpose                  |
| --------------- | ----------- | ---------- | ------------------------ |
| Inspection      | 10.0.0.0/16 | DMZ        | Firewall enforcement     |
| Production      | 10.1.0.0/16 | Trusted    | Live workloads           |
| Development     | 10.2.0.0/16 | Trusted    | Engineering environments |
| Shared Services | 10.3.0.0/16 | Management | DNS, AD, monitoring      |
| Egress          | 10.4.0.0/16 | DMZ        | NAT Gateway, IGW         |


Future VPCs: allocated from `10.5.0.0/16` onwards — supports 250+ additional VPCs without CIDR conflicts.

### Deliverables


| File                                   | Description                             |
| -------------------------------------- | --------------------------------------- |
| `part1/1.1-network-diagram.md`         | Mermaid.js Hub-and-Spoke diagram        |
| `part1/1.2-technical-documentation.md` | Full architecture documentation         |
| `part1/1.3-architecture-critique.md`   | AI critique (14 findings) + my analysis |


### How to View Diagrams

All `.md` files containing Mermaid diagrams render automatically in GitHub. Alternatively, paste the code block contents at [https://mermaid.live](https://mermaid.live) for an interactive view.

---

## Part 2 — Security Automation & Self-Healing Infrastructure

### Problem Statement

Developers in a multi-account AWS organization were manually modifying security group rules, opening them to `0.0.0.0/0` and creating SOC 2 compliance violations. Two complementary systems were designed and implemented:

---

### Part 2.1 — Reactive Remediation System

**How it works (end-to-end in under 60 seconds):**

Developer modifies SG rule → opens 0.0.0.0/0  
    → CloudTrail logs the API call  
        → EventBridge rule fires within seconds  
            → Lambda invoked  
                → Lambda checks: is 0.0.0.0/0 present?  
                    → YES: assume cross-account role  
                        → RevokeSecurityGroupIngress called  
                            → Rule removed ✅  
                                → Audit log written to CloudWatch + S3  
                                    → SNS alert sent to security team

**Key architectural choices:**

- **EventBridge over Config Rules** — EventBridge fires in seconds; AWS Config has up to 3-minute evaluation delay. For compliance, speed of remediation matters.
- **Cross-account STS role assumption** — Lambda in the security account assumes `sg-remediation-role` in each member account. This means remediation works across 50+ accounts without deploying Lambda in each.
- **S3 audit bucket with Object Lock (WORM)** — audit records cannot be deleted or modified for 365 days. This is a hard requirement for SOC 2 evidence immutability.
- **Lambda error alarm** — if remediation fails, a CloudWatch alarm fires immediately to SNS. The system fails loudly, never silently.

**Deliverables:**


| File                                                                | Description                  |
| ------------------------------------------------------------------- | ---------------------------- |
| `part2/2.1-reactive-remediation/diagram.md`                         | Event flow Mermaid diagram   |
| `part2/2.1-reactive-remediation/terraform/main.tf`                  | All Terraform (~150 lines)   |
| `part2/2.1-reactive-remediation/terraform/lambda/sg_remediation.py` | Python Lambda                |
| `part2/2.1-reactive-remediation/explanation.md`                     | System stability explanation |


---

### Part 2.2 — Preventive Architecture (SCPs + Guardrails)

**How it works:**

Engineer attempts ec2:AuthorizeSecurityGroupIngress with 0.0.0.0/0  
    → SCP "DenyOpenSecurityGroups" evaluated at AWS Organizations level  
        → Request has tag ApprovedChange=true?  
            → NO: REQUEST DENIED before it reaches EC2 ❌  
            → YES (via CI/CD pipeline with approved role): ALLOWED ✅  
                → Change applied + logged to CloudTrail  
                    → AWS Config Rule evaluates result  
                        → Security Hub aggregates finding

**Why SCPs over IAM policies:**

IAM policies can be overridden by account administrators. SCPs cannot — they are evaluated before IAM policies and apply to every principal in the account including the root user. For a multi-account organization, SCPs are the only control that scales to 50+ accounts with zero per-account configuration.

**The approved change workflow:**

Legitimate SG changes go through a CI/CD pipeline (GitHub Actions + Terraform Cloud) that applies changes via a dedicated IAM role (`terraform-deploy-role`) which is whitelisted in the SCP condition. This preserves developer velocity — approved changes are not blocked, they are channeled through a controlled path that generates an automatic audit trail.

**SCPs deployed:**


| SCP Name                           | Attached To   | Effect                                |
| ---------------------------------- | ------------- | ------------------------------------- |
| DenyOpenSecurityGroups             | Root          | Blocks 0.0.0.0/0 rules org-wide       |
| DenySecurityGroupChangesWithoutTag | Production OU | Requires ApprovedChange tag           |
| DenySecurityToolingTampering       | Root          | Prevents GuardDuty/CloudTrail disable |


**Deliverables:**


| File                                                  | Description                     |
| ----------------------------------------------------- | ------------------------------- |
| `part2/2.2-preventive-architecture/diagram.md`        | SCP enforcement Mermaid diagram |
| `part2/2.2-preventive-architecture/terraform/scps.tf` | SCP Terraform (~150 lines)      |
| `part2/2.2-preventive-architecture/strategy.md`       | Infrastructure strategy doc     |


---

### Reactive + Preventive Together

These two systems form a defense-in-depth stack:

LAYER 1 (Prevention):  SCP blocks unauthorized changes at the AWS Organizations API level — before they reach any service  

LAYER 2 (Detection):   EventBridge + CloudTrail catches anything that gets through (e.g., changes made before SCPs were applied)  

LAYER 3 (Remediation): Lambda auto-reverts within 60 seconds with full audit trail  

LAYER 4 (Monitoring):  Config Rules + Security Hub provide continuous compliance posture scoring for SOC 2 auditors

---

## Part 3 — Client Proposal: IAM Identity Center Migration

### Scenario

A Series A SaaS company CTO preparing for SOC 2 Type II audit needs to migrate from individual IAM users with long-lived access keys to AWS IAM Identity Center.

### What the Proposal Covers

- Executive summary with business impact framing
- Risk narrative for long-lived access keys (referencing SOC 2 CC6.1, CC6.2 and Verizon DBIR 2023 data)
- Full technical comparison: IAM Users vs IAM Identity Center across 12 dimensions
- Plain-language explanation of how IAM Identity Center works
- 4-week implementation roadmap with risk mitigation
- Cost-benefit analysis (spoiler: IAM Identity Center is free; a credential breach costs $4.45M on average)

### Deliverable


| File                                    | Description              |
| --------------------------------------- | ------------------------ |
| `part3/iam-identity-center-proposal.md` | Complete client proposal |


---

## Part 4 — AI Transcript

The complete, unedited transcript of all AI interactions used during this assessment is in `transcript/ai-transcript.md`.

It includes:

- Every prompt sent, in full
- Every AI response received
- Iteration commentary explaining why each prompt was structured the way it was
- Overall reflection on prompting strategy and the human judgment layer

### Prompting Strategy Summary

My approach treated AI as a senior execution partner, not an answer machine. Every prompt specified: the expert persona, exact output format requirements, named resources/functions, and minimum quality thresholds. Goal-oriented prompts ("design a system that does X") were avoided in favour of output-oriented prompts ("produce these exact Terraform resources with these exact attributes"). The human layer — architectural judgment, priority decisions, critique validation, and identifying AI blind spots — is documented in the analysis sections throughout.

---

## Technical Assumptions

The following assumptions were made where the assessment specification was ambiguous:

1. **Single AWS Region (us-east-1)** — multi-region DR is flagged as a gap in the architecture critique and roadmapped for Q2, but is out of scope for this design exercise.
2. **AWS Organizations with separate accounts per environment** — the design assumes Production, Development, and Shared Services run in separate AWS accounts under a common Organization, which is AWS best practice.
3. **Terraform state in S3 + DynamoDB locking** — assumed for all Terraform code; backend configuration is environment-specific and not hardcoded.
4. **IAM Identity Center using existing IdP** — the client proposal assumes Google Workspace or Okta is already in use, which is standard for Series A SaaS companies.
5. **50-account organization** — used as the scaling baseline for all multi-account architecture decisions.

---

## How to Run the Terraform Code

# Clone the repo

git clone  
cd compliance-foundry-assessment  

# Part 2.1 — Reactive Remediation

cd part2/2.1-reactive-remediation/terraform  
terraform init  
terraform plan -var="security_team_email=[security@yourcompany.com](mailto:security@yourcompany.com)" \  
               -var="organization_id=o-xxxxxxxxxx" \  
               -var='member_account_ids=["111111111111","222222222222"]'  

# Part 2.2 — Preventive SCPs

cd ../../2.2-preventive-architecture/terraform  
terraform init  
terraform plan -var="org_root_id=r-xxxx" \  
               -var="prod_ou_id=ou-xxxx-xxxxxxxx"

> ⚠️ Note: SCP changes affect all accounts in your AWS Organization. Always test in a non-production OU first. The `DenyOpenSecurityGroups` SCP should be applied to a test OU before attaching to Root.

---

## Contact

**[Your Name]**  
[arpitpandey175ad@gmail.com](mailto:arpitpandey175ad@gmail.com)  
[https://www.linkedin.com/in/arpit--pandey/](https://www.linkedin.com/in/arpit--pandey/)  
[https://github.com/arpitpandeygit/](https://github.com/arpitpandeygit/)