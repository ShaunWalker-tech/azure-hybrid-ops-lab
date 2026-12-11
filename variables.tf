variable "subscription_id" {
  description = "Your Azure subscription ID (az account show --query id -o tsv)"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "southcentralus"
}

variable "prefix" {
  description = "Name prefix for every resource"
  type        = string
  default     = "glab"
}

variable "my_ip" {
  description = "Your public IP in CIDR form, e.g. 203.0.113.10/32 (curl ifconfig.me). RDP/SSH is open to this IP only."
  type        = string
}

variable "admin_username" {
  description = "Local admin user for all VMs"
  type        = string
  default     = "labadmin"
}

variable "admin_password" {
  description = "Windows admin password (12+ chars, upper, lower, number, symbol). Set in terraform.tfvars, never commit it."
  type        = string
  sensitive   = true
}

variable "ssh_public_key_path" {
  description = "Path to your SSH public key for rhel01"
  type        = string
  default     = "~/.ssh/id_rsa.pub"
}

variable "vm_size" {
  description = "Size for every VM. If you get SkuNotAvailable, try Standard_B2s_v2, then Standard_D2as_v5"
  type        = string
  default     = "Standard_B2as_v2"
}

# ---- Lab 2 switches ----

variable "create_client" {
  description = "Lab 2: set true to build client01 to domain-join"
  type        = bool
  default     = false
}

variable "dns_servers" {
  description = "Lab 2: after promoting win-srv01 to a domain controller, set to [\"10.10.1.4\"] and re-apply. Empty = Azure DNS."
  type        = list(string)
  default     = []
}

# ---- Lab 1 patch schedule ----

variable "maintenance_start" {
  description = "First maintenance window (YYYY-MM-DD HH:MM, must be in the future)"
  type        = string
  default     = "2026-12-13 02:00"
}

variable "auto_shutdown_time" {
  description = "Daily auto-shutdown time (HHMM, Central) so VMs don't bill overnight"
  type        = string
  default     = "2300"
}
