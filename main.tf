locals {
  # Static private IPs so the domain controller address never changes
  windows_vms = merge(
    { "win-srv01" = { ip = "10.10.1.4" } },
    var.create_client ? { "client01" = { ip = "10.10.1.5" } } : {}
  )
  linux_vms = { "rhel01" = { ip = "10.10.1.6" } }
  all_vms   = merge(local.windows_vms, local.linux_vms)

  tags = { project = "glab", owner = "shaun", delete_after = "2026-12-16" }
}

# ---------------- Network ----------------

resource "azurerm_resource_group" "lab" {
  name     = "rg-${var.prefix}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_virtual_network" "lab" {
  name                = "vnet-${var.prefix}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  address_space       = ["10.10.0.0/16"]
  dns_servers         = var.dns_servers # Lab 2: point at the domain controller
  tags                = local.tags
}

resource "azurerm_subnet" "servers" {
  name                 = "snet-servers"
  resource_group_name  = azurerm_resource_group.lab.name
  virtual_network_name = azurerm_virtual_network.lab.name
  address_prefixes     = ["10.10.1.0/24"]
}

resource "azurerm_network_security_group" "servers" {
  name                = "nsg-${var.prefix}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags

  security_rule {
    name                       = "Allow-RDP-MyIP"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "3389"
    source_address_prefix      = var.my_ip
    destination_address_prefix = "*"
  }

  security_rule {
    name                       = "Allow-SSH-MyIP"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = var.my_ip
    destination_address_prefix = "*"
  }
}

resource "azurerm_subnet_network_security_group_association" "servers" {
  subnet_id                 = azurerm_subnet.servers.id
  network_security_group_id = azurerm_network_security_group.servers.id
}

resource "azurerm_public_ip" "vm" {
  for_each            = local.all_vms
  name                = "pip-${each.key}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_network_interface" "vm" {
  for_each            = local.all_vms
  name                = "nic-${each.key}"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = azurerm_subnet.servers.id
    private_ip_address_allocation = "Static"
    private_ip_address            = each.value.ip
    public_ip_address_id          = azurerm_public_ip.vm[each.key].id
  }
}

# ---------------- VMs ----------------
# patch_mode / patch_assessment_mode = AutomaticByPlatform + the bypass flag
# are what let Azure Update Manager run patching on YOUR schedule (Lab 1).

resource "azurerm_windows_virtual_machine" "win" {
  for_each              = local.windows_vms
  name                  = each.key
  computer_name         = each.key
  location              = azurerm_resource_group.lab.location
  resource_group_name   = azurerm_resource_group.lab.name
  size                  = var.vm_size
  admin_username        = var.admin_username
  admin_password        = var.admin_password
  network_interface_ids = [azurerm_network_interface.vm[each.key].id]

  patch_mode                                             = "AutomaticByPlatform"
  patch_assessment_mode                                  = "AutomaticByPlatform"
  bypass_platform_safety_checks_on_user_schedule_enabled = true
  disk_controller_type                                   = "NVMe" # v6 sizes (D2s_v6) only support NVMe

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter-g2"
    version   = "latest"
  }

  tags = local.tags
}

resource "azurerm_linux_virtual_machine" "linux" {
  for_each              = local.linux_vms
  name                  = each.key
  location              = azurerm_resource_group.lab.location
  resource_group_name   = azurerm_resource_group.lab.name
  size                  = var.vm_size
  admin_username        = var.admin_username
  network_interface_ids = [azurerm_network_interface.vm[each.key].id]

  disable_password_authentication = true
  admin_ssh_key {
    username   = var.admin_username
    public_key = file(pathexpand(var.ssh_public_key_path))
  }

  patch_mode                                             = "AutomaticByPlatform"
  patch_assessment_mode                                  = "AutomaticByPlatform"
  bypass_platform_safety_checks_on_user_schedule_enabled = true
  disk_controller_type                                   = "NVMe" # v6 sizes (D2s_v6) only support NVMe

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "RedHat"
    offer     = "RHEL"
    sku       = "9-lvm-gen2"
    version   = "latest"
  }

  tags = local.tags
}

locals {
  vm_ids = merge(
    { for k, v in azurerm_windows_virtual_machine.win : k => v.id },
    { for k, v in azurerm_linux_virtual_machine.linux : k => v.id }
  )
}

# ---------------- Lab 1: Update Manager schedule ----------------

resource "azurerm_maintenance_configuration" "weekly_patch" {
  name                     = "mc-${var.prefix}-weekly"
  location                 = azurerm_resource_group.lab.location
  resource_group_name      = azurerm_resource_group.lab.name
  scope                    = "InGuestPatch"
  in_guest_user_patch_mode = "User"
  tags                     = local.tags

  window {
    start_date_time = var.maintenance_start
    time_zone       = "Central Standard Time"
    duration        = "03:55"
    recur_every     = "1Week Sunday"
  }

  install_patches {
    reboot = "IfRequired"

    windows {
      classifications_to_include = ["Critical", "Security"]
    }

    linux {
      classifications_to_include = ["Critical", "Security"]
    }
  }
}

resource "azurerm_maintenance_assignment_virtual_machine" "weekly_patch" {
  for_each                     = local.vm_ids
  location                     = azurerm_resource_group.lab.location
  maintenance_configuration_id = azurerm_maintenance_configuration.weekly_patch.id
  virtual_machine_id           = each.value
}

# ---------------- Cost guard: shut down every night ----------------

resource "azurerm_dev_test_global_vm_shutdown_schedule" "nightly" {
  for_each              = local.vm_ids
  virtual_machine_id    = each.value
  location              = azurerm_resource_group.lab.location
  enabled               = true
  daily_recurrence_time = var.auto_shutdown_time
  timezone              = "Central Standard Time"

  notification_settings {
    enabled = false
  }
}
