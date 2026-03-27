# AWS Hub-and-Spoke Network Architecture
## Enterprise Infrastructure Reference Document

**Document Version:** 1.0  
**Classification:** Internal — Client Confidential  
**AWS Region:** us-east-1 (Northern Virginia)  
**Architecture Pattern:** Hub-and-Spoke with Centralized Inspection  

---

## 1. Architecture Overview

This document describes the production-grade hub-and-spoke network topology deployed on AWS, anchored by a central AWS Transit Gateway (TGW). The design enforces a security-first posture by centralizing all traffic inspection through a dedicated Inspection VPC running AWS Network Firewall, while maintaining operational isolation between workload environments through strict route table segmentation.

The architecture comprises five VPCs interconnected through a single Transit Gateway operating as the network hub. All inter-VPC (east-west) and internet-bound (north-south) traffic is subject to mandatory firewall inspection before reaching its destination. No workload VPC has direct internet access — all outbound connectivity is funnelled through the Egress VPC, which is the sole VPC containing an Internet Gateway.

### Design Rationale

The hub-and-spoke model was selected over a full-mesh VPC peering topology for the following reasons:

**Operational simplicity at scale.** A full-mesh topology requires n(n-1)/2 peering connections, which grows quadratically as VPCs are added. The TGW-hub model requires a single attachment per VPC, reducing operational overhead and enabling centralized routing policy management.

**Mandatory centralized inspection.** Peering connections do not support transitive routing, which makes enforcing a centralized firewall impractical. The TGW-based design ensures that all traffic — regardless of source or destination — traverses the Inspection VPC, making policy enforcement consistent and auditable.

**Security zone enforcement at the network layer.** Route tables attached to the TGW act as the enforcement plane for security zone boundaries. Violations cannot occur through misconfigured security groups alone; traffic must be explicitly permitted in the routing layer before it can reach a destination.

---

## 2. Network Segmentation and Security Zones

The architecture defines four distinct security zones. Each zone maps to one or more VPCs and is enforced through a combination of TGW route table policy, security group rules, and AWS Network Firewall rule groups.

### Zone Definitions

| Zone | VPCs in Zone | Trust Level | Key Controls |
|---|---|---|---|
| **Untrusted** | Public Internet | None | IGW ingress filtering, AWS WAF, Shield Advanced |
| **DMZ** | Inspection VPC, Egress VPC | Low | Network Firewall, NAT Gateway, no direct spoke access |
| **Trusted** | Production VPC, Development VPC | High | TGW spoke RT, Security Groups, IMDSv2 enforcement |
| **Management** | Shared Services VPC | Elevated | Restricted routing, VPC Flow Logs, AWS Config rules |

### Subnet Tiering

Within each spoke VPC, subnets are tiered by function to enforce the principle of least-privilege at the network level. Subnets in lower tiers cannot initiate connections to subnets in higher tiers without an explicit security group rule permitting the reverse flow.

| Tier | Subnet Class | Typical Workloads | Internet Reachable |
|---|---|---|---|
| Tier 1 | Public | Load balancers, bastion hosts, CI/CD runners | Inbound via IGW (Egress VPC only) |
| Tier 2 | Application/Private | Compute (ECS, Lambda, EC2), microservices | Outbound via NAT only |
| Tier 3 | Data | RDS, ElastiCache, Elasticsearch | No — isolated to Tier 2 ingress only |

All TGW attachment subnets are provisioned as dedicated `/28` blocks, separate from all workload subnets. This limits the blast radius of a compromised ENI and prevents route table pollution.

---

## 3. CIDR Allocation

All address ranges comply with RFC 1918. The allocation follows a structured scheme: the `10.x.0.0/16` blocks are assigned per-VPC, with `10.0.0.0` reserved for the inspection layer and incrementing by environment thereafter. This scheme supports up to 255 distinct VPCs within the `10.0.0.0/8` supernet before expansion is required.

### VPC Summary Table

| VPC | CIDR Block | Zone | Availability Zones | Purpose |
|---|---|---|---|---|
| Inspection VPC | `10.0.0.0/16` | DMZ | us-east-1a / 1b | Centralized firewall enforcement |
| Production VPC | `10.1.0.0/16` | Trusted | us-east-1a / 1b | Production workloads |
| Development VPC | `10.2.0.0/16` | Trusted | us-east-1a / 1b | Non-production environments |
| Shared Services VPC | `10.3.0.0/16` | Management | us-east-1a / 1b | DNS, AD, monitoring, bastion |
| Egress VPC | `10.4.0.0/16` | DMZ | us-east-1a / 1b | NAT Gateway, Internet Gateway |

### Subnet Detail Table

| VPC | Subnet | AZ | CIDR | Function |
|---|---|---|---|---|
| Inspection | TGW Attach A | us-east-1a | `10.0.0.0/28` | TGW ENI — AZ-a |
| Inspection | Firewall A | us-east-1a | `10.0.1.0/28` | ANF endpoint — AZ-a |
| Inspection | TGW Attach B | us-east-1b | `10.0.2.0/28` | TGW ENI — AZ-b |
| Inspection | Firewall B | us-east-1b | `10.0.3.0/28` | ANF endpoint — AZ-b |
| Production | Public A | us-east-1a | `10.1.1.0/24` | ALB, WAF |
| Production | Application A | us-east-1a | `10.1.2.0/24` | ECS, Lambda, EC2 |
| Production | Data A | us-east-1a | `10.1.3.0/24` | RDS, ElastiCache |
| Production | Public B | us-east-1b | `10.1.11.0/24` | ALB, WAF |
| Production | Application B | us-east-1b | `10.1.12.0/24` | ECS, Lambda, EC2 |
| Production | Data B | us-east-1b | `10.1.13.0/24` | RDS, ElastiCache |
| Development | Public A | us-east-1a | `10.2.1.0/24` | CI/CD, test ALB |
| Development | Private A | us-east-1a | `10.2.2.0/24` | Dev workloads |
| Development | Public B | us-east-1b | `10.2.11.0/24` | CI/CD, test ALB |
| Development | Private B | us-east-1b | `10.2.12.0/24` | Dev workloads |
| Shared Services | Public A | us-east-1a | `10.3.1.0/24` | Bastion, SSM |
| Shared Services | Private A | us-east-1a | `10.3.2.0/24` | Route53, AD, Monitoring |
| Shared Services | Public B | us-east-1b | `10.3.11.0/24` | Bastion, SSM |
| Shared Services | Private B | us-east-1b | `10.3.12.0/24` | Route53, AD, Monitoring |
| Egress | Public A | us-east-1a | `10.4.1.0/24` | NAT Gateway-A, EIP-A |
| Egress | TGW Attach A | us-east-1a | `10.4.2.0/28` | TGW ENI — AZ-a |
| Egress | Public B | us-east-1b | `10.4.11.0/24` | NAT Gateway-B, EIP-B |
| Egress | TGW Attach B | us-east-1b | `10.4.12.0/28` | TGW ENI — AZ-b |

### CIDR Growth Headroom

Each `/16` VPC block provides 65,534 usable host addresses across 256 potential `/24` subnets, providing substantial headroom for subnet expansion without requiring re-addressing. Future VPCs should be allocated from the `10.5.0.0/16` – `10.254.0.0/16` range following the same incrementing convention.

---

## 4. Traffic Flow Patterns

### 4.1 North-South Traffic (Internet-Bound)

North-south traffic describes any flow that crosses the boundary between the AWS environment and the public internet. All such flows — both inbound and outbound — are subject to mandatory Network Firewall inspection.

**Outbound (egress) flow — workload to internet:**

```
Workload (Spoke VPC)
  → TGW [Spoke Route Table: 0.0.0.0/0 → Inspection VPC Attachment]
    → Inspection VPC TGW Subnet
      → AWS Network Firewall (stateful inspection, L7 filtering)
        → Inspection VPC TGW Subnet (post-inspection)
          → TGW [Inspection Route Table: 0.0.0.0/0 → Egress VPC Attachment]
            → Egress VPC TGW Subnet
              → NAT Gateway (Elastic IP)
                → Internet Gateway
                  → Public Internet
```

Traffic is never permitted to route from a spoke directly to the Egress VPC attachment. The Spoke Route Table's default route points exclusively to the Inspection VPC. The Inspection Route Table's default route then forwards clean traffic to the Egress VPC. This two-hop design ensures inspection cannot be bypassed even if a routing misconfiguration occurs in a single table.

**Inbound (ingress) flow — internet to workload:**

Inbound traffic from the internet is handled at the application layer by load balancers in the Production VPC's public subnets, fronted by AWS WAF and optionally Shield Advanced. There is no direct inbound path from the internet to private application or data subnets. All ingress terminates at the load balancer tier.

### 4.2 East-West Traffic (Inter-VPC)

East-west traffic describes flows between spoke VPCs — for example, a Production service calling a DNS resolver or LDAP endpoint hosted in the Shared Services VPC.

**Inter-VPC flow — Production to Shared Services:**

```
Production Workload (10.1.2.x)
  → TGW [Spoke Route Table: 10.3.0.0/16 → Inspection VPC Attachment]
    → Inspection VPC TGW Subnet
      → AWS Network Firewall (stateful inspection)
        → Inspection VPC TGW Subnet (post-inspection)
          → TGW [Inspection Route Table: 10.3.0.0/16 → Shared Services Attachment]
            → Shared Services VPC
              → Target Service (DNS, AD, monitoring)
```

All east-west traffic traverses the firewall, regardless of whether the source and destination are in the same trust zone. This eliminates any implicit trust between spoke VPCs and ensures that lateral movement by a compromised workload is always subject to inspection and logging.

**Blocked flows (by design):**

- Direct VPC-to-VPC routing without traversing the Inspection VPC is not possible — the Spoke Route Table does not contain any spoke-to-spoke routes.
- The Development VPC cannot route directly to the Production VPC's data subnets. Any cross-environment access requires an explicit Network Firewall rule permitting the flow, which generates an audit trail.
- There is no route from any spoke VPC to the Egress VPC's public subnets. Outbound NAT is only available via the TGW-enforced inspection path.

---

## 5. Security Controls and Isolation Boundaries

### Transit Gateway Route Tables

Two route tables provide the primary enforcement boundary:

**Spoke Route Table** — associated with all spoke VPC attachments (Production, Development, Shared Services, Egress). Its default route (`0.0.0.0/0`) points to the Inspection VPC attachment. Specific RFC 1918 prefixes for each spoke are present as static routes pointing to their respective attachments. A blackhole route for `10.0.0.0/8` is inserted to silently drop any traffic destined for an unrouted subnet, preventing accidental inter-spoke communication.

**Inspection Route Table** — associated with the Inspection VPC attachment only. Contains specific spoke CIDR routes pointing back to their attachments (enabling return traffic post-inspection) and a default route pointing to the Egress VPC attachment for internet-bound traffic.

### AWS Network Firewall

AWS Network Firewall is deployed in each AZ of the Inspection VPC with the following rule group hierarchy:

| Rule Group | Type | Purpose |
|---|---|---|
| Stateless default deny | Stateless | Drop all traffic not matched by subsequent rules |
| Protocol allowlist | Stateless | Permit TCP/443, TCP/80, UDP/53, TCP/22 (scoped) |
| Domain allowlist | Stateful | Permit outbound HTTPS to approved domain patterns |
| TLS inspection | Stateful | Decrypt, inspect, and re-encrypt HTTPS flows |
| IDS/IPS rules | Stateful | AWS-managed threat intelligence rule groups |
| East-west policy | Stateful | Per-zone inter-VPC rules (e.g., Dev cannot reach Prod data tier) |

VPC Flow Logs are enabled on all VPCs and delivered to a dedicated S3 bucket with server-side encryption. Network Firewall alert logs are delivered to CloudWatch Logs and optionally forwarded to a SIEM.

### Additional Security Layers

- **IMDSv2 enforcement:** All EC2 instances are required to use IMDSv2 via a Service Control Policy (SCP), preventing SSRF-based metadata credential theft.
- **VPC endpoint policy:** AWS service endpoints (S3, SSM, ECR, Secrets Manager) are deployed in each spoke VPC with resource-based policies limiting access to the owning account.
- **Security group baseline:** A deny-all default security group is applied to all new ENIs. Workload security groups grant the minimum required access using prefix lists or security group IDs rather than CIDR ranges.
- **AWS Config rules:** Continuous compliance monitoring for public subnet resource exposure, security group rule sprawl, and unencrypted EBS volumes.

---

## 6. Scalability Considerations

### Adding New Spoke VPCs

The architecture is designed to onboard new spoke VPCs with minimal changes to the core routing infrastructure. The onboarding procedure for a new spoke is as follows:

1. Allocate a new `/16` CIDR block from the `10.x.0.0` range (next available: `10.5.0.0/16`).
2. Create the VPC with the standard subnet structure (public, private, TGW attach per AZ).
3. Create a TGW attachment and associate it with the **Spoke Route Table**.
4. Add a static route for the new VPC's CIDR to the **Inspection Route Table**, pointing to the new attachment.
5. Add the new VPC's CIDR as a static route to the **Spoke Route Table** pointing to the new attachment, for return traffic.
6. Add the new VPC's CIDR as a propagated or static route across all existing spoke attachments if inter-spoke communication is required.
7. Author new Network Firewall rule groups scoped to the new VPC's zone classification and attach them to the Firewall policy.

No changes to existing VPC routing are required during onboarding, as the default route in each spoke already points to the inspection path.

### Multi-Region Expansion

For workloads requiring multi-region presence, the preferred pattern is to deploy a second Transit Gateway in the target region and establish a TGW peering connection between the two. The inter-region peering link is treated as an additional spoke attachment on each end, with inspection enforced on both sides. CIDR blocks should be allocated from a non-overlapping range (e.g., `10.x.0.0/16` for us-east-1 and `172.16.x.0/16` for eu-west-1) to avoid route ambiguity across the peering link.

### Bandwidth and Throughput

The AWS Transit Gateway supports up to 50 Gbps of aggregate bandwidth per Availability Zone attachment. AWS Network Firewall scales automatically to match traffic volume with no pre-provisioning required. NAT Gateway bandwidth scales to 45 Gbps per gateway; for workloads consistently exceeding 30 Gbps of egress, additional NAT Gateways should be provisioned in the Egress VPC with traffic distributed using weighted routing at the application layer.

---

## 7. Design Decisions and Alternatives Considered

| Decision | Chosen Approach | Alternative Considered | Rationale |
|---|---|---|---|
| Hub connectivity | AWS Transit Gateway | VPC Peering mesh | TGW scales linearly; peering is quadratic. Peering cannot support centralized inspection. |
| Inspection placement | Dedicated Inspection VPC | Inline inspection in each spoke | Centralized inspection ensures consistent policy; per-spoke deployment duplicates cost and creates policy drift risk. |
| Internet egress | Single Egress VPC with NAT GW | Per-VPC NAT Gateways | Centralized egress reduces Elastic IP sprawl and consolidates outbound traffic logging to a single point. |
| Firewall engine | AWS Network Firewall | Palo Alto VM-Series, Fortinet | ANF is managed, scales automatically, and integrates natively with TGW Gateway Load Balancer patterns; third-party appliances require additional lifecycle management. |
| Routing enforcement | TGW route tables (network layer) | Security group rules only | Route table enforcement cannot be bypassed by application-layer misconfiguration; security groups alone are insufficient as a zone boundary. |
| AZ redundancy | Dual-AZ across all VPCs | Single-AZ for dev/inspection | AZ failure of any single component (NAT GW, Firewall endpoint) would affect all traffic traversing that path; dual-AZ is required for production-grade availability. |

---

*Document prepared for enterprise client handoff. All CIDR ranges, account IDs, and region designations should be validated against the deployed environment prior to distribution.*
