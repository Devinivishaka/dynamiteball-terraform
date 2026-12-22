# -----------------------------------------------------------------------------
# Core / Subscription
# -----------------------------------------------------------------------------
variable "subscription_id" {
  description = "Target production Azure Subscription ID."
  type        = string
}

variable "resource_group_name" {
  description = "Existing Azure Resource Group name where all production resources will be deployed."
  type        = string
  default     = "Dynamite_ball"
}

variable "project_name" {
  description = "Short lowercase project prefix used in resource names."
  type        = string
  default     = "dynamiteball"
}

variable "environment" {
  description = "Deployment environment name."
  type        = string
  default     = "prod"
}

variable "location" {
  description = "Primary Azure region for compute, networking, database, and storage."
  type        = string
  default     = "westus2"
}

variable "shared_services_location" {
  description = "Azure region for shared bootstrap services (ACR and Key Vault)."
  type        = string
  default     = "westus"
}

variable "acs_data_location" {
  description = "Data residency location for Azure Communication Services (e.g., 'United States')."
  type        = string
  default     = "United States"
}

variable "tags" {
  description = "Additional tags applied to all resources."
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Networking
# -----------------------------------------------------------------------------
variable "vnet_address_space" {
  description = "CIDR block for the production Virtual Network."
  type        = string
  default     = "10.10.0.0/16"
}

variable "aca_subnet_cidr" {
  description = "CIDR block for the Container Apps Environment subnet (minimum /23 recommended)."
  type        = string
  default     = "10.10.0.0/23"
}

variable "mysql_subnet_cidr" {
  description = "CIDR block for the delegated MySQL Flexible Server subnet."
  type        = string
  default     = "10.10.2.0/24"
}

variable "video_vm_subnet_cidr" {
  description = "CIDR block for the Video Streaming VM subnet."
  type        = string
  default     = "10.10.3.0/24"
}

# -----------------------------------------------------------------------------
# MySQL Flexible Server
# -----------------------------------------------------------------------------
variable "mysql_admin_username" {
  description = "Administrator username for Azure Database for MySQL Flexible Server."
  type        = string
  default     = "dynamite_admin"
}

variable "mysql_database_name" {
  description = "Initial application database name."
  type        = string
  default     = "dynamiteballdb"
}

variable "mysql_sku_name" {
  description = "MySQL Flexible Server SKU (e.g., GP_Standard_D2ds_v4 for production or B_Standard_B2s for lower cost)."
  type        = string
  default     = "GP_Standard_D2ds_v4"
}

variable "mysql_storage_gb" {
  description = "Initial MySQL storage size in GB."
  type        = number
  default     = 64
}

variable "mysql_backup_retention_days" {
  description = "Automated MySQL backup retention in days (7–35)."
  type        = number
  default     = 14
}

variable "mysql_geo_redundant_backup" {
  description = "Enable geo-redundant backups for MySQL Flexible Server."
  type        = bool
  default     = false
}

# -----------------------------------------------------------------------------
# Storage Account
# -----------------------------------------------------------------------------
variable "storage_replication_type" {
  description = "Storage Account replication type (LRS or GRS in westus; ZRS/GZRS require an AZ-enabled region such as westus2 or westus3)."
  type        = string
  default     = "LRS"
}

variable "video_blob_container_name" {
  description = "Blob container name used by the video streaming backend (AZURE_CONTAINER_NAME)."
  type        = string
  default     = "games-recordings"
}

variable "blob_cors_allowed_origins" {
  description = "Allowed origins for Azure Blob Storage CORS (needed for browser HLS/MP4 playback)."
  type        = list(string)
  default     = ["*"]
}

# -----------------------------------------------------------------------------
# dynamicball Container App (Spring Boot)
# -----------------------------------------------------------------------------
variable "dynamicball_container_image" {
  description = "Container image for dynamicball. Leave empty to default to `<acr>/dynamicball:latest`."
  type        = string
  default     = ""
}

variable "dynamicball_cpu" {
  description = "vCPU cores allocated to the dynamicball Container App."
  type        = number
  default     = 1.0
}

variable "dynamicball_memory" {
  description = "Memory allocated to the dynamicball Container App (e.g., 2Gi)."
  type        = string
  default     = "2Gi"
}

variable "dynamicball_min_replicas" {
  description = "Minimum replicas for dynamicball Container App (0 for testing scale-to-zero, 1 for production)."
  type        = number
  default     = 1
}

variable "frontend_url" {
  description = "Optional frontend URL (not required for a Flutter mobile app)."
  type        = string
  default     = ""
}

variable "backend_base_url_override" {
  description = "Optional custom domain base URL for dynamicball (leave empty to use the Container App HTTPS FQDN)."
  type        = string
  default     = ""
}

variable "spring_jpa_ddl_auto" {
  description = "Hibernate ddl-auto setting. Use 'update' on first deploy to create tables, then change to 'validate'."
  type        = string
  default     = "update"
}

variable "jwt_expiration_ms" {
  description = "JWT expiration in milliseconds (default: 432000000 = 5 days)."
  type        = number
  default     = 432000000
}

# -----------------------------------------------------------------------------
# Video Streaming Linux VM (FastAPI + FFmpeg)
# -----------------------------------------------------------------------------
variable "video_vm_size" {
  description = "Azure VM size for the Video Streaming backend (FastAPI + FFmpeg)."
  type        = string
  default     = "Standard_D2s_v5"
}

variable "video_vm_admin_username" {
  description = "Linux admin username on the Video Streaming VM (matches existing GitHub Actions deploy path)."
  type        = string
  default     = "azureuser"
}

variable "video_vm_ssh_public_key" {
  description = "SSH public key (ssh-rsa or ssh-ed25519) for accessing the Video Streaming VM."
  type        = string
}

variable "video_vm_data_disk_size_gb" {
  description = "Managed SSD data disk size (GB) mounted at /mnt/video-temp for .ts segments and FFmpeg processing."
  type        = number
  default     = 128
}

variable "video_vm_data_disk_type" {
  description = "Managed disk storage type for /mnt/video-temp (Premium_LRS for prod, StandardSSD_LRS for testing)."
  type        = string
  default     = "Premium_LRS"
}

variable "ssh_allowed_cidrs" {
  description = "List of trusted CIDR blocks allowed to SSH (port 22) into the Video Streaming VM (e.g., ['203.0.113.10/32'])."
  type        = list(string)
}

variable "video_http_allowed_cidrs" {
  description = "List of CIDR blocks allowed to reach HTTP/HTTPS (80/443) on the Video Streaming VM."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}
