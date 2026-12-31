# ==============================================================================
# Xubuntu desktop (crd-xubuntu)
# ------------------------------------------------------------------------------
# Ubuntu 26.04 + Xfce + the Chrome Remote Desktop host, from the Packer image.
# crduser is the VM's admin account, so Azure creates it (home directory from
# /etc/skel, which the image prepared for CRD). custom_data then gives it
# passwordless sudo and writes the ready marker register-crd.sh waits for.
# No inbound ports: the public IP carries only outbound traffic.
# ==============================================================================

resource "azurerm_public_ip" "xubuntu" {
  name                = "crd-xubuntu-pip"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.crd.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_network_interface" "xubuntu" {
  name                = "crd-xubuntu-nic"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.crd.name
  tags                = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = data.azurerm_subnet.crd.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.xubuntu.id
  }
}

resource "azurerm_linux_virtual_machine" "xubuntu" {
  name                            = "crd-xubuntu"
  location                        = local.location
  resource_group_name             = data.azurerm_resource_group.crd.name
  size                            = var.vm_size
  admin_username                  = local.crduser.username
  admin_password                  = local.crduser.password
  disable_password_authentication = false
  network_interface_ids           = [azurerm_network_interface.xubuntu.id]
  source_image_id                 = data.azurerm_image.desktop.id
  custom_data                     = base64encode(file("./scripts/custom_data.sh"))
  tags                            = local.tags

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  # Reads crd-pin from Key Vault when register-crd.sh runs.
  identity {
    type         = "UserAssigned"
    identity_ids = [data.azurerm_user_assigned_identity.hosts.id]
  }

  boot_diagnostics {}
}
