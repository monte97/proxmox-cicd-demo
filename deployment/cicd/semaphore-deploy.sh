#!/usr/bin/env bash
# =============================================================================
# semaphore-deploy.sh - Triggera un deploy Ansible via Semaphore API
# =============================================================================
#
# Questo script:
#   1. Lancia un task (job) Semaphore basato su un template ID
#   2. Passa l'IP della VM come extra variable (-e) per l'inventario Ansible
#   3. Fa polling sullo stato del task fino a completamento
#   4. Esce con codice 0 (successo) o 1 (errore)
#
# Variabili d'ambiente richieste:
#   SEMAPHORE_URL         - URL base di Semaphore (es. http://semaphore.local:3000)
#   SEMAPHORE_TOKEN       - Token API per l'autenticazione
#   SEMAPHORE_TEMPLATE_ID - ID del template da eseguire
#   VM_IP                 - IP della VM target (output di OpenTofu)
#
# Variabili opzionali:
#   SEMAPHORE_PROJECT_ID  - ID del progetto Semaphore (default: 1)
#   POLL_INTERVAL         - Secondi tra un poll e l'altro (default: 10)
#   POLL_TIMEOUT          - Timeout massimo in secondi (default: 600)
#
# Uso:
#   export SEMAPHORE_URL=http://semaphore.local:3000
#   export SEMAPHORE_TOKEN=your-api-token
#   export SEMAPHORE_TEMPLATE_ID=1
#   export VM_IP=192.168.1.201
#   ./semaphore-deploy.sh
#
# =============================================================================

set -euo pipefail

# -------------------------------------------------------------------------
# Validazione variabili d'ambiente
# -------------------------------------------------------------------------
# Verifica che tutte le variabili obbligatorie siano definite.
# In caso contrario lo script termina con un messaggio esplicativo.
for var in SEMAPHORE_URL SEMAPHORE_TOKEN SEMAPHORE_TEMPLATE_ID VM_IP; do
    if [ -z "${!var:-}" ]; then
        echo "ERROR: Environment variable ${var} is not set." >&2
        exit 1
    fi
done

# -------------------------------------------------------------------------
# Configurazione
# -------------------------------------------------------------------------
PROJECT_ID="${SEMAPHORE_PROJECT_ID:-1}"
POLL_INTERVAL="${POLL_INTERVAL:-10}"
POLL_TIMEOUT="${POLL_TIMEOUT:-600}"

API_BASE="${SEMAPHORE_URL}/api"

# -------------------------------------------------------------------------
# Funzione: chiamata API con autenticazione
# -------------------------------------------------------------------------
# Wrappa curl con gli header comuni (Authorization, Content-Type).
# Accetta metodo HTTP, path relativo e body opzionale.
api_call() {
    local method="$1"
    local path="$2"
    local body="${3:-}"

    local args=(
        -s -f
        -X "${method}"
        -H "Authorization: Bearer ${SEMAPHORE_TOKEN}"
        -H "Content-Type: application/json"
    )

    if [ -n "${body}" ]; then
        args+=(-d "${body}")
    fi

    curl "${args[@]}" "${API_BASE}${path}"
}

# =========================================================================
# Step 1: Triggera il task Semaphore
# =========================================================================
# POST /api/project/{id}/tasks
#
# Il payload specifica:
#   - template_id: quale template (playbook + inventario) eseguire
#   - cli_extra_args: passa l'IP della VM come extra variable Ansible (-e)
#     Semaphore le aggiungerà al comando ansible-playbook
#
# La risposta contiene l'ID del task creato, che usiamo per il polling.
echo "Triggering Semaphore task (template ${SEMAPHORE_TEMPLATE_ID}) for VM at ${VM_IP}..."

TASK_PAYLOAD=$(cat <<EOF
{
    "template_id": ${SEMAPHORE_TEMPLATE_ID},
    "cli_extra_args": "-e target_host=${VM_IP}"
}
EOF
)

TASK_RESPONSE=$(api_call POST "/project/${PROJECT_ID}/tasks" "${TASK_PAYLOAD}")

# Estrai l'ID del task dalla risposta JSON.
# Usa un parsing minimale compatibile POSIX (senza dipendenza da jq).
TASK_ID=$(echo "${TASK_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)

if [ -z "${TASK_ID}" ]; then
    echo "ERROR: Failed to parse task ID from Semaphore response." >&2
    echo "Response was: ${TASK_RESPONSE}" >&2
    exit 1
fi

echo "Task created with ID: ${TASK_ID}"

# =========================================================================
# Step 2: Polling dello stato del task
# =========================================================================
# GET /api/project/{id}/tasks/{task_id}
#
# Lo stato del task puo' essere:
#   - "waiting"  -> in coda
#   - "running"  -> in esecuzione
#   - "success"  -> completato con successo
#   - "error"    -> fallito
#   - "stopped"  -> interrotto manualmente
#
# Il loop continua fino a quando lo stato non e' terminale (success/error/stopped)
# o fino al timeout.

ELAPSED=0

echo "Polling task status (interval: ${POLL_INTERVAL}s, timeout: ${POLL_TIMEOUT}s)..."

while [ "${ELAPSED}" -lt "${POLL_TIMEOUT}" ]; do
    sleep "${POLL_INTERVAL}"
    ELAPSED=$((ELAPSED + POLL_INTERVAL))

    # Recupera lo stato corrente del task
    STATUS_RESPONSE=$(api_call GET "/project/${PROJECT_ID}/tasks/${TASK_ID}")
    TASK_STATUS=$(echo "${STATUS_RESPONSE}" | python3 -c "import sys,json; print(json.load(sys.stdin)['status'])" 2>/dev/null)

    echo "  [${ELAPSED}s] Task status: ${TASK_STATUS}"

    case "${TASK_STATUS}" in
        success)
            echo "Deploy completed successfully."
            exit 0
            ;;
        error)
            echo "ERROR: Semaphore task failed." >&2
            # Stampa l'output del task per facilitare il debug
            TASK_OUTPUT=$(api_call GET "/project/${PROJECT_ID}/tasks/${TASK_ID}/output" 2>/dev/null || true)
            if [ -n "${TASK_OUTPUT}" ]; then
                echo "Task output:" >&2
                echo "${TASK_OUTPUT}" >&2
            fi
            exit 1
            ;;
        stopped)
            echo "ERROR: Semaphore task was stopped manually." >&2
            exit 1
            ;;
        waiting|running)
            # Task ancora in corso, continua il polling
            ;;
        *)
            echo "WARNING: Unknown task status '${TASK_STATUS}', continuing to poll..." >&2
            ;;
    esac
done

# -------------------------------------------------------------------------
# Timeout raggiunto
# -------------------------------------------------------------------------
echo "ERROR: Timeout (${POLL_TIMEOUT}s) reached while waiting for task ${TASK_ID}." >&2
echo "The task may still be running in Semaphore. Check the Semaphore UI." >&2
exit 1
