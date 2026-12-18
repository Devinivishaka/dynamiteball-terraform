# -----------------------------------------------------------------------------
# Azure Communication Services + Email (Azure-Managed Domain)
# -----------------------------------------------------------------------------
resource "azurerm_communication_service" "main" {
  name                = local.acs_name
  resource_group_name = data.azurerm_resource_group.main.name
  data_location       = var.acs_data_location
  tags                = local.common_tags
}

resource "azurerm_email_communication_service" "main" {
  name                = local.ecs_name
  resource_group_name = data.azurerm_resource_group.main.name
  data_location       = var.acs_data_location
  tags                = local.common_tags
}

resource "azurerm_email_communication_service_domain" "azure_managed" {
  name              = "AzureManagedDomain"
  email_service_id  = azurerm_email_communication_service.main.id
  domain_management = "AzureManaged"
  tags              = local.common_tags
}

resource "azurerm_communication_service_email_domain_association" "main" {
  communication_service_id = azurerm_communication_service.main.id
  email_service_domain_id  = azurerm_email_communication_service_domain.azure_managed.id
}
