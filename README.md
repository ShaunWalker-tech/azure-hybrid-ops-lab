# Azure Hybrid Ops Lab: Patching + Active Directory with Terraform

A hands-on lab built to mirror a hybrid on-prem + Azure infrastructure role. Terraform builds the infrastructure. I did the operations work: patch management, remote scripting, Active Directory and Group Policy.

**Author:** Shaun Walker · Cloud Engineer · RHCSA · [linkedin.com/in/shaun-walker04](https://linkedin.com/in/shaun-walker04)

---

## What's in here

| Lab | What it shows | Real-world equivalent |
|---|---|---|
| **Lab 1: Patch management** | Patch scans, Critical/Security installs, a weekly maintenance window as code, remote PowerShell across servers | RMM tools like NinjaOne: patch policies, scheduled maintenance, scripting |
| **Lab 2: Active Directory + Group Policy** | Domain controller, OUs, users and groups, a GPO linked to an OU, a domain-joined client verified with `gpresult` | Day-to-day Windows identity and policy administration |

## Architecture

```
Resource group: rg-glabeast (East US 2)
└── VNet 10.10.0.0/16
    └── Subnet 10.10.1.0/24  ← NSG: RDP/SSH from my IP only
        ├── win-srv01  10.10.1.4  Windows Server 2022  (Domain Controller: lab.local)
        ├── rhel01     10.10.1.6  RHEL 9
        └── client01   10.10.1.5  Windows Server 2022  (domain-joined, Lab 2)

Maintenance configuration: mc-glabeast-weekly
  Sundays 2:00 AM CT · 3h55m window · Critical + Security · reboot if required
Cost guard: every VM auto-shuts down at 11 PM CT
```

All of it is defined in Terraform: `main.tf`, `variables.tf`, `outputs.tf`, `versions.tf`.

---

## Lab 1: Patch management with Azure Update Manager

**Built with Terraform**
- 2 VMs (Windows Server 2022 + RHEL 9) with `patch_mode = AutomaticByPlatform` so Update Manager controls patching
- A maintenance configuration (`InGuestPatch`) for **weekly Sunday 2 AM** patching, assigned to both VMs
- A nightly auto-shutdown schedule to control cost

**Operations performed (Azure CLI)**
```powershell
az vm assess-patches  -g rg-glabeast -n win-srv01
az vm install-patches -g rg-glabeast -n win-srv01 --maximum-duration PT2H `
  --reboot-setting IfRequired --classifications-to-include-win Critical Security
az vm run-command invoke -g rg-glabeast -n win-srv01 --command-id RunPowerShellScript `
  --scripts "Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 5; Restart-Service Spooler -PassThru"
```

**Results**
| VM | Assessment | Install (Critical + Security) |
|---|---|---|
| win-srv01 (Windows Server 2022) | Succeeded: **2** critical/security, 2 other | **2 installed, 0 failed**, reboot completed |
| rhel01 (RHEL 9) | Succeeded: **44** critical/security, 6 other | **44 installed, 0 failed**, reboot completed |

- **Remote script:** `Get-HotFix` via Run Command confirmed the new KBs (KB5134643, KB5143584, KB5137287) installed by `NT AUTHORITY\SYSTEM`, and restarted the Spooler service
- **Maintenance window:** confirmed in the portal: Sundays 2:00 AM CT, 3h55m, Critical + Security for Windows and Linux, both VMs assigned

![CLI patching](screenshots/lab1-01-cli-patching.png)
![Update history](screenshots/lab1-02-update-history.png)
![Maintenance schedule](screenshots/lab1-03-maintenance-schedule.png)
![Classifications](screenshots/lab1-04-maintenance-classifications.png)
![Assigned VMs](screenshots/lab1-05-maintenance-resources.png)

> **Lab vs. production:** the VMs auto-shut down at 11 PM to save cost, so they're off during the 2 AM window. In the lab I triggered patching on demand with Azure CLI. In production, the maintenance window runs it automatically.

---

## Lab 2: Active Directory + Group Policy

**Steps**
1. Promoted `win-srv01` to a domain controller for the new forest **lab.local**
2. Used Terraform to point the VNet DNS at the DC (`dns_servers = ["10.10.1.4"]`) and build `client01`
3. Created the OU structure `Goodwill\Users`, `Goodwill\Computers`, `Goodwill\Groups`, with users and an `IT-Admins` group
4. Created the GPO **Login Banner** (Interactive logon: Message text) and linked it to `Goodwill\Computers`
5. Joined `client01` to the domain, moved it into the OU, and verified with `gpupdate /force` and `gpresult /r`

**Results**
| Check | Result |
|---|---|
| Domain | `lab.local` forest created; win-srv01 is the Primary Domain Controller |
| OUs / users / group | `Goodwill\{Users,Computers,Groups}`; users jsmith, mlopez, tchen; jsmith in IT-Admins |
| GPO link | **Login Banner** linked to `lab.local/Goodwill/Computers` (Link Enabled: Yes) |
| client01 | Domain-joined and moved into `Goodwill\Computers`; `gpresult /r` lists **Login Banner** under Applied GPOs |
| Scoping proof | On win-srv01 (in `Domain Controllers`), `gpresult` shows only the Default Domain / DC policies. Login Banner is correctly **not** applied outside its OU |

**Lessons:** a domain account's first sign-in creates a new profile (`labadmin.LAB`); standard domain users can't RDP by default (they need Remote Desktop Users membership); a machine must be in the linked OU *and* refresh or reboot before a computer GPO applies.

![AD DS installed](screenshots/lab2-01-adds-install.png)
![OU structure](screenshots/lab2-02-ad-ous.png)
![Users](screenshots/lab2-03-ad-users.png)
![GPO linked](screenshots/lab2-04-gpo-linked.png)
![Login banner on client01](screenshots/lab2-05-login-banner.png)
![gpresult: client01 in Goodwill\Computers](screenshots/lab2-06-gpresult-client01-ou.png)
![gpresult: Login Banner applied](screenshots/lab2-07-gpresult-client01-applied.png)
![PowerShell build](screenshots/lab2-08-powershell-build.png)
![GPO registry values](screenshots/lab2-09-gpo-registry-values.png)

---

## Troubleshooting log (real issues I hit)

| # | Problem | Root cause | Fix |
|---|---|---|---|
| 1 | `SkuNotAvailable` for Standard_B2s in Central US | Region out of capacity for that size | Checked availability with `az vm list-skus`; changed region/size |
| 2 | `OperationNotAllowed`: Basv2 quota limit 0 | Subscription had **0 vCPU quota** for that VM family in the region | Checked quotas with `az vm list-usage`; moved to a family with quota |
| 3 | Resources "not found" / "being deleted" after a region change | Changing region **replaces** the resource group; Azure deletes **asynchronously**, so the new resources with the same names collided with the deletion still running | Ran `terraform destroy`, waited for the RG to be gone, rebuilt with a new name prefix |
| 4 | v6 VM size required a different disk interface | Dsv6 sizes support **NVMe only** | Added `disk_controller_type = "NVMe"` in Terraform |
| 5 | "Install updates request failed" | A patch **assessment was still running**, which blocks installs | Waited for the assessment to succeed, then installed via `az vm install-patches` |

These are the same kinds of **environmental limits** (quota, regional capacity) I documented during a production AWS → Azure migration, where 11 of 23 logged errors were environmental.

---

## How to run it

See **[docs/LAB-GUIDE.md](docs/LAB-GUIDE.md)** for step-by-step instructions.

```powershell
cp terraform.tfvars.example terraform.tfvars   # add subscription_id, my_ip, admin_password
terraform init
terraform plan -out lab.tfplan
terraform apply lab.tfplan
# ...labs...
terraform destroy
```

> `terraform.tfvars` and state files are git-ignored. No secrets are committed.

## Skills demonstrated
Terraform · Azure VMs, VNets, NSGs · Azure Update Manager and maintenance configurations · Azure CLI · PowerShell · Windows Server 2022 · RHEL 9 · Active Directory DS · Group Policy · DNS · Troubleshooting quota and capacity limits · Cost control
