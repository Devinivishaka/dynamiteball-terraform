terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # ---------------------------------------------------------------------------
  # Remote State Backend (Recommended for Production)
  # ---------------------------------------------------------------------------
  # Run the bootstrap commands in README.md once in the new production Azure
  # subscription, then uncomment this block and run `terraform init -migrate-state`.
  #
  # backend "azurerm" {
  #   resource_group_name  = "rg-dynamiteball-tfstate-prod"
  #   storage_account_name = "stdynamiteballtfstate" # replace with your globally unique name
  #   container_name       = "tfstate"
  #   key                  = "prod.terraform.tfstate"
  # }
}
