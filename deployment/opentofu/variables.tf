# =============================================================================
# variables.tf - Variabili per il provisioning della VM
# =============================================================================
#
# Le variabili sono divise in tre categorie:
# 1. Secret (senza default) - iniettati da Jenkins via TF_VAR_*
# 2. Infrastruttura Proxmox - specifici del cluster, raramente cambiano
# 3. Configurazione VM - cambiano per ambiente (staging/prod via .tfvars)
#
# Per personalizzare: copiare environments/staging.tfvars e adattare i valori.
# =============================================================================


# =============================================================================
# 1. SECRET - Iniettati da Jenkins, MAI committati
# =============================================================================
# Questi valori arrivano dalle Jenkins Credentials come variabili d'ambiente:
#   TF_VAR_proxmox_endpoint  <- credential "proxmox-url"
#   TF_VAR_proxmox_api_token <- credential "proxmox-api-token"

variable "proxmox_endpoint" {
  description = "URL dell'API Proxmox (es. https://proxmox.local:8006)"
  type        = string
  sensitive   = true
}

variable "proxmox_api_token" {
  description = "Token API Proxmox nel formato user@realm!tokenid=secret"
  type        = string
  sensitive   = true
}


# =============================================================================
# 2. INFRASTRUTTURA PROXMOX - Specifici del cluster
# =============================================================================
# Adattare al proprio ambiente Proxmox. Questi valori cambiano solo se
# si modifica il cluster o si aggiunge un nodo.

variable "proxmox_node" {
  description = "Nome del nodo Proxmox su cui creare la VM (visibile nella UI Proxmox)"
  type        = string
  default     = "pve"
}

# ID del template VM preparato seguendo JENKINS_SETUP.md (step 1).
# Dopo aver convertito la VM a template, annotare l'ID dalla UI Proxmox.
variable "template_id" {
  description = "ID numerico del template Proxmox da clonare"
  type        = number
  default     = 9000
}

# Bridge di rete Proxmox. Il default "vmbr0" e' il bridge standard.
# Cambiare se la rete delle VM usa un bridge diverso (es. vmbr1 per VLAN dedicata).
variable "network_bridge" {
  description = "Bridge di rete Proxmox per la VM"
  type        = string
  default     = "vmbr0"
}


# =============================================================================
# 3. CONFIGURAZIONE VM - Cambiano per ambiente (staging vs production)
# =============================================================================
# Questi valori sono definiti nei file .tfvars (environments/staging.tfvars, ecc.)
# e committati nel repository perche' non contengono dati sensibili.

variable "vm_name" {
  description = "Nome della VM in Proxmox (es. app-staging, app-prod)"
  type        = string
  default     = "app-staging"
}

# --- Risorse hardware ---
# Dimensionare in base al carico previsto per l'ambiente.
# Staging puo' avere meno risorse rispetto a production.

variable "vm_cores" {
  description = "Numero di core CPU"
  type        = number
  default     = 4
}

variable "vm_memory" {
  description = "Memoria RAM in MB"
  type        = number
  default     = 8192
}

variable "vm_disk_size" {
  description = "Dimensione disco in GB (deve essere >= al disco del template)"
  type        = number
  default     = 32
}

# Datastore Proxmox dove creare il disco della VM.
# "local-lvm" e' il default di Proxmox. Cambiare se si usa ZFS, Ceph, ecc.
variable "vm_disk_datastore" {
  description = "Datastore Proxmox per il disco della VM"
  type        = string
  default     = "local-lvm"
}

# --- Rete ---
# Cloud-init inietta questi valori al primo boot della VM.
# Usare indirizzi IP statici nella subnet della rete Proxmox.

# Formato CIDR: indirizzo IP + netmask (es. "192.168.1.201/24")
variable "vm_ip_cidr" {
  description = "Indirizzo IP statico della VM in formato CIDR (es. 192.168.1.201/24)"
  type        = string
  default     = "192.168.1.201/24"
}

variable "vm_gateway" {
  description = "Gateway di rete (tipicamente il router della subnet)"
  type        = string
  default     = "192.168.1.1"
}

variable "dns_servers" {
  description = "Lista server DNS (cloud-init li configura in /etc/resolv.conf)"
  type        = list(string)
  default     = ["8.8.8.8", "8.8.4.4"]
}

# --- Tag ---
# Tag Proxmox per organizzare le VM. Utili per filtrare nella UI.
variable "vm_tags" {
  description = "Tag Proxmox da assegnare alla VM"
  type        = list(string)
  default     = ["managed-by-opentofu", "staging"]
}
