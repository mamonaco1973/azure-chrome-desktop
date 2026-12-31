# ================================================================================
# FILE: network.tf
# ================================================================================
#
# Purpose:
#   A minimal network for the two Chrome Remote Desktop hosts.
#
# Design:
#   - One VNet with one subnet.
#   - crd-nsg has NO inbound rules of its own. Azure's defaults still deny
#     all inbound traffic from the internet. Chrome Remote Desktop only
#     needs outbound HTTPS: each host dials out to Google's relay.
#   - Each host gets a Standard public IP for outbound traffic only (cheaper
#     than a NAT gateway); the NSG keeps it closed inbound.
#
# ================================================================================

resource "azurerm_virtual_network" "crd" {
  name                = "crd-vnet"
  address_space       = ["10.0.0.0/24"]
  location            = azurerm_resource_group.crd.location
  resource_group_name = azurerm_resource_group.crd.name
  tags                = local.tags
}

resource "azurerm_subnet" "crd" {
  name                            = "crd-subnet"
  resource_group_name             = azurerm_resource_group.crd.name
  virtual_network_name            = azurerm_virtual_network.crd.name
  address_prefixes                = ["10.0.0.0/25"]
  default_outbound_access_enabled = false
}

# No security_rule blocks: only Azure's default rules apply, and they deny
# every inbound connection from the internet.
resource "azurerm_network_security_group" "crd" {
  name                = "crd-nsg"
  location            = azurerm_resource_group.crd.location
  resource_group_name = azurerm_resource_group.crd.name
  tags                = local.tags
}

resource "azurerm_subnet_network_security_group_association" "crd" {
  subnet_id                 = azurerm_subnet.crd.id
  network_security_group_id = azurerm_network_security_group.crd.id
}
