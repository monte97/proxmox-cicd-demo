# =============================================================================
# main.tf - Provisioning VM su Proxmox via clone da template
# =============================================================================
#
# Questo file definisce:
# - Il backend PostgreSQL per lo state (condiviso tra ambienti via workspace)
# - Il provider bpg/proxmoxve per interagire con l'API di Proxmox
# - La risorsa VM che clona un template e inietta configurazione via cloud-init
#
# I secret (proxmox_endpoint, proxmox_api_token, conn. string PG) NON sono
# in questo file: vengono iniettati da Jenkins come variabili d'ambiente.
# Vedi JENKINS_SETUP.md per i dettagli.
# =============================================================================

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmoxve"
      version = ">= 0.60.0"
    }
  }

  # --- Backend PostgreSQL per lo state ---
  # La connection string viene passata via variabile d'ambiente:
  #   export PG_CONN_STR="postgres://tofu:password@localhost:5433/tofu_state?sslmode=disable"
  #
  # I workspace OpenTofu (staging, production) separano lo state per ambiente.
  # Jenkins esegue `tofu workspace select staging` prima di plan/apply.
  backend "pg" {}
}

# --- Provider Proxmox (bpg/proxmoxve) ---
# Endpoint e token sono iniettati da Jenkins come:
#   TF_VAR_proxmox_endpoint  (credential: proxmox-url)
#   TF_VAR_proxmox_api_token (credential: proxmox-api-token)
provider "proxmox" {
  endpoint  = var.proxmox_endpoint
  api_token = var.proxmox_api_token

  # Il certificato Proxmox e' tipicamente self-signed.
  # In produzione, valutare l'uso di un certificato valido.
  insecure = true
}

# =============================================================================
# Risorsa VM - Clone da template con cloud-init
# =============================================================================
#
# La VM viene creata clonando un template Proxmox pre-configurato (vedi
# JENKINS_SETUP.md, step 1). Cloud-init inietta IP statico, gateway e DNS.
#
# Il template deve avere:
# - Ubuntu Server 24.04, cloud-init, qemu-guest-agent
# - Chiave SSH root pre-installata
# - machine-id pulito per la clonazione
# =============================================================================

resource "proxmox_virtual_environment_vm" "app_vm" {
  name      = var.vm_name
  node_name = var.proxmox_node

  # --- Clone da template ---
  clone {
    vm_id = var.template_id
    full  = true
  }

  # --- Risorse hardware ---
  # Adattare in base ai requisiti dell'applicazione.
  # Per uno stack multi-servizio consigliati almeno 4 core / 8 GB.
  cpu {
    cores = var.vm_cores
    type  = "host"
  }

  memory {
    dedicated = var.vm_memory
  }

  # --- Disco ---
  # Ridimensiona il disco del template. La dimensione deve essere >= a quella del template.
  disk {
    interface    = "scsi0"
    size         = var.vm_disk_size
    datastore_id = var.vm_disk_datastore
  }

  # --- Rete ---
  network_device {
    bridge = var.network_bridge
    model  = "virtio"
  }

  # --- Cloud-init ---
  # Inietta configurazione di rete statica nella VM al primo boot.
  # Questo evita di dover configurare IP manualmente dopo il clone.
  initialization {
    ip_config {
      ipv4 {
        address = var.vm_ip_cidr
        gateway = var.vm_gateway
      }
    }

    dns {
      servers = var.dns_servers
    }
  }

  # Aspetta che il qemu-guest-agent sia attivo prima di considerare
  # la VM come "created". Necessario per leggere l'IP dalla risorsa.
  agent {
    enabled = true
  }

  # Avvia la VM automaticamente dopo il clone
  started = true

  # Timeout per operazioni di clone (i template grandi possono richiedere tempo)
  timeouts {
    create = "10m"
  }

  tags = var.vm_tags
}
