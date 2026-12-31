variable "resource_group_name" {
  description = "Resource group created by 01-network"
  type        = string
  default     = "crd-rg"
}

variable "vault_name" {
  description = "Key Vault created by 01-network (apply.sh passes it)"
  type        = string
}

variable "vm_size" {
  description = "Size of both hosts: 2 vCPU, 8 GiB, burstable (like t3.large)"
  type        = string
  default     = "Standard_B2ms"
}
