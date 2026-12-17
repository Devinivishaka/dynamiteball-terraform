# -----------------------------------------------------------------------------
# Azure Container Registry (ACR)
# -----------------------------------------------------------------------------
resource "azurerm_container_registry" "main" {
  name                = local.acr_name
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Basic"
  admin_enabled       = false # Use Managed Identity / OIDC instead of admin keys
  tags                = local.common_tags
}

resource "azurerm_role_assignment" "aca_acr_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.dynamicball.principal_id
}

# -----------------------------------------------------------------------------
# Azure Container Apps Environment (VNet-Injected)
# -----------------------------------------------------------------------------
resource "azurerm_container_app_environment" "main" {
  name                       = "cae-${local.name_prefix}"
  location                   = azurerm_resource_group.main.location
  resource_group_name        = azurerm_resource_group.main.name
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  infrastructure_subnet_id   = azurerm_subnet.aca.id

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }

  tags = local.common_tags

  lifecycle {
    ignore_changes = [infrastructure_resource_group_name]
  }
}

# -----------------------------------------------------------------------------
# dynamicball Backend (Spring Boot Container App)
# -----------------------------------------------------------------------------
locals {
  dynamicball_app_name = "ca-dynamicball-${var.environment}"
  dynamicball_image = (
    var.dynamicball_container_image != ""
    ? var.dynamicball_container_image
    : "${azurerm_container_registry.main.login_server}/dynamicball:latest"
  )
  dynamicball_base_url = (
    var.backend_base_url_override != ""
    ? var.backend_base_url_override
    : "https://${local.dynamicball_app_name}.${azurerm_container_app_environment.main.default_domain}"
  )
  streaming_server_url = (
    var.streaming_server_url_override != ""
    ? var.streaming_server_url_override
    : "http://${azurerm_network_interface.video_vm.private_ip_address}:8000"
  )
}

resource "azurerm_container_app" "dynamicball" {
  name                         = local.dynamicball_app_name
  container_app_environment_id = azurerm_container_app_environment.main.id
  resource_group_name          = azurerm_resource_group.main.name
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = local.common_tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.dynamicball.id]
  }

  registry {
    server   = azurerm_container_registry.main.login_server
    identity = azurerm_user_assigned_identity.dynamicball.id
  }

  # All runtime secrets resolved securely from Azure Key Vault via Managed Identity
  secret {
    name                = "mysql-admin-password"
    key_vault_secret_id = azurerm_key_vault_secret.mysql_password.versionless_id
    identity            = azurerm_user_assigned_identity.dynamicball.id
  }

  secret {
    name                = "jwt-secret"
    key_vault_secret_id = azurerm_key_vault_secret.jwt_secret.versionless_id
    identity            = azurerm_user_assigned_identity.dynamicball.id
  }

  secret {
    name                = "storage-account-key"
    key_vault_secret_id = azurerm_key_vault_secret.storage_account_key.versionless_id
    identity            = azurerm_user_assigned_identity.dynamicball.id
  }

  secret {
    name                = "acs-connection-string"
    key_vault_secret_id = azurerm_key_vault_secret.acs_connection_string.versionless_id
    identity            = azurerm_user_assigned_identity.dynamicball.id
  }

  secret {
    name                = "streaming-api-key"
    key_vault_secret_id = azurerm_key_vault_secret.streaming_api_key.versionless_id
    identity            = azurerm_user_assigned_identity.dynamicball.id
  }

  ingress {
    external_enabled = true
    target_port      = 8080
    transport        = "auto" # Supports both HTTP/REST and WebSockets (/ws-match)

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }

  template {
    # IMPORTANT: Keep min=1, max=1 while MatchWebSocketHandler holds sessions in memory.
    # Increase max_replicas only after adding Redis / Azure Web PubSub for broadcasts.
    min_replicas = 1
    max_replicas = 1

    container {
      name   = "dynamicball"
      image  = local.dynamicball_image
      cpu    = var.dynamicball_cpu
      memory = var.dynamicball_memory

      # Database (MySQL Flexible Server over private VNet)
      env {
        name  = "SPRING_DATASOURCE_URL"
        value = "jdbc:mysql://${azurerm_mysql_flexible_server.main.fqdn}:3306/${var.mysql_database_name}?useSSL=true&requireSSL=true&serverTimezone=UTC"
      }
      env {
        name  = "SPRING_DATASOURCE_USERNAME"
        value = var.mysql_admin_username
      }
      env {
        name        = "SPRING_DATASOURCE_PASSWORD"
        secret_name = "mysql-admin-password"
      }
      env {
        name  = "SPRING_JPA_HIBERNATE_DDL_AUTO"
        value = var.spring_jpa_ddl_auto
      }
      env {
        name  = "SPRING_JPA_SHOW_SQL"
        value = "false"
      }

      # JWT Authentication
      env {
        name        = "JWT_SECRET"
        secret_name = "jwt-secret"
      }
      env {
        name  = "JWT_EXPIRATION"
        value = tostring(var.jwt_expiration_ms)
      }

      # Azure Communication Services Email (Azure-managed domain)
      env {
        name        = "AZURE_COMMUNICATION_CONNECTION_STRING"
        secret_name = "acs-connection-string"
      }
      env {
        name  = "AZURE_COMMUNICATION_SENDER_EMAIL"
        value = "DoNotReply@${azurerm_email_communication_service_domain.azure_managed.from_sender_domain}"
      }

      # Azure Blob Storage
      env {
        name  = "AZURE_STORAGE_ACCOUNT_NAME"
        value = azurerm_storage_account.main.name
      }
      env {
        name        = "AZURE_STORAGE_ACCOUNT_KEY"
        secret_name = "storage-account-key"
      }
      env {
        name  = "AZURE_STORAGE_ENDPOINT"
        value = azurerm_storage_account.main.primary_blob_endpoint
      }
      env {
        name  = "AZURE_STORAGE_CONTAINER_NAME"
        value = azurerm_storage_container.profile_pictures.name
      }
      env {
        name  = "AZURE_STORAGE_VIDEO_CONTAINER"
        value = azurerm_storage_container.match_videos.name
      }
      env {
        name  = "AZURE_STORAGE_THUMBNAIL_CONTAINER"
        value = azurerm_storage_container.match_thumbnails.name
      }
      env {
        name  = "AZURE_STORAGE_SAS_EXPIRY_MINUTES"
        value = "120"
      }

      # App & Streaming URLs
      env {
        name  = "FRONTEND_URL"
        value = var.frontend_url
      }
      env {
        name  = "BACKEND_BASE_URL"
        value = local.dynamicball_base_url
      }
      env {
        name  = "STREAMING_SERVER_URL"
        value = local.streaming_server_url
      }
      env {
        name        = "STREAMING_SERVER_API_KEY"
        secret_name = "streaming-api-key"
      }

      # TCP probes work out of the box with current SecurityConfig.java.
      # Once `/actuator/health` is added to `.permitAll()`, you can switch transport to "HTTP" + path = "/actuator/health".
      startup_probe {
        transport               = "TCP"
        port                    = 8080
        initial_delay           = 15
        interval_seconds        = 10
        timeout                 = 5
        failure_count_threshold = 12
      }

      readiness_probe {
        transport               = "TCP"
        port                    = 8080
        interval_seconds        = 15
        timeout                 = 5
        failure_count_threshold = 3
      }

      liveness_probe {
        transport               = "TCP"
        port                    = 8080
        interval_seconds        = 30
        timeout                 = 5
        failure_count_threshold = 3
      }
    }
  }

  depends_on = [
    azurerm_role_assignment.aca_acr_pull,
    azurerm_role_assignment.aca_kv_secrets_user,
    azurerm_communication_service_email_domain_association.main,
    azurerm_mysql_flexible_database.app,
  ]

  # Allow GitHub Actions CI/CD to update the container image tag without Terraform reverting it
  lifecycle {
    ignore_changes = [
      template[0].container[0].image,
    ]
  }
}
