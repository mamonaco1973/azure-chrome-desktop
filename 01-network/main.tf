# ================================================================================
# FILE: main.tf
# ================================================================================
#
# Purpose:
#   Providers and the lab's resource group. Everything in the lab (network,
#   Key Vault, the Packer image and both hosts) lives in this one group.
#
# ================================================================================

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
    random = {
      source = "hashicorp/random"
    }
  }
}

provider "azurerm" {
  features {
    key_vault {
      purge_soft_delete_on_destroy = true # no soft-deleted vaults left behind
    }
  }
}

data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "crd" {
  name     = var.resource_group_name
  location = var.location
  tags     = local.tags
}
