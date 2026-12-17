#!/bin/bash
# instalar.sh — Faro: clonar e rodar com o mínimo de interação
# Uso: ./instalar.sh
# Pede apenas: host do OPNsense, API key/secret (opcional) e se quer subir o dashboard.
set -u
PROJ="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJ"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
say()  { echo -e "${BLUE}[faro]${NC} $*"; }
ok()   { echo -e "${GREEN}[ok]${NC} $*"; }
warn() { echo -e "${YELLOW}[aviso]${NC} $*"; }

say "Instalando o Faro em $PROJ"

# 1. Python + ambiente --------------------------------------------------------
PY="$(command -v python3 || true)"
[ -n "$PY" ] || { warn "python3 não encontrado. Instale e rode de novo."; exit 1; }

RUNPY="python3"   # fallback padrão; virá do venv se der certo

if [ -d .venv ] && [ -x .venv/bin/python ] && [ -x .venv/bin/pip ]; then
  RUNPY="./.venv/bin/python"
else
  rm -rf .venv
  "$PY" -m venv .venv >/dev/null 2>&1 || true
  if [ -x .venv/bin/python ] && [ -x .venv/bin/pip ]; then
    RUNPY="./.venv/bin/python"
  else
    rm -rf .venv
    RUNPY="python3"
    warn "venv indisponível — usando python3 do sistema."
    command -v apt-get >/dev/null 2>&1 \
      && sudo -n apt-get install -y -q python3-venv >/dev/null 2>&1 \
      && "$PY" -m venv .venv >/dev/null 2>&1 \
      && [ -x .venv/bin/python ] && [ -x .venv/bin/pip ] && RUNPY="./.venv/bin/python"
  fi
fi

if [ "$RUNPY" = "./.venv/bin/python" ]; then
  ./.venv/bin/pip -q install -r requirements.txt && ok "dependências instaladas (venv)"
else
  if python3 -c "import flask, requests" >/dev/null 2>&1; then
    ok "dependências já presentes no sistema"
  else
    python3 -m pip install -q --user flask requests >/dev/null 2>&1 \
      || python3 -m pip install -q --user --break-system-packages flask requests >/dev/null 2>&1 \
      || sudo -n apt-get install -y -q python3-flask python3-requests >/dev/null 2>&1 \
      || warn "instale manualmente: sudo apt install python3-flask python3-requests"
    python3 -c "import flask" >/dev/null 2>&1 && ok "flask disponível" || true
  fi
  ok "ambiente: python3 do sistema"
fi

# 2. Config do OPNsense -----------------------------------------------------
if [ ! -f config/opnsense_api.conf ]; then
  cp config/opnsense_api.conf.example config/opnsense_api.conf
  read -rp "Host do OPNsense [172.16.0.1]: " HOST_IN
  read -rp "API key (Enter para pular dashboards OPNsense): " KEY_IN
  read -rp "API secret: " SECRET_IN
  HOST_IN="${HOST_IN:-172.16.0.1}"
  sed -i "s|^OPNSENSE_HOST=.*|OPNSENSE_HOST=${HOST_IN}|" config/opnsense_api.conf
  sed -i "s|^OPNSENSE_SSH=.*|OPNSENSE_SSH=root@${HOST_IN}|" config/opnsense_api.conf
  if [ -n "$KEY_IN" ] && [ -n "$SECRET_IN" ]; then
    sed -i "s|^OPNSENSE_API_KEY=.*|OPNSENSE_API_KEY=${KEY_IN}|" config/opnsense_api.conf
    sed -i "s|^OPNSENSE_API_SECRET=.*|OPNSENSE_API_SECRET=${SECRET_IN}|" config/opnsense_api.conf
  fi
  ok "config/opnsense_api.conf criado"
else
  ok "config já existe — mantido"
fi

# 3. Estrutura de dados -----------------------------------------------------
mkdir -p data/raw/suricata data/raw/pf reports
ok "pastas de dados criadas"

# 4. Chave SSH para o OPNsense (PF ao vivo + sync de logs) ------------------
if [ ! -f "$HOME/.ssh/id_ed25519" ]; then
  ssh-keygen -t ed25519 -f "$HOME/.ssh/id_ed25519" -N "" -q
  ok "chave SSH gerada em ~/.ssh/id_ed25519"
fi
PUBKEY="$(cat "$HOME/.ssh/id_ed25519.pub")"
HOST_CFG="$(grep -oP '^OPNSENSE_HOST=\K.*' config/opnsense_api.conf)"
say "Para o dashboard mostrar o PF ao vivo e sincronizar logs, adicione esta chave"
say "ao OPNsense (System > Access > Users > root > authorized keys):"
echo
echo "  $PUBKEY"
echo

# 5. Teste rápido -----------------------------------------------------------
say "testando API do OPNsense..."
./.venv/bin/python3 - <<'PY'
import base64, json, ssl, urllib.request
from pathlib import Path
cfg = {}
for l in Path("config/opnsense_api.conf").read_text().splitlines():
    if "=" in l and not l.startswith("#"):
        k, _, v = l.partition("="); cfg[k.strip()] = v.strip()
key, sec = cfg.get("OPNSENSE_API_KEY",""), cfg.get("OPNSENSE_API_SECRET","")
if key.startswith("cole") or not key:
    print("[faro] sem API key — dashboards sobem sem dados do OPNsense."); raise SystemExit
ctx = ssl.create_default_context(); ctx.check_hostname=False; ctx.verify_mode=ssl.CERT_NONE
req = urllib.request.Request(f"https://{cfg['OPNSENSE_HOST']}/api/core/firmware/status",
      headers={"Authorization": "Basic " + base64.b64encode(f"{key}:{sec}".encode()).decode()})
try:
    with urllib.request.urlopen(req, context=ctx, timeout=8) as r:
        print("[faro] API do OPNsense respondeu", r.status)
except Exception as e:
    print("[faro] API não respondeu:", e)
PY

# 6. Dashboard --------------------------------------------------------------
read -rp "Subir o dashboard agora? [s/N]: " UP
if [ "${UP:-n}" = "s" ]; then
  bash scripts/iniciar_dashboard.sh start all 2>/dev/null \
    || nohup python3 scripts/dashboard_v2.py --port 8082 >/dev/null 2>&1 &
  IP="$(hostname -I 2>/dev/null | awk '{print $1}')"
  ok "dashboard v2: http://${IP:-localhost}:8082"
fi

ok "pronto. Logs sincronizam com: bash scripts/sync_once.sh"
say "fluxo completo:"
echo "  $RUNPY scripts/correlacionar_v2.py   # correlaciona"
echo "  $RUNPY scripts/propor_regra.py       # propõe/aplica regras"
echo "  $RUNPY scripts/validar_trafego_benigno.py  # valida FP"
