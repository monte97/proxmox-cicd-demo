# Demo: Pipeline CI/CD per VM Proxmox

Questo repository accompagna l'articolo **"Pipeline CI/CD per VM Proxmox: Jenkins, OpenTofu e Semaphore"** e contiene una demo illustrativa della pipeline descritta.

> **Nota:** il codice e' pensato come riferimento didattico. Non e' un progetto funzionante end-to-end: le immagini Docker sono placeholder (`nginx:latest`) e i valori di configurazione sono generici. L'obiettivo e' mostrare la struttura e le interazioni tra i tre strumenti.

---

## Architettura

```
Jenkins (orchestrazione)
 |
 |  1. Infrastructure
 |     OpenTofu -> provisioning VM su Proxmox (clone da template + cloud-init)
 |
 |  2. Deploy
 |     Semaphore API -> trigger playbook Ansible sulla VM
 |        └── Ansible -> Docker Compose (app + db + gateway)
 |
 |  3. Verify
 |     curl -> health check HTTP sulla VM
```

Il flusso completo:

1. **Jenkins** rileva una nuova build (o viene triggerato manualmente)
2. **OpenTofu** crea o aggiorna la VM su Proxmox, restituisce l'IP
3. **Jenkins** chiama l'API di **Semaphore** passando l'IP della VM
4. **Semaphore** esegue il playbook **Ansible** che deploya lo stack Docker Compose
5. **Jenkins** verifica che l'applicazione risponda con un health check HTTP

---

## Struttura del repository

```
.
├── Jenkinsfile                                  # Pipeline Jenkins (orchestrazione)
├── Makefile                                     # Comandi rapidi (plan, apply, deploy, verify)
├── docker-compose.yml                           # Stack locale per test senza Ansible
│
└── deployment/
    ├── opentofu/
    │   ├── main.tf                              # Provider Proxmox + risorsa VM
    │   ├── variables.tf                         # Variabili (secret, infra, VM)
    │   ├── outputs.tf                           # Output: IP della VM
    │   └── environments/
    │       └── staging.tfvars                   # Valori per l'ambiente staging
    │
    ├── ansible/
    │   ├── deploy.yml                           # Playbook: deploy stack Docker Compose
    │   ├── group_vars/
    │   │   └── all.yml                          # Variabili di default (immagini, porte, DB)
    │   └── templates/
    │       └── docker-compose.yml.j2            # Template Jinja2 per docker-compose
    │
    └── cicd/
        └── semaphore-deploy.sh                  # Script: trigger deploy via Semaphore API
```

---

## Mappa dei file

### `Jenkinsfile` — Orchestrazione della pipeline

**Sezione dell'articolo:** *"L'architettura: tre strumenti, tre responsabilita'"*

Pipeline declarativa Jenkins con tre stage:
- **Infrastructure** — esegue `tofu init`, `plan`, `apply` ed estrae l'IP della VM
- **Deploy** — chiama `semaphore-deploy.sh` per triggerare il playbook Ansible
- **Verify** — health check HTTP con retry

I secret (endpoint Proxmox, token API, connection string PostgreSQL, token Semaphore) sono iniettati tramite Jenkins Credentials.

---

### `deployment/opentofu/*` — Provisioning della VM

**Sezione dell'articolo:** *"Il template VM come investimento"*

| File | Descrizione |
|------|-------------|
| `main.tf` | Provider `bpg/proxmoxve`, backend PostgreSQL per lo state, risorsa VM (clone da template + cloud-init) |
| `variables.tf` | Variabili divise in: secret (senza default), infrastruttura Proxmox, configurazione VM |
| `outputs.tf` | Output `vm_ip` usato da Jenkins per passare l'IP a Semaphore |
| `environments/staging.tfvars` | Valori specifici per l'ambiente staging (nome VM, risorse, IP) |

---

### `deployment/ansible/*` — Deploy dello stack applicativo

**Sezione dell'articolo:** *"Tre modalita' di deploy"* (versione semplificata)

| File | Descrizione |
|------|-------------|
| `deploy.yml` | Playbook che crea la directory, genera `docker-compose.yml` e `.env`, esegue pull e up |
| `group_vars/all.yml` | Variabili di default: immagini container, porte, credenziali DB (placeholder) |
| `templates/docker-compose.yml.j2` | Template Jinja2 con 3 servizi: app, db (postgres:17), gateway (nginx) |

---

### `deployment/cicd/semaphore-deploy.sh` — Integrazione Semaphore

**Sezione dell'articolo:** integrazione tra Jenkins e Semaphore

Script bash che:
1. Valida le variabili d'ambiente richieste
2. Triggera un task Semaphore via API REST (`POST /api/project/{id}/tasks`)
3. Fa polling sullo stato del task fino a completamento o timeout

---

### `Makefile` — Comandi rapidi

Wrapper per operazioni comuni, utile per sviluppo locale:
- `make infra-plan` / `make infra-apply` — OpenTofu plan/apply
- `make deploy-local` — Deploy diretto con Ansible (senza Semaphore)
- `make verify` — Health check HTTP

---

### `docker-compose.yml` — Test locale

Stack Docker Compose per verificare la configurazione localmente, senza passare da Ansible. Stessi 3 servizi del template Jinja2 ma con valori di default hardcoded. Le credenziali del database vengono lette da un file `.env`.

```bash
# Creare il file .env con le credenziali
cat > .env <<EOF
POSTGRES_USER=app
POSTGRES_PASSWORD=una_password_sicura
POSTGRES_DB=appdb
EOF

# Avviare lo stack
docker compose up -d

# Verificare che il gateway risponda
curl http://localhost/
```

---

## Come adattare al proprio progetto

### 1. Sostituire l'immagine applicativa

Nel file `deployment/ansible/group_vars/all.yml`, cambiare `app_image` con l'immagine della propria applicazione:

```yaml
app_image: "registry.example.com/myapp:latest"
```

Nel `docker-compose.yml` locale, modificare il servizio `app` di conseguenza.

### 2. Configurare le variabili Proxmox

Creare un nuovo file `.tfvars` copiando `environments/staging.tfvars` e adattando:
- `vm_name`, `vm_ip_cidr`, `vm_gateway` — identificazione e rete della VM
- `vm_cores`, `vm_memory`, `vm_disk_size` — risorse hardware
- `template_id` — ID del template VM nel proprio cluster Proxmox

### 3. Configurare le credenziali Jenkins

Creare le seguenti credenziali in Jenkins (tipo "Secret text"):
- `proxmox-url` — URL dell'API Proxmox (es. `https://proxmox.local:8006`)
- `proxmox-api-token` — Token API nel formato `user@realm!tokenid=secret`
- `pg-conn-str` — Connection string PostgreSQL per il backend state di OpenTofu
- `semaphore-api-token` — Token API di Semaphore

### 4. Configurare Semaphore

- Creare un progetto con il repository e il playbook `deployment/ansible/deploy.yml`
- Creare un template che esegua il playbook
- Annotare il `SEMAPHORE_TEMPLATE_ID` e aggiornare il Jenkinsfile
- Configurare le credenziali del database come Environment Variables in Semaphore

---

## Gestione dei secret

Nessun secret e' presente nel repository. Le credenziali sono gestite esclusivamente tramite:

| Secret | Dove viene configurato | Usato da |
|--------|----------------------|----------|
| URL API Proxmox | Jenkins Credentials (`proxmox-url`) | OpenTofu (via `TF_VAR_proxmox_endpoint`) |
| Token API Proxmox | Jenkins Credentials (`proxmox-api-token`) | OpenTofu (via `TF_VAR_proxmox_api_token`) |
| Connection string PostgreSQL | Jenkins Credentials (`pg-conn-str`) | OpenTofu backend (via `PG_CONN_STR`) |
| Token API Semaphore | Jenkins Credentials (`semaphore-api-token`) | Script `semaphore-deploy.sh` |
| Password database | Semaphore Environment | Ansible (via extra vars o Semaphore Credentials) |

I valori presenti in `group_vars/all.yml` (es. `postgres_password: "CHANGE_ME_in_semaphore"`) sono placeholder espliciti, pensati per essere sempre sovrascritti da Semaphore al momento del deploy.
