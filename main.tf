data "azurerm_client_config" "current" {}

data "azurerm_resource_group" "main" {
  name = var.resource_group_name
}

resource "azurerm_log_analytics_workspace" "main" {
  name                = "law-${local.name_prefix}-${var.location}"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.main.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
  tags                = local.common_tags
}

# Dedicated Managed Identity for the dynamicball Container App
# Grants least-privilege access to ACR (image pull) and Key Vault (runtime secrets)
resource "azurerm_user_assigned_identity" "dynamicball" {
  name                = "id-dynamicball-${var.environment}"
  location            = var.location
  resource_group_name = data.azurerm_resource_group.main.name
  tags                = local.common_tags
}
