# DynamiteBall Production Infrastructure (Azure — West US)

Terraform configuration for deploying the DynamiteBall production stack into a new Azure subscription (`westus`) using a **Hybrid architecture**:

- **`dynamicball` (Spring Boot)** → **Azure Container App** (VNet-injected, `min=1 / max=1` for in-memory WebSockets, secrets from Azure Key Vault via Managed Identity)
- **`video streaming` (FastAPI + FFmpeg)** → **Ubuntu 24.04 Linux VM** (`Standard_D2s_v5`, dedicated 128 GB Premium SSD mounted at `/mnt/video-temp`, Nginx reverse proxy with 150 MB uploads & 600s timeouts, `systemd` service)
- **Database** → **Azure Database for MySQL – Flexible Server** (private VNet integration, SSL enforced, automated backups)
- **Storage** → **Azure Storage Account** (Standard GPv2, LRS — `westus` does not support ZRS; private containers `profile-pictures`, `match-videos`, `match-thumbnails`, `games-recordings`, Blob CORS enabled)
- **Email** → **Azure Communication Services + Email Communication Service** (Azure-managed domain, ready to swap to a custom domain later)
- **Security** → **Azure Key Vault (RBAC)** + **Azure Container Registry (ACR)** + **Log Analytics Workspace**

---

## Prerequisites

1. [Terraform >= 1.6](https://developer.hashicorp.com/terraform/install)
2. [Azure CLI (`az`)](https://learn.microsoft.com/cli/azure/install-azure-cli) logged into the **new production Azure account**:
   ```bash
   az login
   az account set --subscription "<PROD_SUBSCRIPTION_ID>"
   ```
3. An SSH key pair for the Video Streaming VM (`ssh-keygen -t ed25519 -f ~/.ssh/dynamiteball_video_prod`).

---

## Step 1 — Bootstrap Remote Terraform State (Recommended)

Run once in your new production Azure subscription so `terraform.tfstate` is stored safely in Azure (never locally or in Git):

```bash
SUB_ID="<PROD_SUBSCRIPTION_ID>"
STATE_RG="rg-dynamiteball-tfstate-prod"
STATE_SA="stdynamiteballtfstate01"   # Must be globally unique (3-24 lowercase alphanumeric)

az group create --name "$STATE_RG" --location westus --subscription "$SUB_ID"
az storage account create --name "$STATE_SA" --resource-group "$STATE_RG" --location westus --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false
az storage account blob-service-properties update --account-name "$STATE_SA" --resource-group "$STATE_RG" --enable-versioning true
az storage container create --name tfstate --account-name "$STATE_SA" --auth-mode login
```

Then uncomment the `backend "azurerm"` block in `versions.tf` and set your `storage_account_name`.

---

## Step 2 — Configure Variables

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` (gitignored) and fill in:
- `subscription_id`
- `frontend_url`
- `blob_cors_allowed_origins`
- `video_vm_ssh_public_key`
- `ssh_allowed_cidrs` (your office/admin public IP with `/32`)

---

## Step 3 — Provision ACR & Build Initial `dynamicball` Image

Because the Container App pulls `dynamicball:latest` from your private ACR, create the Resource Group + ACR first and push the initial image using Azure Cloud Build (no local Docker required):

```bash
terraform init
terraform apply -target=azurerm_container_registry.main
```

Grab the ACR name and build the Spring Boot image from `../dynamicball`:

> **Note:** Check `dynamicball/Dockerfile` line 11 before building — ensure the JAR filename matches `pom.xml` (`dynamiteball-0.0.1-SNAPSHOT.jar` or `target/*.jar`).

```bash
ACR_NAME=$(terraform output -raw acr_name)   # or check the ACR name from the apply output
az acr build --registry "$ACR_NAME" --image dynamicball:latest ../dynamicball
```

---

## Step 4 — Deploy Full Production Stack

```bash
terraform plan -out=prod.tfplan
terraform apply prod.tfplan
```

Review the generated outputs:
```bash
terraform output
```

---

## Step 5 — Configure CI/CD & Post-Deploy Setup

### A. Video Streaming VM (GitHub Actions Secrets & Vars)
Retrieve the auto-generated production secrets from Key Vault and set them in your `video streaming` GitHub repository:

```bash
KV_NAME=$(terraform output -raw key_vault_name)
az keyvault secret show --vault-name "$KV_NAME" --name storage-connection-string --query value -o tsv
az keyvault secret show --vault-name "$KV_NAME" --name jwt-secret --query value -o tsv
```

Set in GitHub Actions (`video streaming` repo):
- **Secrets:**
  - `VIDEO_VM_HOST` = `terraform output -raw video_vm_public_ip`
  - `VIDEO_VM_USER` = `azureuser`
  - `VIDEO_VM_SSH_KEY` = private key matching `video_vm_ssh_public_key`
  - `AZURE_CONNECTION_STRING` = Key Vault `storage-connection-string`
  - `JWT_SECRET` = Key Vault `jwt-secret`
- **Variables:**
  - `AZURE_CONTAINER_NAME` = `games-recordings`
  - `TEMP_BASE_DIR` = `/mnt/video-temp`
  - `SAS_EXPIRY_HOURS` = `168`
  - `MAX_SEGMENT_SIZE_MB` = `100`
  - `MAX_PLAYERS_PER_MATCH` = `10`

Enable HTTPS on the Video Streaming VM once you point a DNS A record (e.g., `video.yourdomain.com`) to `video_vm_public_ip`:
```bash
ssh azureuser@<video_vm_public_ip>
sudo certbot --nginx -d video.yourdomain.com
```

### B. `dynamicball` Container App CI/CD
In GitHub Actions (`dynamicball` repo), build/push to ACR and update the Container App revision:
```bash
az acr build --registry <acr_name> --image dynamicball:${GITHUB_SHA} .
az containerapp update \
  --name <dynamicball_container_app_name> \
  --resource-group <resource_group_name> \
  --image <acr_login_server>/dynamicball:${GITHUB_SHA}
```
(`container_app.tf` includes `ignore_changes = [template[0].container[0].image]` so Terraform will not revert CI/CD image releases.)

### C. Connecting to Private MySQL (SSH Tunnel / Workbench / CLI)
Because MySQL Flexible Server is private inside the VNet, use `vm-video-prod` as your SSH jump host:

- **MySQL Workbench / DBeaver ("Standard TCP/IP over SSH"):**
  - **SSH Hostname:** `<video_vm_public_ip>` (port `22`)
  - **SSH Username:** `azureuser` + your private SSH key
  - **MySQL Hostname:** `<mysql_fqdn>` (from `terraform output -raw mysql_fqdn`), port `3306`
  - **Username:** `dynamite_admin`
  - **Password:** `az keyvault secret show --vault-name "$KV_NAME" --name mysql-admin-password --query value -o tsv`
  - **SSL:** Require / Enabled

- **Local SSH port-forward (for local CLI / `mysqldump`):**
  ```bash
  ssh -i ~/.ssh/dynamiteball_video_prod -L 3307:<mysql_fqdn>:3306 azureuser@<video_vm_public_ip> -N
  # Connect locally to 127.0.0.1:3307 with SSL enabled
  ```

- **Direct `mysql` / `mysqldump` on the VM (`mysql-client` is pre-installed):**
  ```bash
  ssh azureuser@<video_vm_public_ip>
  mysql -h <mysql_fqdn> -u dynamite_admin -p --ssl-mode=REQUIRED dynamiteballdb
  ```

### D. Hardening After First Launch
1. Once Spring Boot creates the initial MySQL schema, set `spring_jpa_ddl_auto = "validate"` in `terraform.tfvars` and re-apply.
2. Add `.requestMatchers("/actuator/health").permitAll()` in `SecurityConfig.java`, then switch the Container App probes in `container_app.tf` from `TCP` to `HTTP` on `/actuator/health`.
3. When ready to send emails from your own domain instead of `*.azurecomm.net`, add a `CustomerManaged` `azurerm_email_communication_service_domain` in `email.tf` and verify its TXT/SPF/DKIM records.
