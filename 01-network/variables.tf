# ================================================================================
# FILE: variables.tf
# ================================================================================

variable "resource_group_name" {
  description = "Resource group for the whole lab"
  type        = string
  default     = "crd-rg"
}

variable "location" {
  description = "Azure region"
  type        = string
  default     = "Central US"
}

locals {
  tags = { lab = "azure-chrome-desktop" }
}
