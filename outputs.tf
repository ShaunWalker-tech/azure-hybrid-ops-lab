output "public_ips" {
  description = "RDP/SSH to these from your IP"
  value       = { for k, v in azurerm_public_ip.vm : k => v.ip_address }
}

output "private_ips" {
  description = "Use win-srv01's private IP as the domain DNS server in Lab 2"
  value       = { for k, v in local.all_vms : k => v.ip }
}

output "connect" {
  value = merge(
    { for k in keys(azurerm_windows_virtual_machine.win) : k => "mstsc /v:${azurerm_public_ip.vm[k].ip_address}" },
    { for k in keys(azurerm_linux_virtual_machine.linux) : k => "ssh ${var.admin_username}@${azurerm_public_ip.vm[k].ip_address}" }
  )
}
