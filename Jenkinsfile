// =============================================================================
// Jenkinsfile - Pipeline CI/CD: Provisioning + Deploy + Verifica
// =============================================================================
//
// Questa pipeline orchestra tre fasi:
//   1. Infrastructure: OpenTofu crea/aggiorna la VM su Proxmox
//   2. Deploy: Semaphore lancia il playbook Ansible sulla VM
//   3. Verify: health check HTTP per confermare che lo stack sia attivo
//
// Prerequisiti Jenkins:
//   - Credenziali configurate (vedi deployment/cicd/JENKINS_SETUP.md):
//       * proxmox-url         -> URL API Proxmox (es. https://proxmox.local:8006)
//       * proxmox-api-token   -> Token API Proxmox (user@realm!tokenid=secret)
//       * pg-conn-str         -> Connection string PostgreSQL per il backend state
//       * semaphore-api-token -> Token API Semaphore per triggerare i deploy
//   - OpenTofu installato sul nodo Jenkins (o nel container agent)
//   - curl disponibile per le chiamate API e l'health check
//
// Personalizzazione:
//   - Adattare SEMAPHORE_URL e SEMAPHORE_TEMPLATE_ID al proprio setup
//   - Modificare ENVIRONMENT e TFVARS_FILE per ambienti diversi (staging/prod)
//   - Regolare HEALTH_CHECK_RETRIES e HEALTH_CHECK_DELAY in base ai tempi di boot
// =============================================================================

pipeline {
    agent any

    // -------------------------------------------------------------------------
    // Variabili d'ambiente
    // -------------------------------------------------------------------------
    // I secret vengono iniettati tramite Jenkins Credentials (credentials()).
    // Le variabili TF_VAR_* sono lette automaticamente da OpenTofu come
    // valori per le corrispondenti variabili Terraform.
    environment {
        // --- Secret da Jenkins Credentials ---
        // OpenTofu legge TF_VAR_proxmox_endpoint e TF_VAR_proxmox_api_token
        // automaticamente per popolare le variabili del provider Proxmox.
        TF_VAR_proxmox_endpoint  = credentials('proxmox-url')
        TF_VAR_proxmox_api_token = credentials('proxmox-api-token')

        // Connection string per il backend PostgreSQL di OpenTofu.
        // Passata come variabile d'ambiente PG_CONN_STR (convenzione del backend pg).
        PG_CONN_STR = credentials('pg-conn-str')

        // Token API per Semaphore (usato nello stage Deploy)
        SEMAPHORE_TOKEN = credentials('semaphore-api-token')

        // --- Configurazione (adattare al proprio ambiente) ---
        // URL dell'istanza Semaphore
        SEMAPHORE_URL         = 'http://semaphore.local:3000'
        // ID del template Semaphore che esegue il playbook di deploy
        SEMAPHORE_TEMPLATE_ID = '1'
        // Ambiente OpenTofu (deve corrispondere a un file .tfvars in environments/)
        ENVIRONMENT           = 'staging'
        TFVARS_FILE           = "environments/${ENVIRONMENT}.tfvars"

        // --- Health check ---
        HEALTH_CHECK_RETRIES = '12'
        HEALTH_CHECK_DELAY   = '5'
    }

    stages {

        // =====================================================================
        // Stage 1: Infrastructure - Provisioning VM con OpenTofu
        // =====================================================================
        // Esegue init, plan, apply nella directory OpenTofu.
        // Al termine estrae l'IP della VM creata per passarlo agli stage successivi.
        stage('Infrastructure') {
            steps {
                dir('deployment/opentofu') {
                    // Inizializza il backend PostgreSQL e scarica i provider
                    sh 'tofu init -input=false'

                    // Mostra le modifiche che verranno applicate.
                    // -var-file carica i valori specifici dell'ambiente (dimensioni VM, IP, ecc.)
                    // I secret (proxmox_endpoint, proxmox_api_token) arrivano da TF_VAR_*.
                    sh "tofu plan -input=false -var-file=${TFVARS_FILE} -out=tfplan"

                    // Applica il piano approvato (non interattivo).
                    // Questo crea o aggiorna la VM su Proxmox.
                    sh 'tofu apply -input=false tfplan'
                }

                // Estrai l'IP della VM appena provisionata.
                // Lo script lo salva come variabile d'ambiente per gli stage successivi.
                script {
                    env.VM_IP = sh(
                        script: 'cd deployment/opentofu && tofu output -raw vm_ip',
                        returnStdout: true
                    ).trim()
                    echo "VM provisioned at IP: ${env.VM_IP}"
                }
            }
        }

        // =====================================================================
        // Stage 2: Deploy - Lancia il playbook Ansible tramite Semaphore
        // =====================================================================
        // Chiama lo script semaphore-deploy.sh che:
        //   1. Triggera un task template in Semaphore passando VM_IP come extra var
        //   2. Attende il completamento del task (polling)
        //   3. Esce con codice di errore se il deploy fallisce
        stage('Deploy') {
            steps {
                sh '''
                    # Rendi eseguibile lo script (in caso il permesso si sia perso)
                    chmod +x deployment/cicd/semaphore-deploy.sh

                    # Esegui il deploy via Semaphore API.
                    # Le variabili d'ambiente necessarie (SEMAPHORE_URL, SEMAPHORE_TOKEN,
                    # SEMAPHORE_TEMPLATE_ID, VM_IP) sono gia' definite nell'environment block.
                    deployment/cicd/semaphore-deploy.sh
                '''
            }
        }

        // =====================================================================
        // Stage 3: Verify - Health check HTTP
        // =====================================================================
        // Verifica che l'applicazione risponda sulla VM appena deployata.
        // Ritenta piu' volte per gestire il tempo di avvio dei container.
        stage('Verify') {
            steps {
                script {
                    def retries = env.HEALTH_CHECK_RETRIES.toInteger()
                    def delay = env.HEALTH_CHECK_DELAY.toInteger()

                    // Ritenta l'health check fino a N volte con pausa tra i tentativi.
                    // curl -f fallisce (exit != 0) se il server risponde con errore HTTP.
                    for (int i = 1; i <= retries; i++) {
                        def status = sh(
                            script: "curl -sf -o /dev/null -w '%{http_code}' http://${env.VM_IP}/ || true",
                            returnStdout: true
                        ).trim()

                        if (status == '200') {
                            echo "Health check passed (HTTP 200) on attempt ${i}/${retries}"
                            return
                        }

                        echo "Health check attempt ${i}/${retries} - got HTTP ${status}, retrying in ${delay}s..."
                        sleep(delay)
                    }

                    // Se arriviamo qui, tutti i tentativi sono falliti
                    error("Health check failed after ${retries} attempts against http://${env.VM_IP}/")
                }
            }
        }
    }

    // -------------------------------------------------------------------------
    // Post-actions
    // -------------------------------------------------------------------------
    post {
        success {
            echo "Pipeline completed successfully. Application is live at http://${env.VM_IP}/"
        }
        failure {
            echo 'Pipeline failed. Check the stage logs above for details.'
        }
    }
}
