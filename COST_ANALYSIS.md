# DynamiteBall Production — Azure Cost Analysis

**Environment:** Production (`Dynamite_ball` Resource Group)  
**Subscription:** `Azure subscription 1` (`b758fb40-1b89-4967-9ad7-a7f6a4be27ad` — `mccormackenergy.com`)  
**Primary Region:** `westus2` (Shared ACR & Key Vault in `westus`)  
**Pricing Basis:** Actual Azure Cost Management rates measured Dec 18–22, 2026 + Azure West US 2 Pay-As-You-Go rates (USD)  
**Last Updated:** December 22, 2026 *(currently configured in **Always-On Testing Mode**)*

---

## 1. Executive Summary

| Mode / Usage Tier | Active SKUs & Usage Profile | Estimated Monthly Cost (USD) |
| :--- | :--- | :---: |
| **Current — Always-On Testing** | VM `Standard_B2ls_v2`, MySQL `B_Standard_B1ms`, `StandardSSD_LRS` data disk, Container App `min_replicas = 0` | **$70 – $85 / mo** |
| **Production — Low / Launch** | VM `Standard_D2s_v5`, MySQL `B_Standard_B2s`, `Premium_LRS` disk, `min_replicas = 1`, < 200 GB stored, < 100 GB watched | **$160 – $175 / mo** |
| **Production — Normal Traffic** | Production SKUs + ~500 GB videos stored, ~500 GB watched/mo, daily matches | **$225 – $240 / mo** |
| **Production — Heavy Usage** | Production SKUs + ~2 TB videos stored, ~1.5 TB watched/mo, high API activity | **$390 – $405 / mo** |

### Current Always-On Testing Breakdown (~$70 – $85 / mo)

| Resource | Current Testing SKU / Setting | Est. Monthly Cost (USD) |
| :--- | :--- | ---: |
| `vm-video-prod` | `Standard_B2ls_v2` (2 vCPU, 4 GiB RAM, 24/7) | **$27.00 – $30.00** |
| `mysql-dynamiteball-prod-westus2-w816m` | `B_Standard_B1ms` (1 vCPU, 2 GiB RAM + 64 GB SSD, 24/7) | **$19.00 – $22.00** |
| `datadisk-video-temp-prod` | 128 GB `StandardSSD_LRS` | **$9.60** |
| `osdisk-video-prod` | 64 GB `Premium_LRS` ($0 under current free tier; ~$10.21 std) | **$0.00 – $10.21** |
| `pip-video-prod` & `capp-svc-lb-ip` | 2 × Standard Static Public IPs | **$7.30** |
| `acrdynamiteballprodw816m` | Container Registry (`Basic`) | **$5.00** |
| `ca-dynamicball-prod` | `1 vCPU / 2 GiB`, `min_replicas = 0` (scales to zero when idle) | **$0.50 – $2.00** |
| DNS, Key Vault, Blob, ACS Email, Logs | Testing volume | **< $1.00** |
| **Current Testing Total (24/7 online)** | | **$70 – $85 / mo** |

> **Switching Back to Production Before Go-Live:** Update these 4 lines in `terraform.tfvars` and run `terraform apply`:
> ```hcl
> mysql_sku_name           = "B_Standard_B2s"   # or "GP_Standard_D2ds_v4"
> video_vm_size            = "Standard_D2s_v5"
> video_vm_data_disk_type  = "Premium_LRS"
> dynamicball_min_replicas = 1
> ```

---

## 2. Production Launch Fixed Infrastructure Breakdown

When restored to full production SKUs (`Standard_D2s_v5`, `B_Standard_B2s`, `Premium_LRS`), these resources run 24/7:

| Resource Name | Azure Service & SKU | Specification | Est. Monthly Cost (USD) | Notes |
| :--- | :--- | :--- | ---: | :--- |
| `vm-video-prod` | Virtual Machine (`Standard_D2s_v5`) | 2 vCPU, 8 GiB RAM, Ubuntu 24.04 | **$70.08** | Measured ~$0.096/hr × 730 hrs |
| `mysql-dynamiteball-prod-westus2-w816m` | MySQL Flexible Server (`B_Standard_B2s`) | 2 vCPU, 4 GiB RAM + 64 GB SSD, 14-day backups | **$38.00 – $42.00** | Compute ~$31–$35 + 64 GB storage ~$7.40 |
| `datadisk-video-temp-prod` | Managed Disk (`P10`, `Premium_LRS`) | 128 GB SSD mounted at `/mnt/video-temp` | **$19.71** | Fast scratch disk for `.ts` segments & FFmpeg |
| `osdisk-video-prod` | Managed Disk (`P6`, `Premium_LRS`) | 64 GB OS SSD | **$0.00 – $10.21** | Currently $0.00 under subscription allowance; ~$10.21 standard |
| `pip-video-prod` & `capp-svc-lb-ip` | 2 × Standard Static Public IPs | Video VM IP (`13.66.153.145`) + ACA LB IP | **$7.30** | 2 × ~$3.65/mo |
| `acrdynamiteballprodw816m` | Azure Container Registry (`Basic`) | 10 GB included storage | **$5.00** | Fixed ~$0.167/day |
| `privatelink.mysql.database.azure.com` | Azure Private DNS Zone | Private VNet resolution for MySQL | **$0.50** | Fixed |
| `kv-dynamiteball-w816m` | Azure Key Vault (`Standard`) | 5 production secrets | **< $0.25** | $0.03 per 10,000 operations |
| `stdynballtfstateprod01` | Storage Account (`Standard_LRS`) | Terraform remote state (< 1 MB) | **< $0.05** | Negligible |
| Let's Encrypt TLS (`certbot`) | SSL Certificate | `video.dynamiteball.production.protonestpcb.store` | **$0.00** | Free, auto-renewing |
| **Fixed Baseline Subtotal** | | | **$141 – $155 / mo** | |

> **Note on `me_cae-dynamiteball-prod_dynamite_ball_westus2`:** Azure automatically creates this managed Resource Group for VNet-injected Container Apps. Its only billed resource is `capp-svc-lb-ip` (~$3.65/mo), which is already included in the Public IPs row above.

---

## 3. Capped Variable Compute (`ca-dynamicball-prod`)

`ca-dynamicball-prod` runs on the Azure Container Apps **Consumption** workload profile (`1.0 vCPU / 2 GiB RAM`), pinned to **`min_replicas = 1, max_replicas = 1`**:

| Activity Level | Estimated Monthly Cost (USD) | Basis |
| :--- | ---: | :--- |
| **Mostly Idle / Launch** | **$13 – $15** | Measured actual spend: $1.47 over ~3.5 days |
| **Normal Active Production** (6–8 hrs active/day) | **$25 – $35** | Mix of active and idle per-second billing |
| **100% Active 24/7 (Hard Maximum Cap)** | **$74** | Theoretical maximum for 1 replica (after free monthly grant) |

---

## 4. Usage-Based Variable Costs (Scales With Matches & Users)

### A. Azure Blob Storage (`stdynamiteballprodw816m` — Hot `ZRS`, `westus2`)
- **Unit Rate:** ~**$0.025 / GB / month** (plus minor transaction fees).
- **Important App Detail:** During `/finalize`, the `video streaming` backend uploads **both** `video.mp4` and the `hls/` segment directory, meaning each recorded player video consumes roughly **2×** its raw file size in Blob Storage.

| Total Stored Data | Equivalent Raw Match Footage | Est. Monthly Cost (USD) |
| ---: | ---: | ---: |
| 200 GB | ~100 GB | **$5.00** |
| 500 GB | ~250 GB | **$12.50** |
| 1 TB (1,000 GB) | ~500 GB | **$25.00** |
| 2 TB (2,000 GB) | ~1 TB | **$50.00** |
| 5 TB (5,000 GB) | ~2.5 TB | **$125.00** |

### B. Outbound Bandwidth / Video Playback Egress
- **Inbound uploads (Flutter → VM → Blob in `westus2`):** **$0.00 (Free)** — Azure does not charge for inbound data transfer or same-region VM-to-Blob traffic.
- **Outbound playback (Blob → Flutter devices):** **First 100 GB / month free**, then ~**$0.087 / GB**.

| Monthly Video Watched (Egress) | Billable GB | Est. Monthly Cost (USD) |
| ---: | ---: | ---: |
| 100 GB | 0 GB | **$0.00** |
| 500 GB | 400 GB | **$34.80** |
| 1 TB (1,000 GB) | 900 GB | **$78.30** |
| 1.5 TB (1,500 GB) | 1,400 GB | **$121.80** |
| 3 TB (3,000 GB) | 2,900 GB | **$252.30** |

### C. Email Service & Logging
- **Azure Communication Services Email (`acs-dynamiteball-prod-w816m`):** **$0.00025 per email** (1,000 OTP emails = $0.25; 10,000 OTP emails = $2.50).
- **Log Analytics Workspace (`law-dynamiteball-prod-westus2`):** **$0 – $5 / month** (`spring.jpa.show-sql=false` keeps log ingestion minimal; ~$2.76/GB after free allowance).

---

## 5. Combined Monthly Scenario Breakdown

| Cost Category | Low / Launch | Normal Production | Heavy Usage |
| :--- | ---: | ---: | ---: |
| Fixed Infrastructure (VM, MySQL `B2s`, Disks, ACR, IPs, DNS, KV) | $141 – $155 | $145 – $155 | $150 – $155 |
| Container App (`ca-dynamicball-prod`, 1 vCPU / 2 GiB) | $14 | $30 | $60 |
| Blob Storage (`stdynamiteballprodw816m`, Hot ZRS) | $5 *(200 GB)* | $13 *(500 GB)* | $50 *(2 TB)* |
| Video Playback Egress | $0 *(≤ 100 GB)* | $35 *(500 GB)* | $122 *(1.5 TB)* |
| ACS Email + Log Analytics | $1 | $5 | $10 |
| **Total Estimated Monthly Spend** | **$161 – $175** | **$228 – $238** | **$392 – $397** |

---

## 6. Actual Spend Recorded So Far (Dec 18 – Dec 22, 2026)

Before the MySQL resize on Dec 22 (~3.5–4 billed days on the original `GP_Standard_D2ds_v4` MySQL SKU):

| Scope | Spend to Date (USD) | Notes |
| :--- | ---: | :--- |
| `Dynamite_ball` Resource Group | **$26.84 – $27.22** | Included $14.19–$14.36 for `GP_Standard_D2ds_v4` MySQL |
| `me_cae-dynamiteball-prod_dynamite_ball_westus2` | **$0.43** | Active Container Apps Environment LB Public IP |
| `me_cae-dynamiteball-prod_dynamite_ball_westus` | **< $0.01** | Historical charge only (deleted Dec 18; $0 going forward) |

> Going forward after resizing MySQL to `B_Standard_B2s`, the expected daily run rate drops from ~$7.50/day to **~$5.00–$5.50 / day** at launch traffic.

---

## 7. Cost Control & Optimization Recommendations

1. **Set Azure Budget Alerts (Immediate — Free):**
   - Azure Portal → `Dynamite_ball` → **Cost Management → Budgets** → create monthly budget alerts at **$200** (warning), **$300**, and **$400** so you receive email notifications if video playback egress spikes.
2. **Add Blob Storage Lifecycle Policy (Once > 300 GB Stored):**
   - Automatically tier recordings older than 30–60 days from **Hot → Cool** (~50% storage savings) or delete expired temp/raw files.
3. **Avoid Duplicate MP4 + HLS Storage (Optional Code Change — Cuts Blob Cost by ~50%):**
   - If the Flutter app only streams HLS (`master.m3u8`), skipping the redundant full `video.mp4` upload (or deleting it after HLS generation) halves Blob Storage growth.
4. **Azure Reservations / Savings Plan (Once Traffic Stabilizes):**
   - A 1-year Reserved Instance on `vm-video-prod` (`Standard_D2s_v5`) and MySQL (`B_Standard_B2s`) saves **~30–40%** (~ $35–$40/mo) on fixed compute.
5. **Further Low-Budget Options (If Needed Later):**
   - Downgrade `datadisk-video-temp-prod` from `Premium_LRS` to `StandardSSD_LRS` (**-$10 / mo**).
   - Downgrade `vm-video-prod` from `Standard_D2s_v5` to `Standard_B2ms` (**-$15 / mo**).
   - Switch `stdynamiteballprodw816m` from `ZRS` to `LRS` (**-20%** on Blob Storage).
