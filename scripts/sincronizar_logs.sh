#!/bin/bash
# sincronizar_logs.sh
# Copia os logs do OPNsense para o Debian e roda a correlação
# Roda em loop contínuo a cada 5 minutos

OPNSENSE="root@172.16.0.1"
SSH_KEY="/home/aparecido/.ssh/id_ed25519"
SSH_OPTS="-i $SSH_KEY -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o PasswordAuthentication=no"
PROJETO="/home/aparecido/firewall-ia-new"
DATA_DIR="$PROJETO/data/raw"
LOG="$PROJETO/reports/sync.log"

mkdir -p "$DATA_DIR/suricata" "$DATA_DIR/pf"

log() { echo "$(date '+%Y-%m-%dT%H:%M:%S') $*" | tee -a "$LOG"; }

sincronizar() {
    log "Iniciando sincronização..."

    # 1. Copiar eve.json atual do Suricata
    scp $SSH_OPTS "${OPNSENSE}:/var/log/suricata/eve.json" \
        "$DATA_DIR/suricata/eve_atual.json" 2>/dev/null && \
        log "eve.json copiado ($(wc -l < $DATA_DIR/suricata/eve_atual.json) linhas)"

    # 2. Copiar filterlog do dia atual
    DATA_HOJE=$(date +%Y%m%d)
    scp $SSH_OPTS "${OPNSENSE}:/var/log/filter/filter_${DATA_HOJE}.log" \
        "$DATA_DIR/pf/filter_${DATA_HOJE}.log" 2>/dev/null && \
        log "filter_${DATA_HOJE}.log copiado ($(wc -l < $DATA_DIR/pf/filter_${DATA_HOJE}.log) linhas)"

    # 3. Copiar filterlog de ontem também (para janela de 48h)
    DATA_ONTEM=$(date -d yesterday +%Y%m%d 2>/dev/null || date -v-1d +%Y%m%d)
    scp $SSH_OPTS "${OPNSENSE}:/var/log/filter/filter_${DATA_ONTEM}.log" \
        "$DATA_DIR/pf/filter_${DATA_ONTEM}.log" 2>/dev/null && \
        log "filter_${DATA_ONTEM}.log copiado"

    # 4. Atualizar EVE_FILE simbólico para o atual
    ln -sf "$DATA_DIR/suricata/eve_atual.json" \
           "$DATA_DIR/suricata/eve_live.json" 2>/dev/null

    log "Sincronização concluída"
}

log "Watchdog de sincronização iniciado"
while true; do
    sincronizar
    sleep 300  # a cada 5 minutos
done
