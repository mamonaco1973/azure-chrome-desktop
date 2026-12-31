# ==============================================================================
# Windows Server 2025 (crd-windows)
# ------------------------------------------------------------------------------
# crduser is the VM's admin account. bootstrap.ps1 (delivered as custom data,
# run by the Custom Script Extension) installs the Chrome Remote Desktop host
# and Chrome, turns on curtain mode and reboots once. A one-time startup task
# then writes the ready marker register-crd.sh waits for.
# No inbound ports: the public IP carries only outbound traffic.
# ==============================================================================

resource "azurerm_public_ip" "windows" {
  name                = "crd-windows-pip"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.crd.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_network_interface" "windows" {
  name                = "crd-windows-nic"
  location            = local.location
  resource_group_name = data.azurerm_resource_group.crd.name
  tags                = local.tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = data.azurerm_subnet.crd.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.windows.id
  }
}

resource "azurerm_windows_virtual_machine" "windows" {
  name                  = "crd-windows"
  location              = local.location
  resource_group_name   = data.azurerm_resource_group.crd.name
  size                  = var.vm_size
  admin_username        = local.crduser.username
  admin_password        = local.crduser.password
  network_interface_ids = [azurerm_network_interface.windows.id]
  custom_data           = base64encode(file("./scripts/bootstrap.ps1"))
  tags                  = local.tags

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "StandardSSD_LRS"
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2025-datacenter-g2"
    version   = "latest"
  }

  # Reads crd-pin from Key Vault when register-crd.sh runs.
  identity {
    type         = "UserAssigned"
    identity_ids = [data.azurerm_user_assigned_identity.hosts.id]
  }

  boot_diagnostics {}
}

# Azure saves custom data to C:\AzureData\CustomData.bin but never runs it on
# Windows; the Custom Script Extension does. Its log is
# C:\ProgramData\bootstrap.log.
resource "azurerm_virtual_machine_extension" "bootstrap" {
  name                 = "bootstrap"
  virtual_machine_id   = azurerm_windows_virtual_machine.windows.id
  publisher            = "Microsoft.Compute"
  type                 = "CustomScriptExtension"
  type_handler_version = "1.10"
  tags                 = local.tags

  settings = jsonencode({
    commandToExecute = "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"Copy-Item C:\\AzureData\\CustomData.bin C:\\AzureData\\bootstrap.ps1 -Force; & C:\\AzureData\\bootstrap.ps1\""
  })
}
