# AWS IAM Identity Center Migration Proposal

## Preparing Your Series A SaaS Company for SOC 2 Type II Compliance

---

## Executive Summary

Your current IAM setup—individual users with long-lived programmatic access keys and no enforced MFA—represents the #1 finding category in SOC 2 Type II audits for Series A SaaS companies, and it will halt your audit unless addressed before the window opens.

We recommend migrating to AWS IAM Identity Center before your SOC 2 engagement begins. This shift moves you from static, long-lived credentials to time-bound, session-based access provisioned through your existing identity provider (Google Workspace or Okta). The migration is low-risk, takes four weeks, is essentially free, and eliminates the credential management finding entirely—turning a compliance liability into an auditor strength.

In 60 days, your organization will have: centralized identity management tied to your existing directory, automatic credential expiration (no manual rotation), enforced MFA on every access request, and a complete audit trail of who accessed what and when. Your engineers get a better experience (simpler login, fewer password managers). Your SOC 2 audit proceeds without friction.

---

## The Problem with Long-Lived Access Keys

Long-lived programmatic access keys are credentials waiting to be leaked. Your engineers have keys in environment variables, in CI/CD pipelines, potentially in GitHub secrets, and almost certainly in local AWS configuration files they haven't rotated in months or years. Every copy of that key is a potential breach vector.

The industry data is stark: 80% of cloud breaches involve compromised credentials, according to the Verizon Data Breach Investigations Report (2023). For SaaS companies, the average cost of a cloud credential breach is $4.45 million (IBM Cost of a Data Breach 2023).

More immediately, SOC 2 Type II explicitly requires controls under CC6.1 (access provisioning) and CC6.2 (access restriction). These controls demand that access credentials be issued through a formal process, that access be revoked promptly when no longer needed, and that credentials have defined lifetimes. Long-lived access keys fail both controls by design—there is no "provisioning process," and the credential never expires on its own.

Your SOC 2 auditor will request a complete inventory of all active access keys, their creation date, and their last rotation date. That spreadsheet will be a red flag for every key older than 90 days. The auditor will ask: "How do you ensure credentials rotate?" Your answer—"engineers rotate them manually when they remember"—will fail the audit and require a remediation plan before you can achieve compliance.

---

## Technical Comparison: IAM Users vs. IAM Identity Center

|Dimension|IAM Users (Current State)|IAM Identity Center (Recommended)|
|---|---|---|
|**Credential Type**|Long-lived access keys (never expire)|Short-lived session tokens (1–8 hours)|
|**Credential Lifetime**|Manual rotation or indefinite|Automatic expiration; no manual rotation needed|
|**MFA Enforcement**|Optional; enforcement not guaranteed|Mandatory on every login; enforced by identity provider|
|**Access Provisioning Speed**|Manual IAM policy attachment (days)|Automated via permission sets; seconds to propagate|
|**Access Deprovisioning**|Manual key deletion; can take hours to audit|Automatic; engineer loses access instantly upon removal from directory|
|**Audit Trail Quality**|Limited; no clear "who provisioned this?" trail|Complete; shows who requested access, when, and for what role|
|**Cross-Account Access Method**|Cross-account roles + key management|Federated access via Identity Center; single sign-on|
|**SOC 2 CC6.1 Compliance (Access Provisioning)**|Fails; no formal provisioning workflow|Passes; formal request-approval-provision flow via IdP|
|**SOC 2 CC6.2 Compliance (Access Restriction)**|Fails; credentials don't expire automatically|Passes; credentials expire on schedule; auditor can verify|
|**Developer Experience**|Run `aws configure`, paste access key/secret daily|Run `aws sso login` once per day; credentials cached automatically|
|**Cost**|Free|Free (no per-user charge as of 2023)|
|**Blast Radius if Compromised**|Indefinite; attacker has full access until key is manually rotated|Limited to session token lifetime (8 hours max)|

---

## How IAM Identity Center Works

IAM Identity Center consolidates identity and access management into a single control plane. Here's how it operates in practice:

**Identity Source**: Identity Center connects to your existing identity provider—Google Workspace, Okta, or Microsoft Entra—with a one-time setup. You don't create new accounts for engineers; they use their existing directory login. This eliminates shadow credentials and ensures onboarding/offboarding happens in one place.

**Permission Sets**: You define access templates called "permission sets" once and apply them to multiple accounts. For example, you create a "Developer" permission set that grants read-only EC2 access, full Lambda deployment rights, and RDS read-only. You create a "DevOps Admin" permission set with broader privileges. You then assign engineers to these permission sets across your AWS accounts. When you need to change what "Developer" means, you update one permission set, and the change applies to all 50 engineers using it in all 10 accounts instantly.

**Session-Based Credentials**: When an engineer needs access, they run `aws sso login` in their terminal. This redirects them to your company's SSO portal (or their identity provider). They authenticate with their directory password and MFA device (Google Authenticator, YubiKey, etc.). Upon success, they're issued temporary credentials valid for 1–8 hours (you choose). These credentials are cached locally and used automatically for every AWS CLI or SDK call. When the session expires, they run `aws sso login` again.

**Access Portal**: Engineers visit a central URL (e.g., `https://yourcompany.awsapps.com/start`) and see all AWS accounts and roles they're permitted to access. They click a button to access an account and role; the console opens with credentials already filled in. No manual credential copy-paste. No secrets in browsers.

**Flow**:

```
Engineer runs: aws sso login
     ↓
Redirected to identity provider (Google Workspace/Okta)
     ↓
Authenticates with password + MFA
     ↓
Identity Center issues 8-hour temporary credentials
     ↓
Cached on engineer's machine; ready to use
     ↓
Engineer runs: aws ec2 describe-instances (auto-authenticated)
     ↓
8 hours later: credentials expire automatically
     ↓
Engineer runs: aws sso login (cycle repeats)
```

For CI/CD pipelines, you configure Identity Center to issue credentials to your GitHub Actions, GitLab CI, or Jenkins runners via a similar token exchange flow. No hardcoded secrets in pipeline configs—each deployment gets fresh, temporary credentials.

---

## Implementation Roadmap

| Week       | Phase                    | Tasks                                                                                                                                                                                                                                                                                                                                                                     | Risk Mitigation                                                                                                                                                                                                             |
| ---------- | ------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Week 1** | **Assessment & Setup**   | Inventory all IAM users and access keys; identify all CI/CD pipelines using credentials; connect your Google Workspace/Okta directory to Identity Center; create permission sets mirroring current access roles (Developer, Admin, DevOps, etc.); set up the SSO portal.                                                                                                  | If you discover undocumented services using keys, you have time to redirect them before migration. Keep a "dependency map" of every service that needs credentials.                                                         |
| **Week 2** | **Parallel Run**         | Invite a pilot group (3–5 engineers) to test SSO login and console access; verify they can deploy code, access databases, and run CLI commands; monitor for any breakage; adjust permission set definitions if necessary.                                                                                                                                                 | If test engineers hit permission gaps, refine permission sets in real-time. The pilot group can still use old IAM keys as fallback—nothing is deleted yet. Maintain both systems in parallel.                               |
| **Week 3** | **Migration**            | Announce full cutover; all engineers begin using `aws sso login` instead of old keys; disable (do not delete) old IAM user access keys; monitor CloudWatch and CI/CD logs for broken integrations. Redirect any remaining hardcoded credentials in config files or pipeline variables to SSO-based token exchange.                                                        | Keep old keys disabled but not deleted for 48 hours as a rollback plan. If a pipeline breaks, you can re-enable keys temporarily while you fix the integration. Run a "war room" with on-call engineers the first 24 hours. |
| **Week 4** | **Cutover & Audit Prep** | Delete old IAM users; verify no dependencies remain; run a final audit of access logs to confirm all access is now flowing through Identity Center; generate a SOC 2 artifact package showing: permission set definitions, MFA enforcement, credential expiration policy, audit logs showing > 90 days of compliant access. Prepare compliance evidence for your auditor. | By this point, any breakage has been caught and fixed. The deletion of old users is the final, irreversible step. All evidence of compliance is already in your logs.                                                       |

---

## Cost-Benefit Analysis

### Cost Breakdown

|Item|Cost|Notes|
|---|---|---|
|**IAM Identity Center Service Fee**|$0|AWS provides the service at no charge.|
|**Per-User Licensing**|$0|As of 2023, AWS does not charge per-user fees for Identity Center.|
|**IdP Integration (Google Workspace/Okta)**|$0–Marginal|If you already use Google Workspace or Okta, integration is built-in. No new licensing tier required.|
|**Engineering Time (4-week migration)**|$15,000–$25,000|Estimated 2–3 weeks of engineering effort (your team + AWS support). Billed internally.|
|**SOC 2 Finding Remediation (if not done proactively)**|$15,000–$50,000|Auditor re-engagement to verify remediation; audit delay; potential repeat findings.|
|**Cost of Credential Breach (alternative scenario)**|$4,450,000|IBM Cost of a Data Breach 2023: average cost of a cloud credential breach for a mid-market SaaS company. Includes incident response, notification, regulatory fines, and business disruption.|

### ROI Summary

IAM Identity Center is free to use, requires 4 weeks of engineering time to implement, and eliminates the highest-risk SOC 2 finding category in a single project. The alternative—a credential breach—costs an average of $4.45 million. For a Series A company, this is the highest-ROI security investment available: you spend roughly $20,000 to prevent a $4.45 million event. The math is unmistakable.

---

## Recommended Next Steps

1. **Week 1 (CTO)**: Schedule a 30-minute kickoff call with your AWS account team or a trusted AWS Solutions Architect to review your current IAM user inventory and confirm Identity Center is appropriate for your scale. AWS can provide implementation guidance and access to documentation specific to your IdP (Google Workspace vs. Okta).
2. **Week 1 (Engineering Lead)**: Conduct an inventory of all active IAM users and all services/pipelines that consume programmatic credentials. Document any "hidden" systems (Lambda functions, EC2 instances, third-party integrations) that may use long-lived keys. This is critical for identifying what needs to migrate in Week 3.
3. **Week 1 (Security/Compliance Lead)**: Notify your SOC 2 audit firm that you are implementing Identity Center before the audit window. Ask them to confirm this addresses CC6.1 and CC6.2, and request their preferred format for evidence (audit logs, policy screenshots, etc.).
4. **Week 2 (Engineering)**: After the pilot group completes testing, document any permission set adjustments and create a runbook for engineers on how to use `aws sso login`. Include troubleshooting steps and a support contact for access issues during the migration window.
5. **Week 4 (CTO)**: Schedule a pre-audit meeting with your SOC 2 auditor 1–2 weeks before your formal audit window to walk through the IAM Identity Center setup, share the 90+ day audit log, and confirm they have all evidence needed. This prevents last-minute surprises during the formal audit.

---

**Contact us to begin your migration. We can have you audit-ready in four weeks.**