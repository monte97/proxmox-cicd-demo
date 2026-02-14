# =============================================================================
# Makefile - Comandi rapidi per infrastruttura e deploy
# =============================================================================
#
# Questo Makefile fornisce target di comodo per operazioni comuni:
#   - Provisioning infrastruttura con OpenTofu
#   - Deploy locale con Ansible
#   - Health check dell'applicazione
#
# Uso:
#   make              # Mostra l'help
#   make infra-plan   # Anteprima modifiche infrastruttura
#   make infra-apply  # Applica le modifiche
#   make deploy-local # Deploy diretto via Ansible (senza Semaphore)
#   make verify       # Controlla che l'applicazione risponda
#
# Personalizzazione:
#   - ENVIRONMENT: ambiente target (default: staging). Determina il file .tfvars.
#   - VM_IP: IP della VM target per deploy e verify (default: 192.168.1.201).
#   - ANSIBLE_USER: utente SSH per il deploy (default: root).
# =============================================================================

# --- Variabili configurabili ---
# Sovrascrivibili da riga di comando: make infra-plan ENVIRONMENT=production
ENVIRONMENT  ?= staging
VM_IP        ?= 192.168.1.201
ANSIBLE_USER ?= root

# --- Percorsi ---
TOFU_DIR     := deployment/opentofu
ANSIBLE_DIR  := deployment/ansible
TFVARS_FILE  := $(TOFU_DIR)/environments/$(ENVIRONMENT).tfvars

# =============================================================================
# Target di default: mostra l'help
# =============================================================================
# .DEFAULT_GOAL assicura che `make` senza argomenti mostri l'elenco dei target
# disponibili invece di eseguire il primo target.
.DEFAULT_GOAL := help

.PHONY: help infra-plan infra-apply deploy-local verify

help: ## Mostra questo messaggio di aiuto
	@echo "Target disponibili:"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | \
		awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}'
	@echo ""
	@echo "Variabili (sovrascrivibili):"
	@echo "  ENVIRONMENT  = $(ENVIRONMENT)"
	@echo "  VM_IP        = $(VM_IP)"
	@echo "  ANSIBLE_USER = $(ANSIBLE_USER)"

# =============================================================================
# Infrastruttura: OpenTofu plan
# =============================================================================
# Esegue tofu init + plan per mostrare le modifiche previste senza applicarle.
# Utile per review prima di un apply.
#
# I secret (TF_VAR_proxmox_endpoint, TF_VAR_proxmox_api_token, PG_CONN_STR)
# devono essere esportati come variabili d'ambiente prima di eseguire questo target.
# Esempio:
#   export TF_VAR_proxmox_endpoint=https://proxmox.local:8006
#   export TF_VAR_proxmox_api_token=user@pve!token=secret
#   export PG_CONN_STR="postgres://tofu:password@localhost:5433/tofu_state?sslmode=disable"
#   make infra-plan
infra-plan: ## Anteprima modifiche infrastruttura (tofu plan)
	cd $(TOFU_DIR) && tofu init -input=false
	cd $(TOFU_DIR) && tofu plan -input=false -var-file=environments/$(ENVIRONMENT).tfvars

# =============================================================================
# Infrastruttura: OpenTofu apply
# =============================================================================
# Applica le modifiche infrastrutturali. Richiede conferma interattiva
# (rimuovere -auto-approve se si vuole la conferma manuale).
#
# Stessi prerequisiti di infra-plan per le variabili d'ambiente.
infra-apply: ## Applica modifiche infrastruttura (tofu apply)
	cd $(TOFU_DIR) && tofu init -input=false
	cd $(TOFU_DIR) && tofu apply -input=false -auto-approve -var-file=environments/$(ENVIRONMENT).tfvars

# =============================================================================
# Deploy locale: Ansible diretto (senza Semaphore)
# =============================================================================
# Esegue il playbook Ansible direttamente dalla macchina locale.
# Utile per sviluppo/debug senza passare da Semaphore.
#
# Requisiti:
#   - ansible-playbook installato localmente
#   - Accesso SSH alla VM target (chiave configurata)
#   - Le variabili in group_vars/all.yml sono usate come default
#
# Esempio con variabili custom:
#   make deploy-local VM_IP=192.168.1.202 ANSIBLE_USER=deploy
deploy-local: ## Deploy diretto via Ansible (senza Semaphore)
	ansible-playbook $(ANSIBLE_DIR)/deploy.yml \
		-i "$(VM_IP)," \
		-u $(ANSIBLE_USER) \
		-e "target_host=$(VM_IP)"

# =============================================================================
# Verifica: health check HTTP
# =============================================================================
# Controlla che l'applicazione risponda con HTTP 200 sulla porta 80.
# Utile dopo un deploy per verificare che lo stack sia attivo.
verify: ## Health check HTTP sulla VM
	@echo "Checking http://$(VM_IP)/ ..."
	@curl -sf -o /dev/null -w "HTTP %{http_code}\n" "http://$(VM_IP)/" && \
		echo "Health check PASSED" || \
		(echo "Health check FAILED" && exit 1)
