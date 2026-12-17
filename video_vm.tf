# -----------------------------------------------------------------------------
# Video Streaming Backend VM (FastAPI + FFmpeg + Nginx + Dedicated SSD Disk)
# -----------------------------------------------------------------------------
resource "azurerm_public_ip" "video_vm" {
  name                = "pip-video-${var.environment}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.common_tags
}

resource "azurerm_network_interface" "video_vm" {
  name                = "nic-video-${var.environment}"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name
  tags                = local.common_tags

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.video_vm.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.video_vm.id
  }
}

resource "azurerm_linux_virtual_machine" "video" {
  name                            = "vm-video-${var.environment}"
  resource_group_name             = azurerm_resource_group.main.name
  location                        = azurerm_resource_group.main.location
  size                            = var.video_vm_size
  admin_username                  = var.video_vm_admin_username
  disable_password_authentication = true
  network_interface_ids           = [azurerm_network_interface.video_vm.id]

  admin_ssh_key {
    username   = var.video_vm_admin_username
    public_key = var.video_vm_ssh_public_key
  }

  os_disk {
    name                 = "osdisk-video-${var.environment}"
    caching              = "ReadWrite"
    storage_account_type = "Premium_LRS"
    disk_size_gb         = 64
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "ubuntu-24_04-lts"
    sku       = "server"
    version   = "latest"
  }

  identity {
    type = "SystemAssigned"
  }

  custom_data = base64encode(templatefile("${path.module}/templates/video-vm-cloud-init.yaml.tftpl", {
    admin_username = var.video_vm_admin_username
  }))

  tags = local.common_tags
}

# Dedicated Premium SSD data disk mounted at /mnt/video-temp for .ts segments & FFmpeg intermediates
resource "azurerm_managed_disk" "video_temp" {
  name                 = "datadisk-video-temp-${var.environment}"
  location             = azurerm_resource_group.main.location
  resource_group_name  = azurerm_resource_group.main.name
  storage_account_type = "Premium_LRS"
  create_option        = "Empty"
  disk_size_gb         = var.video_vm_data_disk_size_gb
  tags                 = local.common_tags
}

resource "azurerm_virtual_machine_data_disk_attachment" "video_temp" {
  managed_disk_id    = azurerm_managed_disk.video_temp.id
  virtual_machine_id = azurerm_linux_virtual_machine.video.id
  lun                = 0
  caching            = "ReadWrite"
}
