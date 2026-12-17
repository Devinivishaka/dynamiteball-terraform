resource "azurerm_storage_account" "main" {
  name                            = local.storage_account_name
  resource_group_name             = azurerm_resource_group.main.name
  location                        = azurerm_resource_group.main.location
  account_tier                    = "Standard"
  account_kind                    = "StorageV2"
  account_replication_type        = var.storage_replication_type
  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  allow_nested_items_to_be_public = false
  shared_access_key_enabled       = true # Required while backends sign SAS / connect with storage key

  blob_properties {
    delete_retention_policy {
      days = 14
    }

    container_delete_retention_policy {
      days = 14
    }

    # Allow browser video players to fetch HLS (.m3u8 / .ts) and MP4 SAS URLs directly
    cors_rule {
      allowed_headers    = ["*"]
      allowed_methods    = ["GET", "HEAD", "OPTIONS"]
      allowed_origins    = var.blob_cors_allowed_origins
      exposed_headers    = ["Content-Length", "Content-Range", "Accept-Ranges"]
      max_age_in_seconds = 3600
    }
  }

  tags = local.common_tags
}

# Containers used by dynamicball (Spring Boot)
resource "azurerm_storage_container" "profile_pictures" {
  name                  = "profile-pictures"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}

resource "azurerm_storage_container" "match_videos" {
  name                  = "match-videos"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}

resource "azurerm_storage_container" "match_thumbnails" {
  name                  = "match-thumbnails"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}

# Container used by video streaming (FastAPI + FFmpeg)
resource "azurerm_storage_container" "video_recordings" {
  name                  = var.video_blob_container_name
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}
