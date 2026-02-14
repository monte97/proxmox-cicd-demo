# =============================================================================
# staging.tfvars - Valori per l'ambiente di staging
# =============================================================================
#
# Uso:
#   tofu plan  -var-file=environments/staging.tfvars
#   tofu apply -var-file=environments/staging.tfvars
#
# Questo file e' committato nel repository perche' contiene solo valori
# non sensibili. I secret (endpoint Proxmox, token API) sono iniettati
# da Jenkins come variabili d'ambiente TF_VAR_*.
#
# Per creare un ambiente production, copiare questo file in production.tfvars
# e adattare IP, risorse e nome VM.
# =============================================================================

# --- Infrastruttura Proxmox ---
# Adattare al proprio cluster (nome nodo, ID template, bridge di rete)
proxmox_node   = "pve"
template_id    = 9000
network_bridge = "vmbr0"

# --- Nome VM ---
vm_name = "myapp-staging"

# --- Risorse ---
# Staging: risorse ridotte rispetto a production
vm_cores          = 4
vm_memory         = 8192
vm_disk_size      = 32
vm_disk_datastore = "local-lvm"

# --- Rete ---
# Adattare alla propria subnet. L'IP deve essere libero e raggiungibile
# da Jenkins (per il provisioning) e da Semaphore (per il deploy Ansible).
vm_ip_cidr = "192.168.1.201/24"
vm_gateway = "192.168.1.1"
dns_servers = ["8.8.8.8", "8.8.4.4"]

# --- Tag ---
vm_tags = ["managed-by-opentofu", "staging"]
