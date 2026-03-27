%%{init: {
    "theme": "base",
    "themeVariables": {
      "primaryColor": "#0d1b2a",
      "primaryTextColor": "#e2e8f0",
      "primaryBorderColor": "#334155",
      "lineColor": "#94a3b8",
      "secondaryColor": "#1e293b",
      "tertiaryColor": "#0f172a",
      "background": "#0d1b2a",
      "mainBkg": "#1e293b",
      "nodeBorder": "#475569",
      "clusterBkg": "#0f172a",
      "clusterBorder": "#334155",
      "titleColor": "#f8fafc",
      "edgeLabelBackground": "#1e293b",
      "fontFamily": "monospace"
    }
  }}%%
  
  flowchart TB
  
      %% ============================================================
      %% AWS HUB-AND-SPOKE NETWORK TOPOLOGY
      %% Enterprise Reference Architecture — Region: us-east-1
      %% ============================================================
  
      classDef trusted     fill:#052e16,stroke:#16a34a,color:#bbf7d0,stroke-width:1.5px
      classDef dmz         fill:#0c1a3a,stroke:#3b82f6,color:#bfdbfe,stroke-width:1.5px
      classDef management  fill:#1e1b4b,stroke:#818cf8,color:#e0e7ff,stroke-width:1.5px
      classDef untrusted   fill:#1c0505,stroke:#dc2626,color:#fecaca,stroke-width:1.5px
      classDef tgwCore     fill:#1c0a00,stroke:#f97316,color:#fed7aa,stroke-width:2px
      classDef firewall    fill:#0f0f0f,stroke:#f43f5e,color:#ffe4e6,stroke-width:2px
      classDef igwNode     fill:#042f2e,stroke:#14b8a6,color:#99f6e4,stroke-width:1.5px
      classDef rtTable     fill:#1a1a2e,stroke:#6366f1,color:#c7d2fe,stroke-width:1px,stroke-dasharray:4 2
      classDef natNode     fill:#0a1628,stroke:#38bdf8,color:#bae6fd,stroke-width:1px
  
      %% ─────────────────────────────────────────────
      %% INTERNET (UNTRUSTED ZONE)
      %% ─────────────────────────────────────────────
      subgraph UNTRUSTED["🔴  UNTRUSTED ZONE"]
          direction TB
          INET(["🌐  Public Internet"])
      end
  
      %% ─────────────────────────────────────────────
      %% EGRESS VPC  — DMZ Zone  — 10.4.0.0/16
      %% ─────────────────────────────────────────────
      subgraph EGRESS_VPC["🟠  DMZ ZONE  ·  Egress VPC  ·  10.4.0.0/16"]
          direction TB
          IGW["🔀  Internet Gateway\n── Only IGW in topology ──"]
  
          subgraph EG_AZ1["AZ: us-east-1a"]
              direction TB
              EG_PUB_A["Public Subnet  10.4.1.0/24\nNAT Gateway-A  ·  Elastic IP-A"]
              EG_TGW_A["TGW Attach Subnet  10.4.2.0/28"]
          end
  
          subgraph EG_AZ2["AZ: us-east-1b"]
              direction TB
              EG_PUB_B["Public Subnet  10.4.11.0/24\nNAT Gateway-B  ·  Elastic IP-B"]
              EG_TGW_B["TGW Attach Subnet  10.4.12.0/28"]
          end
      end
  
      %% ─────────────────────────────────────────────
      %% TRANSIT GATEWAY HUB  — Central Hub  — ASN 64512
      %% ─────────────────────────────────────────────
      subgraph TGW_HUB["⚡  TRANSIT GATEWAY HUB  ·  ASN 64512  ·  Centralized Routing"]
          direction LR
          TGW{{"AWS Transit\nGateway"}}
  
          subgraph TGW_RT["Route Tables"]
              direction TB
              RT_SPOKE["📋  Spoke Route Table\n0.0.0.0/0  →  Inspection VPC Attach\n10.0.0.0/8  →  Blackhole inter-zone\n10.1-3.0.0/16  →  Local Attachments"]
              RT_INSP["📋  Inspection Route Table\n0.0.0.0/0  →  Egress VPC Attach\n10.1.0.0/16  →  Production Spoke\n10.2.0.0/16  →  Development Spoke\n10.3.0.0/16  →  Shared Services Spoke"]
          end
      end
  
      %% ─────────────────────────────────────────────
      %% INSPECTION VPC  — DMZ Zone  — 10.0.0.0/16
      %% ─────────────────────────────────────────────
      subgraph INSP_VPC["🟠  DMZ ZONE  ·  Inspection VPC  ·  10.0.0.0/16"]
          direction TB
  
          subgraph INSP_AZ1["AZ: us-east-1a"]
              direction TB
              INSP_TGW_A["TGW Attach Subnet  10.0.0.0/28"]
              FW_A["Firewall Subnet  10.0.1.0/28"]
          end
  
          subgraph INSP_AZ2["AZ: us-east-1b"]
              direction TB
              INSP_TGW_B["TGW Attach Subnet  10.0.2.0/28"]
              FW_B["Firewall Subnet  10.0.3.0/28"]
          end
  
          ANF[["🛡️  AWS Network Firewall\n── Stateful IDS/IPS Engine ──\nStateless Rule Groups  ·  TLS Inspection\nDomain Allow/Block Lists  ·  Layer 7"]]
      end
  
      %% ─────────────────────────────────────────────
      %% PRODUCTION VPC  — Trusted Zone  — 10.1.0.0/16
      %% ─────────────────────────────────────────────
      subgraph PROD_VPC["🟢  TRUSTED ZONE  ·  Production VPC  ·  10.1.0.0/16"]
          direction TB
          PROD_ATT["TGW Attachment  10.1.0.0/28"]
  
          subgraph PROD_AZ1["AZ: us-east-1a"]
              direction TB
              P_PUB_A["Public Subnet  10.1.1.0/24\nALB  ·  AWS WAF  ·  Shield Adv"]
              P_APP_A["App Subnet  10.1.2.0/24\nECS Fargate  ·  Lambda  ·  EC2 ASG"]
              P_DB_A["Data Subnet  10.1.3.0/24\nRDS Multi-AZ  ·  ElastiCache"]
          end
  
          subgraph PROD_AZ2["AZ: us-east-1b"]
              direction TB
              P_PUB_B["Public Subnet  10.1.11.0/24\nALB  ·  AWS WAF  ·  Shield Adv"]
              P_APP_B["App Subnet  10.1.12.0/24\nECS Fargate  ·  Lambda  ·  EC2 ASG"]
              P_DB_B["Data Subnet  10.1.13.0/24\nRDS Multi-AZ  ·  ElastiCache"]
          end
      end
  
      %% ─────────────────────────────────────────────
      %% DEVELOPMENT VPC  — Trusted Zone  — 10.2.0.0/16
      %% ─────────────────────────────────────────────
      subgraph DEV_VPC["🟡  TRUSTED ZONE  ·  Development VPC  ·  10.2.0.0/16"]
          direction TB
          DEV_ATT["TGW Attachment  10.2.0.0/28"]
  
          subgraph DEV_AZ1["AZ: us-east-1a"]
              direction TB
              D_PUB_A["Public Subnet  10.2.1.0/24\nCI/CD Runners  ·  Test ALB"]
              D_PRIV_A["Private Subnet  10.2.2.0/24\nDev Workloads  ·  Code Artifact"]
          end
  
          subgraph DEV_AZ2["AZ: us-east-1b"]
              direction TB
              D_PUB_B["Public Subnet  10.2.11.0/24\nCI/CD Runners  ·  Test ALB"]
              D_PRIV_B["Private Subnet  10.2.12.0/24\nDev Workloads  ·  Code Artifact"]
          end
      end
  
      %% ─────────────────────────────────────────────
      %% SHARED SERVICES VPC  — Management Zone  — 10.3.0.0/16
      %% ─────────────────────────────────────────────
      subgraph SS_VPC["🔵  MANAGEMENT ZONE  ·  Shared Services VPC  ·  10.3.0.0/16"]
          direction TB
          SS_ATT["TGW Attachment  10.3.0.0/28"]
  
          subgraph SS_AZ1["AZ: us-east-1a"]
              direction TB
              S_PUB_A["Public Subnet  10.3.1.0/24\nBastion Host  ·  AWS Systems Manager"]
              S_PRIV_A["Private Subnet  10.3.2.0/24\nRoute 53 Resolver  ·  AWS AD\nPrometheus  ·  Grafana  ·  SIEM"]
          end
  
          subgraph SS_AZ2["AZ: us-east-1b"]
              direction TB
              S_PUB_B["Public Subnet  10.3.11.0/24\nBastion Host  ·  AWS Systems Manager"]
              S_PRIV_B["Private Subnet  10.3.12.0/24\nRoute 53 Resolver  ·  AWS AD\nPrometheus  ·  Grafana  ·  SIEM"]
          end
      end
  
      %% ============================================================
      %% CONNECTIONS
      %% ============================================================
  
      %% North-South: Internet → Egress VPC
      INET <-->|"North-South Traffic\n[HTTP/HTTPS/TCP]"| IGW
      IGW --> EG_PUB_A
      IGW --> EG_PUB_B
      EG_TGW_A -->|"TGW Attach"| TGW
      EG_TGW_B -->|"TGW Attach"| TGW
  
      %% TGW ↔ Inspection VPC (forced inspection path)
      TGW <-->|"Inspection RT\nNorth-South"| INSP_TGW_A
      TGW <-->|"Inspection RT\nNorth-South"| INSP_TGW_B
      INSP_TGW_A --> FW_A --> ANF
      INSP_TGW_B --> FW_B --> ANF
  
      %% TGW ↔ Spoke VPCs (East-West)
      TGW <-->|"Spoke RT\nEast-West"| PROD_ATT
      TGW <-->|"Spoke RT\nEast-West"| DEV_ATT
      TGW <-->|"Spoke RT\nEast-West"| SS_ATT
  
      %% Route table associations (logical, dotted)
      RT_SPOKE -..->|"Assoc: Prod / Dev / SS / Egress"| TGW
      RT_INSP  -..->|"Assoc: Inspection + Egress"| TGW
  
      %% Intra-VPC subnet connectivity
      PROD_ATT --> P_PUB_A & P_APP_A & P_DB_A
      PROD_ATT --> P_PUB_B & P_APP_B & P_DB_B
      DEV_ATT  --> D_PUB_A & D_PRIV_A
      DEV_ATT  --> D_PUB_B & D_PRIV_B
      SS_ATT   --> S_PUB_A & S_PRIV_A
      SS_ATT   --> S_PUB_B & S_PRIV_B
  
      %% ============================================================
      %% CLASS ASSIGNMENTS
      %% ============================================================
      class INET untrusted
      class IGW,EG_PUB_A,EG_PUB_B,EG_TGW_A,EG_TGW_B igwNode
      class INSP_TGW_A,INSP_TGW_B,FW_A,FW_B dmz
      class ANF firewall
      class TGW tgwCore
      class RT_SPOKE,RT_INSP rtTable
      class PROD_ATT,P_PUB_A,P_APP_A,P_DB_A,P_PUB_B,P_APP_B,P_DB_B trusted
      class DEV_ATT,D_PUB_A,D_PRIV_A,D_PUB_B,D_PRIV_B trusted
      class SS_ATT,S_PUB_A,S_PRIV_A,S_PUB_B,S_PRIV_B management