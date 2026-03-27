graph TD
    subgraph OrgHierarchy["📊 AWS Organizations Hierarchy"]
        Root["🏢 AWS Organization Root"]
        
        subgraph Management["Management Account"]
            MgmtAcct["Management Account<br/>ID: 111111111111"]
        end
        
        subgraph SecurityOU["🔒 Security OU"]
            SecurityTooling["Security Tooling Account<br/>ID: 222222222222"]
            LogArchive["Log Archive Account<br/>ID: 333333333333"]
        end
        
        subgraph ProdOU["⚙️ Production OU<br/>SCP: DenySecurityGroupChangesWithoutTag"]
            ProdAcct1["Prod Account 1<br/>ID: 444444444444"]
            ProdAcct2["Prod Account 2<br/>ID: 555555555555"]
        end
        
        subgraph DevOU["🔧 Development OU"]
            DevAcct1["Dev Account 1<br/>ID: 666666666666"]
            DevAcct2["Dev Account 2<br/>ID: 777777777777"]
        end
        
        subgraph SandboxOU["🧪 Sandbox OU"]
            SandboxAcct["Sandbox Accounts<br/>ID: 888888888888+"]
        end
        
        Root --> Management
        Root --> SecurityOU
        Root --> ProdOU
        Root --> DevOU
        Root --> SandboxOU
    end
    
    subgraph SCPLayer["🛡️ SCP Enforcement Layer"]
        SCPDenyOpen["SCP: DenyOpenSecurityGroups<br/>Attached to ROOT<br/>Blocks 0.0.0.0/0 unless ApprovedChange=true"]
        SCPDenyTooling["SCP: DenySecurityToolingTampering<br/>Attached to ROOT<br/>Blocks GuardDuty/SecurityHub/Config/CloudTrail tampering"]
        SCPDenyChanges["SCP: DenySecurityGroupChangesWithoutTag<br/>Attached to PROD OU<br/>Requires ApprovedChange=true OR Terraform role"]
        
        Root -.->|Applies to all accounts| SCPDenyOpen
        Root -.->|Applies to all accounts| SCPDenyTooling
        ProdOU -.->|Prod-specific| SCPDenyChanges
    end
    
    subgraph ApprovedWorkflow["✅ Approved Change Workflow"]
        Engineer["👨‍💻 Engineer<br/>Submits request"]
        Ticket["🎫 Jira/ServiceNow Ticket<br/>Request SG change with CIDR"]
        CAB["🧑‍⚖️ Change Approval Board<br/>Reviews risk + compliance"]
        Approved["✓ APPROVED<br/>Ticket tagged: ApprovedChange=true"]
        Denied["✗ DENIED<br/>Change rejected"]
        
        CICD["CI/CD Pipeline<br/>GitHub Actions/Terraform Cloud"]
        TerraformRole["terraform-deploy-role<br/>Has SCP exception (ArnLike condition)"]
        Deploy["🚀 Deploy with ApprovedChange tag<br/>SCP allows action"]
        
        Engineer -->|Submit| Ticket
        Ticket -->|Review| CAB
        CAB -->|Yes| Approved
        CAB -->|No| Denied
        Approved -->|Trigger| CICD
        CICD -->|Assume| TerraformRole
        TerraformRole -->|Request has tag| Deploy
    end
    
    subgraph GuardrailMonitoring["📋 Guardrail Monitoring & Compliance"]
        CloudTrail["☁️ CloudTrail<br/>All API calls logged"]
        Config["AWS Config Rules<br/>restricted-common-ports<br/>vpc-sg-open-only-to-authorized-ports"]
        SecurityHub["🔍 Security Hub<br/>Aggregates findings<br/>Real-time compliance posture"]
        FirewallMgr["🔥 AWS Firewall Manager<br/>Enforces baseline SG policies<br/>Org-wide compliance"]
        ComplianceScore["📊 Compliance Score<br/>SOC 2 auditor-ready reports"]
        
        Deploy -->|Logs change| CloudTrail
        CloudTrail -->|Feeds| Config
        CloudTrail -->|Feeds| SecurityHub
        Config -->|Non-compliant resources| SecurityHub
        FirewallMgr -->|Baseline enforcement| ProdOU
        SecurityHub -->|Aggregates findings| ComplianceScore
    end
    
    subgraph PreventionFirst["🛑 Prevention-First Results"]
        PreventUnauth["Unauthorized changes blocked at API<br/>Zero change latency cost"]
        AuditReady["Full audit trail ready<br/>for SOC 2 compliance"]
        NoRemediation["Fewer drift events<br/>Reactive system as safety net only"]
        
        SCPLayer --> PreventUnauth
        GuardrailMonitoring --> AuditReady
        SCPLayer --> NoRemediation
    end
    
    Denied -.->|No deployment| CICD
    
    style OrgHierarchy fill:#e3f2fd
    style SCPLayer fill:#fff3e0
    style ApprovedWorkflow fill:#e8f5e9
    style GuardrailMonitoring fill:#f3e5f5
    style PreventionFirst fill:#ffebee