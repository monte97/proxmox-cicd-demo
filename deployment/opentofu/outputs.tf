# =============================================================================
# outputs.tf - Output del provisioning
# =============================================================================
#
# L'output principale e' l'IP della VM, che Jenkins passa a Semaphore per
# il deploy Ansible. Il flusso e':
#
#   OpenTofu apply -> output vm_ip -> Jenkins -> Semaphore CLI args -> Ansible
#
# Jenkins legge l'IP con: tofu output -raw vm_ip
# =============================================================================

# IP della VM provisionata, estratto dalla configurazione cloud-init.
# Nota: si usa la configurazione cloud-init (source of truth) piuttosto che
# l'IP riportato dal guest agent, che potrebbe non essere ancora disponibile.
output "vm_ip" {
  description = "Indirizzo IP della VM (senza netmask, utilizzabile per SSH e deploy)"
  value       = split("/", proxmox_virtual_environment_vm.app_vm.initialization[0].ip_config[0].ipv4[0].address)[0]
}

output "vm_id" {
  description = "ID numerico della VM in Proxmox"
  value       = proxmox_virtual_environment_vm.app_vm.vm_id
}

output "vm_name" {
  description = "Nome della VM in Proxmox"
  value       = proxmox_virtual_environment_vm.app_vm.name
}
