output "xubuntu_vm" {
  value = azurerm_linux_virtual_machine.xubuntu.name
}

output "windows_vm" {
  value = azurerm_windows_virtual_machine.windows.name
}
