#!/bin/bash
# sync_once.sh — copia eve.json e filterlogs do OPNsense para data/raw/
# Requisitos: chave SSH em ~/.ssh/id_ed25519 com acesso root ao OPNsense
set -u
PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SSH_KEY="${HOME}/.ssh/id_ed25519"
OPTS="-i $SSH_KEY -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=no -o PasswordAuthentication=no"
OPNSENSE="${OPNSENSE_HOST:-root@172.16.0.1}"
DATA="$PROJ/data/raw"
TODAY=$(date +%Y%m%d)
YEST=$(date -d yesterday +%Y%m%d 2>/dev/null || date -v-1d +%Y%m%d 2>/dev/null)

mkdir -p "$DATA/suricata" "$DATA/pf"
scp $OPTS "${OPNSENSE}:/var/log/suricata/eve.json" "$DATA/suricata/eve_atual.json" 2>/dev/null   && echo "[sync] eve.json ok"
scp $OPTS "${OPNSENSE}:/var/log/filter/filter_${TODAY}.log" "$DATA/pf/filter_${TODAY}.log" 2>/dev/null   && echo "[sync] filter_${TODAY}.log ok"
scp $OPTS "${OPNSENSE}:/var/log/filter/filter_${YEST}.log" "$DATA/pf/filter_${YEST}.log" 2>/dev/null   && echo "[sync] filter_${YEST}.log ok"
