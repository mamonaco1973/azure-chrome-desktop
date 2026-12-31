output "resource_group_name" {
  value = azurerm_resource_group.crd.name
}

output "vault_name" {
  value = azurerm_key_vault.crd.name
}
