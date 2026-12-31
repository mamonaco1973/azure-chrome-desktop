# ================================================================================
# FILE: vault.tf
# ================================================================================
#
# Purpose:
#   Generate the lab's credentials and keep them in Key Vault:
#     - crduser-credentials: crduser's password, the same on both hosts.
#     - crd-pin: the Chrome Remote Desktop PIN shared by both hosts.
#   And the identity the hosts use to read the PIN at registration.
#
# Design:
#   - The password is memorable: <word>-<6 digits> (e.g. orange-481920).
#   - The PIN is 6 digits: Chrome Remote Desktop accepts digits only.
#   - The vault uses Azure RBAC. You (the identity running Terraform) get
#     Key Vault Secrets Officer; the hosts' identity gets Secrets User.
#   - The identity is created here, well before the hosts, so its role
#     assignment has propagated by the time a host first uses it.
#
# ================================================================================

locals {
  memorable_words = [
    "bright", "simple", "orange", "window", "little",
    "people", "friend", "yellow", "animal", "family",
    "circle", "moment", "summer", "button", "planet",
    "rocket", "silver", "forest", "stream", "butter",
    "castle", "wonder", "gentle", "driver", "coffee",
  ]
}

resource "random_shuffle" "word" {
  input        = local.memorable_words
  result_count = 1
}

resource "random_integer" "num" {
  min = 100000
  max = 999999
}

resource "random_integer" "pin" {
  min = 100000
  max = 999999
}

resource "random_string" "vault_suffix" {
  length  = 8
  special = false
  upper   = false
}

# ------------------------------------------------------------------------------
# Key Vault
# ------------------------------------------------------------------------------
resource "azurerm_key_vault" "crd" {
  name                       = "crd-kv-${random_string.vault_suffix.result}"
  location                   = azurerm_resource_group.crd.location
  resource_group_name        = azurerm_resource_group.crd.name
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  purge_protection_enabled   = false
  soft_delete_retention_days = 7
  tags                       = local.tags
}

resource "azurerm_role_assignment" "kv_officer" {
  scope                = azurerm_key_vault.crd.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_key_vault_secret" "crduser" {
  name         = "crduser-credentials"
  key_vault_id = azurerm_key_vault.crd.id
  content_type = "application/json"
  value = jsonencode({
    username = "crduser"
    password = format("%s-%d", random_shuffle.word.result[0], random_integer.num.result)
  })

  depends_on = [azurerm_role_assignment.kv_officer]
}

resource "azurerm_key_vault_secret" "pin" {
  name         = "crd-pin"
  key_vault_id = azurerm_key_vault.crd.id
  content_type = "application/json"
  value        = jsonencode({ pin = tostring(random_integer.pin.result) })

  depends_on = [azurerm_role_assignment.kv_officer]
}

# ------------------------------------------------------------------------------
# Host identity: reads crd-pin when register-crd.sh runs on a host
# ------------------------------------------------------------------------------
resource "azurerm_user_assigned_identity" "hosts" {
  name                = "crd-hosts"
  location            = azurerm_resource_group.crd.location
  resource_group_name = azurerm_resource_group.crd.name
  tags                = local.tags
}

resource "azurerm_role_assignment" "hosts_secrets_user" {
  scope                = azurerm_key_vault.crd.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.hosts.principal_id
}
