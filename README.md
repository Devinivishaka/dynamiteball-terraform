# DynamiteBall Production Deployment Guide (Azure)

Complete end-to-end runbook covering initial setup, Terraform provisioning, Docker image builds/updates, FastAPI VM deployment, Key Vault secrets, MySQL Workbench access, initial user seeding, and log monitoring.

---

## 1. Architecture Overview

| Component | Azure Service | Production Spec | Region |
| :--- | :--- | :--- | :--- |
| **Resource Group** | Pre-existing RG (`Dynamite_ball`) | Owner + Contributor scoped | `centralus` (metadata) |
| **`dynamicball` Backend** | Azure Container App (`ca-dynamicball-prod`) | `1.0 vCPU / 2 GiB RAM`, `min=0` (testing; `1` for launch) / `max=1`, Consumption, VNet-injected | `westus2` |
| **`video streaming` Backend** | Ubuntu 24.04 LTS VM (`vm-video-prod`) | `Standard_B2ls_v2` (testing; `Standard_D2s_v5` for launch), `64 GB` OS SSD, `128 GB` `StandardSSD_LRS` data disk at `/mnt/video-temp`, Nginx + Uvicorn + FFmpeg | `westus2` |
| **Database** | Azure Database for MySQL Flexible Server | `B_Standard_B1ms` (testing; `B_Standard_B2s` for launch), `64 GB` auto-grow, MySQL `8.0.21`, Private VNet + SSL enforced, 14-day backups | `westus2` |
| **Blob Storage** | Storage Account (`stdynamiteballprodw816m`) | Standard GPv2, `ZRS`, TLS 1.2, 4 private containers (`profile-pictures`, `match-videos`, `match-thumbnails`, `games-recordings`), CORS enabled | `westus2` |
| **Email Service** | Azure Communication Services + Email | `acs-dynamiteball-prod-w816m` + `ecs-dynamiteball-prod-w816m` (`AzureManagedDomain`) | `United States` |
| **Container Registry** | Azure Container Registry (`acrdynamiteballprodw816m`) | `Basic` SKU, Managed Identity `AcrPull` (no admin keys) | `westus` |
| **Secrets** | Azure Key Vault (`kv-dynamiteball-w816m`) | RBAC-enabled, 30-day soft delete, purge protection enabled | `westus` |
| **Monitoring** | Log Analytics Workspace (`law-dynamiteball-prod-westus2`) | `PerGB2018`, 30-day retention | `westus2` |
| **Terraform State** | Storage Account (`stdynballtfstateprod01`) | `Standard_LRS`, versioning enabled, container `tfstate` | `westus` |

### Live Production Endpoints & Identifiers

- **Subscription:** `Azure subscription 1` (`b758fb40-1b89-4967-9ad7-a7f6a4be27ad`) — Tenant: `mccormackenergy.com` (`da663ca4-f7fa-4156-91a9-ae9b679bc0d0`)
- **`dynamicball` API:** `https://ca-dynamicball-prod.salmonsea-534ac5a7.westus2.azurecontainerapps.io`
- **`dynamicball` Swagger:** `https://ca-dynamicball-prod.salmonsea-534ac5a7.westus2.azurecontainerapps.io/swagger-ui/index.html`
- **`video streaming` API:** `https://video.dynamiteball.production.protonestpcb.store` (Public IP: `13.66.153.145`, Private VNet IP: `10.10.3.4`)
- **`video streaming` Docs / Health:** `https://video.dynamiteball.production.protonestpcb.store/docs` | `https://video.dynamiteball.production.protonestpcb.store/health`
- **MySQL Private FQDN:** `mysql-dynamiteball-prod-westus2-w816m.mysql.database.azure.com` (DB: `dynamiteballdb`, User: `dynamite_admin`)
- **Email Sender:** `DoNotReply@d039c239-9414-44b3-812a-275b468280ca.azurecomm.net`
- **ACR Login Server:** `acrdynamiteballprodw816m.azurecr.io`
- **Key Vault:** `kv-dynamiteball-w816m`

---

## 2. Prerequisites (Windows PowerShell)

Install required tools once:

```powershell
# Azure CLI (if not already installed)
winget install Microsoft.AzureCLI

# Terraform
winget install Hashicorp.Terraform

# Docker Desktop or Rancher Desktop (required for building & pushing images locally)
```

Verify installations:

```powershell
az --version
terraform -version
docker --version
ssh-keygen -?
```

---

## 3. Step 1 — Sign In to Azure (`az login`)

Log in to the production Azure account (`mccormackenergy.com`) and select the production subscription:

```powershell
az login
# When prompted, select: Azure subscription 1 (b758fb40-1b89-4967-9ad7-a7f6a4be27ad) — mccormackenergy.com

# Or explicitly set the subscription:
az account set --subscription "b758fb40-1b89-4967-9ad7-a7f6a4be27ad"

# Verify active subscription & tenant:
az account show --query "{name:name, id:id, tenantId:tenantId, user:user.name}" -o table
```

Verify required Resource Providers are registered (needed when using RG-scoped permissions with `resource_provider_registrations = "none"` in `providers.tf`):

```powershell
az provider list --query "[?namespace=='Microsoft.App' || namespace=='Microsoft.DBforMySQL' || namespace=='Microsoft.Communication' || namespace=='Microsoft.ContainerRegistry' || namespace=='Microsoft.KeyVault' || namespace=='Microsoft.OperationalInsights' || namespace=='Microsoft.Storage' || namespace=='Microsoft.Compute' || namespace=='Microsoft.Network'].{Namespace:namespace, State:registrationState}" -o table
```

---

## 4. Step 2 — Generate VM SSH Key & Configure `terraform.tfvars`

Generate an Ed25519 SSH key pair for the Video Streaming VM (keep the private key safe and never commit it):

```powershell
ssh-keygen -t ed25519 -f "$HOME\.ssh\dynamiteball_video_prod" -C "dynamiteball-video-prod"

# View your public key:
Get-Content "$HOME\.ssh\dynamiteball_video_prod.pub"

# Find your current public IP for SSH firewalling:
(Invoke-RestMethod -Uri "https://api.ipify.org") + "/32"
```

Create `terraform.tfvars` (gitignored) inside `d:\dynamit\terraform-dynamiteball`:

```powershell
cd d:\dynamit\terraform-dynamiteball
Copy-Item terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
subscription_id          = "b758fb40-1b89-4967-9ad7-a7f6a4be27ad"
resource_group_name      = "Dynamite_ball"
location                 = "westus2"
shared_services_location = "westus"
environment              = "prod"
storage_replication_type = "ZRS"

# Flutter mobile app (no web frontend URL required)
frontend_url              = ""
blob_cors_allowed_origins = ["*"]

# Video Streaming VM SSH access
video_vm_ssh_public_key = "ssh-ed25519 AAAA... dynamiteball-video-prod"
ssh_allowed_cidrs       = ["YOUR_PUBLIC_IP/32"]
```

---

## 5. Step 3 — Bootstrap Remote Terraform State (One-Time)

Create the Azure Storage Account and `tfstate` container inside `Dynamite_ball` so `terraform.tfstate` is safely stored in Azure with blob versioning:

```powershell
$SUB_ID   = "b758fb40-1b89-4967-9ad7-a7f6a4be27ad"
$STATE_RG = "Dynamite_ball"
$STATE_SA = "stdynballtfstateprod01"

az storage account create `
  --name $STATE_SA `
  --resource-group $STATE_RG `
  --location westus `
  --sku Standard_LRS `
  --min-tls-version TLS1_2 `
  --allow-blob-public-access false `
  --subscription $SUB_ID -o table

az storage account blob-service-properties update `
  --account-name $STATE_SA `
  --resource-group $STATE_RG `
  --enable-versioning true `
  --subscription $SUB_ID -o none

az storage container create `
  --name tfstate `
  --account-name $STATE_SA `
  --auth-mode key `
  --subscription $SUB_ID -o table
```

This matches the `backend "azurerm"` block in `versions.tf`.

---

## 6. Step 4 — Initialize Terraform & Provision ACR First

> **Note:** In Windows PowerShell 5.1, quote flags containing dots (`'-target=...'`, `'-out=...'`) so PowerShell does not split the argument.

```powershell
cd d:\dynamit\terraform-dynamiteball
$env:ARM_SUBSCRIPTION_ID = "b758fb40-1b89-4967-9ad7-a7f6a4be27ad"

# Initialize remote state backend and download providers
terraform init

# Validate HCL syntax
terraform validate

# Create Azure Container Registry first so we can push the initial image
terraform apply '-target=azurerm_container_registry.main' -auto-approve
```

---

## 7. Step 5 — Build & Push `dynamicball` Docker Image to ACR

> **Why local Docker instead of `az acr build`?** ACR Tasks (`az acr build`) are disabled on this subscription (`TasksOperationsNotAllowed`). Use local Docker (`docker build` + `docker push`).
>
> Ensure `d:\dynamit\dynamicball\Dockerfile` line 11 copies `*.jar` (`COPY --from=build /app/target/*.jar app.jar`).

```powershell
# 1. Authenticate local Docker to ACR
az acr login `
  --name acrdynamiteballprodw816m `
  --resource-group Dynamite_ball `
  --subscription b758fb40-1b89-4967-9ad7-a7f6a4be27ad

# 2. Build linux/amd64 image from the Spring Boot repo
docker build --platform linux/amd64 `
  -t acrdynamiteballprodw816m.azurecr.io/dynamicball:latest `
  "d:\dynamit\dynamicball"

# 3. Push image to ACR
docker push acrdynamiteballprodw816m.azurecr.io/dynamicball:latest
```

---

## 8. Step 6 — Plan & Apply Full Terraform Stack

```powershell
cd d:\dynamit\terraform-dynamiteball
$env:ARM_SUBSCRIPTION_ID = "b758fb40-1b89-4967-9ad7-a7f6a4be27ad"

# Preview all changes
terraform plan '-out=prod.tfplan'

# Apply full production infrastructure (~10–15 minutes)
terraform apply "prod.tfplan"

# View all generated outputs
terraform output
```

Verify the live `dynamicball` Container App:

```powershell
az containerapp revision list `
  --name ca-dynamicball-prod `
  --resource-group Dynamite_ball `
  --query "[].{Name:name, Active:properties.active, Running:properties.runningState, Replicas:properties.replicas}" -o table

Invoke-WebRequest -Uri "https://ca-dynamicball-prod.salmonsea-534ac5a7.westus2.azurecontainerapps.io/swagger-ui/index.html" -UseBasicParsing | Select-Object StatusCode
```

---

## 9. Step 7 — Deploy `video streaming` FastAPI Backend to the VM

First verify `cloud-init` finished on the VM (FFmpeg, Nginx, `mysql-client`, and `/mnt/video-temp` 128 GB SSD):

```powershell
ssh -i "$HOME\.ssh\dynamiteball_video_prod" azureuser@13.66.153.145 "cloud-init status; df -h /mnt/video-temp; ffmpeg -version | head -n 1; nginx -v 2>&1; mysql --version"
```

Deploy the FastAPI code, generate `.env` from Key Vault secrets, install dependencies, and start `video-streaming.service`:

```powershell
$KEY        = "$HOME\.ssh\dynamiteball_video_prod"
$VM         = "azureuser@13.66.153.145"
$REMOTE_DIR = "/home/azureuser/git-repos/dynamite-ball-video-stream"

# 1. Copy source files to VM
scp -i $KEY -r "d:\dynamit\video streaming\app" "d:\dynamit\video streaming\requirements.txt" "${VM}:${REMOTE_DIR}/"

# 2. Fetch production secrets from Key Vault
$CONN = az keyvault secret show --vault-name kv-dynamiteball-w816m --name storage-connection-string --subscription b758fb40-1b89-4967-9ad7-a7f6a4be27ad --query value -o tsv
$JWT  = az keyvault secret show --vault-name kv-dynamiteball-w816m --name jwt-secret --subscription b758fb40-1b89-4967-9ad7-a7f6a4be27ad --query value -o tsv

# 3. Write LF-encoded .env and upload securely
$envContent = @(
  "AZURE_CONNECTION_STRING=$CONN"
  "AZURE_CONTAINER_NAME=games-recordings"
  "SAS_EXPIRY_HOURS=168"
  "TEMP_BASE_DIR=/mnt/video-temp"
  "MAX_SEGMENT_SIZE_MB=100"
  "MAX_PLAYERS_PER_MATCH=10"
  "JWT_SECRET=$JWT"
) -join "`n"
$tmpEnv = Join-Path $env:TEMP "video_prod_env.tmp"
[System.IO.File]::WriteAllText($tmpEnv, $envContent + "`n", (New-Object System.Text.UTF8Encoding($false)))
try {
  scp -i $KEY $tmpEnv "${VM}:${REMOTE_DIR}/.env"
} finally {
  Remove-Item -Force -ErrorAction SilentlyContinue $tmpEnv
}

# 4. Install dependencies and restart systemd service
ssh -i $KEY $VM @"
set -e
APP_DIR="/home/azureuser/git-repos/dynamite-ball-video-stream"
chmod 600 "$APP_DIR/.env"
cd "$APP_DIR"
[ -d "$APP_DIR/venv" ] || python3 -m venv "$APP_DIR/venv"
"$APP_DIR/venv/bin/pip" install --upgrade pip --quiet
"$APP_DIR/venv/bin/pip" install -r requirements.txt --quiet
sudo systemctl daemon-reload
sudo systemctl restart video-streaming
sleep 3
sudo systemctl status video-streaming --no-pager | head -n 12
curl -sf http://127.0.0.1:8000/health
"@

# 5. Verify externally via Nginx (HTTPS)
Invoke-RestMethod -Uri "https://video.dynamiteball.production.protonestpcb.store/health"
```

---

## 10. Ongoing Releases — Pushing New Code Updates

### A. Deploy a New Version of `dynamicball` (Docker Build → Push → Update Container App)

Because `container_app.tf` sets `lifecycle { ignore_changes = [template[0].container[0].image] }`, updating the Container App image will not conflict with Terraform.

Always use a unique version tag (e.g., timestamp or Git commit SHA) so Azure Container Apps creates a fresh revision:

```powershell
$TAG = (Get-Date -Format "yyyyMMdd-HHmm")
$IMAGE = "acrdynamiteballprodw816m.azurecr.io/dynamicball:$TAG"

# 1. Login to ACR
az acr login --name acrdynamiteballprodw816m --resource-group Dynamite_ball --subscription b758fb40-1b89-4967-9ad7-a7f6a4be27ad

# 2. Build & push new tagged image (plus latest)
docker build --platform linux/amd64 -t $IMAGE -t "acrdynamiteballprodw816m.azurecr.io/dynamicball:latest" "d:\dynamit\dynamicball"
docker push $IMAGE
docker push "acrdynamiteballprodw816m.azurecr.io/dynamicball:latest"

# 3. Roll out new revision on Container App
az containerapp update `
  --name ca-dynamicball-prod `
  --resource-group Dynamite_ball `
  --subscription b758fb40-1b89-4967-9ad7-a7f6a4be27ad `
  --image $IMAGE

# 4. Verify active revision
az containerapp revision list `
  --name ca-dynamicball-prod `
  --resource-group Dynamite_ball `
  --query "[].{Name:name, Active:properties.active, Running:properties.runningState, Replicas:properties.replicas}" -o table
```

### B. Deploy a New Version of `video streaming` (FastAPI VM)

Either push to `main` (with GitHub Actions configured — see Section 11) or run directly from PowerShell:

```powershell
$KEY = "$HOME\.ssh\dynamiteball_video_prod"
$VM  = "azureuser@13.66.153.145"

scp -i $KEY -r "d:\dynamit\video streaming\app" "d:\dynamit\video streaming\requirements.txt" "${VM}:/home/azureuser/git-repos/dynamite-ball-video-stream/"
ssh -i $KEY $VM "cd /home/azureuser/git-repos/dynamite-ball-video-stream && ./venv/bin/pip install -r requirements.txt --quiet && sudo systemctl restart video-streaming && sleep 3 && curl -sf http://127.0.0.1:8000/health"
```

---

## 11. GitHub Actions CI/CD Configuration (`video streaming`)

Set these in the `video streaming` GitHub repository (**Settings → Secrets and variables → Actions**):

- **Secrets:**
  - `VIDEO_VM_HOST` = `13.66.153.145`
  - `VIDEO_VM_USER` = `azureuser`
  - `VIDEO_VM_SSH_KEY` = contents of `C:\Users\visha\.ssh\dynamiteball_video_prod`
  - `AZURE_CONNECTION_STRING` = Key Vault secret `storage-connection-string`
  - `JWT_SECRET` = Key Vault secret `jwt-secret`
- **Variables:**
  - `AZURE_CONTAINER_NAME` = `games-recordings`
  - `TEMP_BASE_DIR` = `/mnt/video-temp`
  - `SAS_EXPIRY_HOURS` = `168`
  - `MAX_SEGMENT_SIZE_MB` = `100`
  - `MAX_PLAYERS_PER_MATCH` = `10`

---

## 12. Retrieving Secrets from Azure Key Vault

### Via PowerShell CLI

```powershell
# Copy MySQL password directly to clipboard
az keyvault secret show --vault-name kv-dynamiteball-w816m --name mysql-admin-password --query value -o tsv | Set-Clipboard

# View other secrets
az keyvault secret show --vault-name kv-dynamiteball-w816m --name jwt-secret --query value -o tsv
az keyvault secret show --vault-name kv-dynamiteball-w816m --name storage-connection-string --query value -o tsv
az keyvault secret show --vault-name kv-dynamiteball-w816m --name storage-account-key --query value -o tsv
az keyvault secret show --vault-name kv-dynamiteball-w816m --name acs-connection-string --query value -o tsv
```

### Via Azure Portal

1. Go to https://portal.azure.com → switch directory to **`mccormackenergy.com`**.
2. Open Resource Group **`Dynamite_ball`** → **`kv-dynamiteball-w816m`**.
3. Left menu → **Objects** → **Secrets** → click a secret → click the **Current Version** → **Show Secret Value**.

---

## 13. Connecting to Private MySQL (Workbench & CLI)

Because MySQL Flexible Server is private inside the VNet, tunnel through `vm-video-prod` (`13.66.153.145`).

### Option A — MySQL Workbench (`Standard TCP/IP over SSH`)

| Field | Value |
| :--- | :--- |
| **Connection Method** | `Standard TCP/IP over SSH` |
| **SSH Hostname** | `13.66.153.145:22` |
| **SSH Username** | `azureuser` |
| **SSH Key File** | `C:\Users\visha\.ssh\dynamiteball_video_prod` |
| **MySQL Hostname** | `mysql-dynamiteball-prod-westus2-w816m.mysql.database.azure.com` |
| **MySQL Port** | `3306` |
| **Username** | `dynamite_admin` |
| **Password** | Key Vault secret `mysql-admin-password` |
| **Default Schema** | `dynamiteballdb` |
| **SSL tab → Use SSL** | `Require` |

### Option B — PowerShell Local SSH Tunnel (if Workbench rejects Ed25519 keys)

```powershell
# Keep this terminal open:
ssh -i "$HOME\.ssh\dynamiteball_video_prod" -L 3307:mysql-dynamiteball-prod-westus2-w816m.mysql.database.azure.com:3306 azureuser@13.66.153.145 -N
```
Then connect MySQL Workbench using **Standard (TCP/IP)** to `127.0.0.1`, port `3307`, SSL = `Require`.

### Option C — Direct CLI on the VM

```powershell
ssh -i "$HOME\.ssh\dynamiteball_video_prod" azureuser@13.66.153.145
mysql -h mysql-dynamiteball-prod-westus2-w816m.mysql.database.azure.com -u dynamite_admin -p --ssl-mode=REQUIRED dynamiteballdb
```

### Seed Initial `SUPER_ADMIN` User (SQL)

```sql
USE dynamiteballdb;

INSERT INTO users (
    first_name, last_name, username, password, role,
    created_at, last_login, profile_image_url
)
VALUES (
    'Vishaka', 'Devini', 'wgvdevini@gmail.com', 'CHANGE_ME_PASSWORD', 'SUPER_ADMIN',
    NOW(), NOW(), NULL
);

SET @new_id = LAST_INSERT_ID();
UPDATE users SET user_id = CONCAT('U_', LPAD(@new_id, 3, '0')) WHERE id = @new_id;
SELECT id, user_id, first_name, last_name, username, role FROM users WHERE id = @new_id;
```

---

## 14. Viewing Logs & Diagnostics

### `dynamicball` Container App Logs

```powershell
# Live console tail
az containerapp logs show `
  --name ca-dynamicball-prod `
  --resource-group Dynamite_ball `
  --tail 100 --follow

# Historical logs via Log Analytics Workspace
$WS_ID = az monitor log-analytics workspace show `
  --resource-group Dynamite_ball `
  --workspace-name law-dynamiteball-prod-westus2 `
  --query customerId -o tsv

az monitor log-analytics query `
  --workspace $WS_ID `
  --analytics-query "ContainerAppConsoleLogs_CL | where ContainerAppName_s == 'ca-dynamicball-prod' | order by TimeGenerated desc | take 50 | project TimeGenerated, Log_s" -o table
```

- **Azure Portal:** `Dynamite_ball` → `ca-dynamicball-prod` → **Monitoring** → **Log stream** (live) or **Logs** (history).

### `video streaming` VM Logs

```powershell
# FastAPI / Uvicorn service logs
ssh -i "$HOME\.ssh\dynamiteball_video_prod" azureuser@13.66.153.145 "sudo journalctl -u video-streaming -n 100 -f"

# Nginx access / error logs
ssh -i "$HOME\.ssh\dynamiteball_video_prod" azureuser@13.66.153.145 "sudo tail -n 100 /var/log/nginx/error.log"
```

### Email Delivery Metrics (ACS)

```powershell
az monitor metrics list `
  --resource "/subscriptions/b758fb40-1b89-4967-9ad7-a7f6a4be27ad/resourceGroups/Dynamite_ball/providers/Microsoft.Communication/communicationServices/acs-dynamiteball-prod-w816m" `
  --metric "DeliveryStatusUpdate" `
  --dimension MessageStatus `
  --interval PT5M -o json
```

- **Azure Portal:** `Dynamite_ball` → `acs-dynamiteball-prod-w816m` → **Monitoring** → **Metrics** → `DeliveryStatusUpdate` → Split by `MessageStatus`.

---

## 15. Post-Launch Hardening & Maintenance

1. **Enable HTTPS on the Video Streaming VM:** Point a DNS A record (e.g., `video.yourdomain.com`) to `13.66.153.145`, then run:
   ```bash
   ssh -i ~/.ssh/dynamiteball_video_prod azureuser@13.66.153.145
   sudo certbot --nginx -d video.yourdomain.com
   ```
2. **Update SSH Allowed IP (if your ISP IP changes):** Update `ssh_allowed_cidrs` in `terraform.tfvars` and run:
   ```powershell
   cd d:\dynamit\terraform-dynamiteball
   $env:ARM_SUBSCRIPTION_ID = "b758fb40-1b89-4967-9ad7-a7f6a4be27ad"
   terraform apply -auto-approve
   ```
3. **Lock Down Hibernate Schema Changes:** After confirming all tables exist in `dynamiteballdb`, add `spring_jpa_ddl_auto = "validate"` to `terraform.tfvars` and run `terraform apply`.
4. **Custom Email Domain (recommended for inbox placement):** Add a `CustomerManaged` domain in `email.tf` (SPF + DKIM DNS verification) to prevent Gmail from routing `*.azurecomm.net` OTP emails to Spam.
5. **Back Up Your SSH Private Key:** Store `C:\Users\visha\.ssh\dynamiteball_video_prod` securely (e.g., password manager or encrypted backup).
