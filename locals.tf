resource "random_string" "suffix" {
  length  = 5
  upper   = false
  special = false
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
  suffix      = random_string.suffix.result

  # Globally unique alphanumeric names (Azure naming rules)
  storage_account_name = substr(replace("st${var.project_name}${var.environment}${local.suffix}", "/[^a-z0-9]/", ""), 0, 24)
  acr_name             = substr(replace("acr${var.project_name}${var.environment}${local.suffix}", "/[^a-z0-9]/", ""), 0, 50)
  key_vault_name       = substr("kv-${var.project_name}-${local.suffix}", 0, 24)
  mysql_server_name    = "mysql-${local.name_prefix}-${var.location}-${local.suffix}"
  acs_name             = "acs-${local.name_prefix}-${local.suffix}"
  ecs_name             = "ecs-${local.name_prefix}-${local.suffix}"

  common_tags = merge(
    {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "Terraform"
    },
    var.tags
  )
}
