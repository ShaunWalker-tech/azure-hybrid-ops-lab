# Goodwill Labs: Clean Start (glab)

Everything is named `rg-glab`, `vnet-glab`, `win-srv01`, `rhel01` and so on, in **South Central US**, on **Standard_B2as_v2** VMs.

---

## STEP 0: Clean up the old attempts (one time)
```powershell
az group delete -n rg-goodwill-lab --yes --no-wait
az group delete -n rg-glab --yes --no-wait
```
"Could not be found" errors are fine; they mean it's already gone. Now wait until **both** commands below say `false` (it can take 5–10 minutes):
```powershell
az group exists -n rg-goodwill-lab
az group exists -n rg-glab
```
Delete the old `goodwill-lab-terraform` folder from Downloads.

## STEP 1: Unzip and open the folder
Unzip `glab.zip`, then:
```powershell
cd $HOME\Downloads\glab
dir      # you should see main.tf, variables.tf, README.md ...
```
If `dir` shows another `glab` folder, run `cd glab` again.

## STEP 2: SSH key (skip if you already made one)
```powershell
Test-Path $HOME\.ssh\id_rsa.pub
```
If it says `False`, run `ssh-keygen -t rsa -b 4096` and press **Enter** at every question.

## STEP 3: Write your settings (paste this whole block)
It finds your subscription and IP automatically and only asks you for a password.
```powershell
$sub = az account show --query id -o tsv
$ip  = (Invoke-RestMethod https://ifconfig.me/ip).Trim()
$pw  = Read-Host "Pick a Windows admin password (12+ chars, upper, lower, number, symbol)"
@"
subscription_id = "$sub"
my_ip           = "$ip/32"
admin_password  = "$pw"
"@ | Set-Content -Path terraform.tfvars -Encoding ascii
Get-Content terraform.tfvars
```

## STEP 4: Build Lab 1
```powershell
terraform init
terraform plan -out lab.tfplan      # should say about 17 to add, 0 to destroy
terraform apply lab.tfplan          # Windows VM takes 3-6 min. Wait for "Apply complete!"
terraform output
```
**If you get SkuNotAvailable:** run `Add-Content terraform.tfvars 'vm_size = "Standard_B2s_v2"'`, then run plan and apply again. If that fails too, use `Standard_D2as_v5` instead.

---

## Lab 1: Azure Update Manager (portal)
1. **Azure Update Manager → Machines**: select win-srv01 and rhel01, then click **Check for updates**.
2. **win-srv01 → Updates → One-time update**: pick Critical and Security, click Install, then check **History**.
3. **Maintenance configurations → mc-glab-weekly**: confirm both VMs are listed.
4. **Run command**
   - win-srv01, RunPowerShellScript: `Get-HotFix | Sort InstalledOn -Desc | Select -First 5; Restart-Service Spooler -PassThru`
   - rhel01, RunShellScript: `sudo dnf check-update | head -20`
5. Take screenshots, then stop the VMs:
   ```powershell
   az vm deallocate -g rg-glab -n win-srv01 --no-wait
   az vm deallocate -g rg-glab -n rhel01 --no-wait
   ```

**Interview line:** "I provisioned the servers and the weekly patch schedule with Terraform, then managed patching and remote scripts in Azure Update Manager across Windows and RHEL. NinjaOne is a new console for the same job."

---

## Lab 2: Active Directory and Group Policy
1. Start the VMs: `az vm start -g rg-glab -n win-srv01`
2. Remote into win-srv01 (`terraform output` shows the command). In Server Manager, go to Add Roles → **AD DS** and promote it as a **new forest** named `lab.local`. It reboots.
3. In PowerShell, in the glab folder:
   ```powershell
   Add-Content terraform.tfvars 'dns_servers = ["10.10.1.4"]'
   Add-Content terraform.tfvars 'create_client = true'
   terraform plan -out lab.tfplan      # VNet updated + client01 added
   terraform apply lab.tfplan
   az vm restart -g rg-glab -n win-srv01
   ```
4. **AD Users and Computers:** create an OU called `Goodwill` with `Users`, `Computers` and `Groups` inside it. Add 3 users and an `IT-Admins` group.
5. **Group Policy Management:** create a GPO called **Login Banner** (Computer Config → Windows Settings → Security Settings → Local Policies → Security Options → *Interactive logon: Message text*). Link it to `Goodwill\Computers`.
6. **client01:** run `sysdm.cpl`, choose Change → Domain `lab.local`, and reboot. On the DC, move client01 into `Goodwill\Computers`. Then on client01, run `gpupdate /force` and `gpresult /r`, sign in, and confirm the banner shows.
7. **PowerShell on the DC:** `Get-ADUser -Filter * | Select Name`

**Interview line:** "I built a lab domain: AD DS, OUs, a GPO linked to a computers OU, a domain-joined client, verified with gpresult. The network and VMs were Terraform, including switching the VNet DNS to the domain controller."

---

## Tear down (Wed 12/16)
```powershell
terraform destroy
```

## Lessons you can use in interviews
- **SkuNotAvailable / capacity restrictions:** a region can be out of a VM size even when your subscription is allowed to use it. The fix is a different size or region.
- **Changing a region recreates everything,** and Azure deletes resources asynchronously. Reusing the same names too soon collides with the deletion that's still running. The fix is to destroy, wait, then apply, or use new names.
