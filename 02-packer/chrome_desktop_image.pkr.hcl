# ==============================================================================
# Packer Build: Xubuntu + Chrome Remote Desktop image (Ubuntu 26.04 LTS)
# ------------------------------------------------------------------------------
# Purpose:
#   - Build an Azure managed image for the Xubuntu Chrome Remote Desktop host.
#   - Start from Canonical's Ubuntu 26.04 LTS image.
#   - Install only what a CRD demo needs: Xfce, Chrome and the CRD host.
#   - Output a timestamped image (chrome_desktop_image_<time>) in crd-rg.
# ==============================================================================

packer {
  required_plugins {
    azure = {
      source  = "github.com/hashicorp/azure"
      version = "~> 2"
    }
  }
}

locals {
  timestamp = regex_replace(timestamp(), "[- TZ:]", "")
}

variable "client_id" {
  type = string
}

variable "client_secret" {
  type      = string
  sensitive = true
}

variable "subscription_id" {
  type = string
}

variable "tenant_id" {
  type = string
}

variable "resource_group" {
  description = "Resource group the image is saved in (created by 01-network)"
  type        = string
  default     = "crd-rg"
}

variable "location" {
  type    = string
  default = "Central US"
}

variable "vm_size" {
  description = "Temporary build VM"
  type        = string
  default     = "Standard_D4s_v3"
}

source "azure-arm" "chrome_desktop_image" {
  client_id       = var.client_id
  client_secret   = var.client_secret
  subscription_id = var.subscription_id
  tenant_id       = var.tenant_id

  image_publisher = "Canonical"
  image_offer     = "ubuntu-26_04-lts"
  image_sku       = "server"
  image_version   = "latest"

  location     = var.location
  vm_size      = var.vm_size
  os_type      = "Linux"
  ssh_username = "ubuntu"

  managed_image_name                 = "chrome_desktop_image_${local.timestamp}"
  managed_image_resource_group_name  = var.resource_group
  managed_image_storage_account_type = "Standard_LRS"
  os_disk_size_gb                    = 64

  azure_tags = {
    lab = "azure-chrome-desktop"
  }
}

build {
  sources = ["source.azure-arm.chrome_desktop_image"]

  # Base utilities.
  provisioner "shell" {
    script          = "./packages.sh"
    execute_command = "sudo -E bash '{{.Path}}'"
  }

  # Xubuntu desktop (and the Azure NetworkManager removal).
  provisioner "shell" {
    script          = "./xubuntu.sh"
    execute_command = "sudo -E bash '{{.Path}}'"
  }

  # Google Chrome.
  provisioner "shell" {
    script          = "./chrome.sh"
    execute_command = "sudo -E bash '{{.Path}}'"
  }

  # Chrome Remote Desktop host (registered at runtime by register-crd.sh).
  provisioner "shell" {
    script          = "./crd.sh"
    execute_command = "sudo -E bash '{{.Path}}'"
  }

  # Desktop icons, screensaver default, quiet polkit prompts.
  provisioner "shell" {
    script          = "./desktop.sh"
    execute_command = "sudo -E bash '{{.Path}}'"
  }
}
