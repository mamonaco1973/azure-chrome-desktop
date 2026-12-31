# ==============================================================================
# FILE: main.tf
# ------------------------------------------------------------------------------
# Providers and lookups of what 01-network and 02-packer created: the
# resource group, subnet, Key Vault, host identity and the Packer image.
# ==============================================================================

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }
}

provider "azurerm" {
  features {}
}

data "azurerm_resource_group" "crd" {
  name = var.resource_group_name
}

data "azurerm_subnet" "crd" {
  name                 = "crd-subnet"
  virtual_network_name = "crd-vnet"
  resource_group_name  = data.azurerm_resource_group.crd.name
}

data "azurerm_key_vault" "crd" {
  name                = var.vault_name
  resource_group_name = data.azurerm_resource_group.crd.name
}

# crduser's password becomes the admin password of both VMs.
data "azurerm_key_vault_secret" "crduser" {
  name         = "crduser-credentials"
  key_vault_id = data.azurerm_key_vault.crd.id
}

data "azurerm_user_assigned_identity" "hosts" {
  name                = "crd-hosts"
  resource_group_name = data.azurerm_resource_group.crd.name
}

# Newest image from 02-packer.
data "azurerm_image" "desktop" {
  name_regex          = "^chrome_desktop_image_"
  sort_descending     = true
  resource_group_name = data.azurerm_resource_group.crd.name
}

locals {
  tags     = { lab = "azure-chrome-desktop" }
  crduser  = jsondecode(data.azurerm_key_vault_secret.crduser.value)
  location = data.azurerm_resource_group.crd.location
}
