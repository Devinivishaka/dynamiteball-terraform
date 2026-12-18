output "resource_group_name" {
  description = "Production Resource Group name."
  value       = data.azurerm_resource_group.main.name
}

output "acr_login_server" {
  description = "Azure Container Registry login server for pushing the dynamicball Docker image."
  value       = azurerm_container_registry.main.login_server
}

output "acr_name" {
  description = "Azure Container Registry name (used with `az acr build`)."
  value       = azurerm_container_registry.main.name
}

output "dynamicball_url" {
  description = "Public HTTPS URL of the dynamicball Spring Boot Container App."
  value       = "https://${azurerm_container_app.dynamicball.ingress[0].fqdn}"
}

output "dynamicball_container_app_name" {
  description = "Container App name (used by GitHub Actions CI/CD)."
  value       = azurerm_container_app.dynamicball.name
}

output "video_vm_public_ip" {
  description = "Static Public IP of the Video Streaming VM (point DNS A record here & use as VIDEO_VM_HOST)."
  value       = azurerm_public_ip.video_vm.ip_address
}

output "video_vm_private_ip" {
  description = "Private VNet IP of the Video Streaming VM."
  value       = azurerm_network_interface.video_vm.private_ip_address
}

output "mysql_fqdn" {
  description = "Private FQDN of the Azure Database for MySQL Flexible Server."
  value       = azurerm_mysql_flexible_server.main.fqdn
}

output "mysql_database_name" {
  description = "MySQL database name."
  value       = azurerm_mysql_flexible_database.app.name
}

output "storage_account_name" {
  description = "Production Azure Storage Account name."
  value       = azurerm_storage_account.main.name
}

output "storage_blob_endpoint" {
  description = "Primary Blob Storage endpoint."
  value       = azurerm_storage_account.main.primary_blob_endpoint
}

output "email_sender_address" {
  description = "Auto-provisioned Azure-managed sender email address."
  value       = "DoNotReply@${azurerm_email_communication_service_domain.azure_managed.from_sender_domain}"
}

output "key_vault_name" {
  description = "Azure Key Vault name storing all generated production secrets."
  value       = azurerm_key_vault.main.name
}

output "key_vault_uri" {
  description = "Azure Key Vault URI."
  value       = azurerm_key_vault.main.vault_uri
}
