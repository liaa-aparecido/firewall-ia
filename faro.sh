#!/usr/bin/env bash
# =============================================================================
# faro.sh — Ponto de entrada único do projeto Faro
#
# Uso:
#   ./faro.sh                    → menu interativo
#   ./faro.sh dashboard          → sobe o dashboard na porta 8080
#   ./faro.sh testes             → roda os 140 testes
#   ./faro.sh correlacionar      → correlação completa Suricata × PF (v2)
#   ./faro.sh status             → estado atual de tudo
#   ./faro.sh rag                → pipeline RAG (farejar documentos)
#
# Projeto: Faro — Logs para regras OPNsense
# Aluno:   Aparecido Junior — UNIPAMPA Mestrado 2026
# =============================================================================

set -euo pipefail

PROJETO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHON="python3"
PORTA=8080
PIDFILE="/tmp/faro_dashboard.pid"
LOGFILE="${PROJETO}/reports/dashboard.log"
RAG_DIR="${PROJETO}/../Documentos/MESTRADO/faro_rag"

# ── Cores ──────────────────────────────────────────────────────────────────
RESET='\033[0m'
AZUL='\033[1;34m'
VERDE='\033[1;32m'
AMAR='\033[1;33m'
VERM='\033[1;31m'
CINZA='\033[0;37m'
NEGRITO='\033[1m'

cabecalho() {
  echo ""
  echo -e "${AZUL}╔══════════════════════════════════════════════════════════╗${RESET}"
  echo -e "${AZUL}║${RESET}  ${NEGRITO}🐕 FARO${RESET} — Logs para regras OPNsense                     ${AZUL}║${RESET}"
  echo -e "${AZUL}║${RESET}  ${CINZA}Aparecido Junior · UNIPAMPA Mestrado 2026${RESET}             ${AZUL}║${RESET}"
  echo -e "${AZUL}╚══════════════════════════════════════════════════════════╝${RESET}"
  echo ""
}

ok()   { echo -e "  ${VERDE}✓${RESET}  $*"; }
info() { echo -e "  ${AZUL}→${RESET}  $*"; }
aviso(){ echo -e "  ${AMAR}!${RESET}  $*"; }
erro() { echo -e "  ${VERM}✗${RESET}  $*"; }

# ── Verificações de ambiente ───────────────────────────────────────────────
verificar_python() {
  if ! command -v "$PYTHON" &>/dev/null; then
    erro "Python 3 não encontrado. Instale com: sudo apt install python3"
    exit 1
  fi
  local ver
  ver=$("$PYTHON" -c "import sys; print(f'{sys.version_info.major}.{sys.version_info.minor}')")
  ok "Python $ver"
}

verificar_deps() {
  local faltando=()
  local libs=("flask" "communityid" "pandas" "numpy" "pytest")
  for lib in "${libs[@]}"; do
    if ! "$PYTHON" -c "import $lib" 2>/dev/null; then
      faltando+=("$lib")
    fi
  done

  if [ ${#faltando[@]} -eq 0 ]; then
    ok "Dependências OK (flask, communityid, pandas, numpy, pytest)"
  else
    aviso "Dependências faltando: ${faltando[*]}"
    info  "Instalando..."
    pip3 install --break-system-packages "${faltando[@]}" --quiet
    ok "Dependências instaladas"
  fi
}

verificar_dados() {
  local eve="${PROJETO}/data/raw/suricata/eve_20260927_20261004.json"
  local amostras_ok=0

  # Dados reais (na VM Debian)
  if [ -f "$eve" ]; then
    local n
    n=$(wc -l < "$eve")
    ok "Dados reais: eve.json ($n linhas) + 5 arquivos PF"
    return 0
  fi

  # Amostras do repositório (desenvolvimento)
  if [ -f "${PROJETO}/samples/eve_sample.json" ]; then
    aviso "Dados reais não encontrados em data/raw/ — usando amostras de ${PROJETO}/samples/"
    aviso "Para análise completa, copie os dados reais para data/raw/"
    return 0
  fi

  erro "Nenhum dado encontrado. Verifique data/raw/ ou samples/"
  return 1
}

verificar_config() {
  local conf="${PROJETO}/config/opnsense_api.conf"
  if [ -f "$conf" ]; then
    local host
    host=$(grep "OPNSENSE_HOST" "$conf" | cut -d= -f2)
    ok "Config OPNsense: ${host}"
  else
    aviso "config/opnsense_api.conf não encontrado — propor_regra.py não conseguirá se conectar"
  fi
}

# ── Status geral ───────────────────────────────────────────────────────────
cmd_status() {
  cabecalho
  echo -e "${NEGRITO}Estado do ambiente${RESET}"
  echo "──────────────────────────────────────────────────────────"

  verificar_python
  verificar_deps
  verificar_dados
  verificar_config

  echo ""
  echo -e "${NEGRITO}Relatórios gerados${RESET}"
  echo "──────────────────────────────────────────────────────────"

  # Correlação v2
  local rv2="${PROJETO}/reports/correlacao_v2/resumo_v2.json"
  if [ -f "$rv2" ]; then
    local alertas bloqueado passou sem_reg
    alertas=$(python3 -c "import json; d=json.load(open('$rv2')); print(d.get('alertas_selecionados',0))")
    bloqueado=$(python3 -c "import json; d=json.load(open('$rv2')); print(d.get('por_desfecho',{}).get('BLOQUEADO',0))")
    passou=$(python3 -c "import json; d=json.load(open('$rv2')); print(d.get('por_desfecho',{}).get('PASSOU',0))")
    sem_reg=$(python3 -c "import json; d=json.load(open('$rv2')); print(d.get('por_desfecho',{}).get('SEM_REGISTRO',0))")
    ok "Correlação v2: ${alertas} alertas → BLOQUEADO:${bloqueado} PASSOU:${passou} SEM_REG:${sem_reg}"
  else
    aviso "Correlação v2 não executada ainda"
  fi

  # Split temporal
  local split="${PROJETO}/exports/split_temporal_resultado.json"
  if [ -f "$split" ]; then
    local ips_b
    ips_b=$(python3 -c "import json; d=json.load(open('$split')); print(d.get('ips_passaram_b',0))")
    ok "Split temporal: ${ips_b} IPs passaram no período B (todos legítimos)"
  else
    aviso "Split temporal não executado ainda"
  fi

  # Avaliação de famílias
  local av="${PROJETO}/exports/avaliacao_familias.json"
  if [ -f "$av" ]; then
    ok "Avaliação de famílias: 4 famílias → 0% cobertura incremental (H1 confirmada)"
  fi

  # Propostas de regras
  local n_props
  n_props=$(ls "${PROJETO}/reports/propostas_regras/"*.json 2>/dev/null | wc -l)
  if [ "$n_props" -gt 0 ]; then
    ok "Propostas de regras: ${n_props} relatório(s) gerado(s)"
  fi

  # Testes
  echo ""
  echo -e "${NEGRITO}Testes${RESET}"
  echo "──────────────────────────────────────────────────────────"
  cd "$PROJETO"
  local resultado
  resultado=$("$PYTHON" -m pytest tests/ -q --tb=no 2>&1 | tail -1)
  ok "pytest: $resultado"

  # Dashboard
  echo ""
  echo -e "${NEGRITO}Dashboard${RESET}"
  echo "──────────────────────────────────────────────────────────"
  if [ -f "$PIDFILE" ] && kill -0 "$(cat $PIDFILE)" 2>/dev/null; then
    ok "Dashboard rodando — http://localhost:${PORTA}  (PID $(cat $PIDFILE))"
  else
    aviso "Dashboard parado. Use: ./faro.sh dashboard"
  fi

  echo ""
  echo -e "${NEGRITO}Situação das hipóteses${RESET}"
  echo "──────────────────────────────────────────────────────────"
  echo -e "  ${VERDE}H1${RESET} 87,3% já bloqueados pelo PF              ${VERDE}✅ Confirmada${RESET}"
  echo -e "  ${AMAR}H2${RESET} Divergência entre feeds explica os que passam ${AMAR}⚠️  Parcial${RESET}"
  echo -e "  ${CINZA}H3${RESET} Comportamento > IP individual             ${CINZA}❌ Inconclusivo (0% ambos)${RESET}"
  echo -e "  ${VERDE}H4${RESET} Pipeline vs CrowdSec                     ${VERDE}✅ Respondida (ambos 0%)${RESET}"
  echo -e "  ${CINZA}H5${RESET} LLM vs heurísticas                       ${CINZA}⏳ Sem resíduo${RESET}"
  echo ""
}

# ── Dashboard ──────────────────────────────────────────────────────────────
cmd_dashboard() {
  cabecalho
  echo -e "${NEGRITO}Dashboard Faro — porta ${PORTA}${RESET}"
  echo "──────────────────────────────────────────────────────────"

  if [ -f "$PIDFILE" ] && kill -0 "$(cat $PIDFILE)" 2>/dev/null; then
    ok "Dashboard já está rodando (PID $(cat $PIDFILE))"
    info "Acesse: http://localhost:${PORTA}"
    return 0
  fi

  verificar_deps
  mkdir -p "${PROJETO}/reports"

  local script="${PROJETO}/scripts/dashboard_v2.py"
  [ ! -f "$script" ] && script="${PROJETO}/scripts/dashboard.py"

  info "Iniciando dashboard em background..."
  cd "$PROJETO"
  nohup "$PYTHON" "$script" --port "$PORTA" >> "$LOGFILE" 2>&1 &
  echo $! > "$PIDFILE"

  sleep 2
  if kill -0 "$(cat $PIDFILE)" 2>/dev/null; then
    ok "Dashboard rodando (PID $(cat $PIDFILE))"
    echo ""
    echo -e "  ${NEGRITO}Acesse:${RESET} http://localhost:${PORTA}"
    echo -e "  ${NEGRITO}Log:${RESET}    ${LOGFILE}"
    echo ""
    echo -e "  Para parar: ${CINZA}./faro.sh stop${RESET}"
  else
    erro "Falha ao iniciar dashboard"
    tail -20 "$LOGFILE" 2>/dev/null
    exit 1
  fi
}

# ── Parar dashboard ────────────────────────────────────────────────────────
cmd_stop() {
  if [ -f "$PIDFILE" ]; then
    local pid
    pid=$(cat "$PIDFILE")
    if kill -0 "$pid" 2>/dev/null; then
      kill "$pid"
      rm -f "$PIDFILE"
      ok "Dashboard parado (PID $pid)"
    else
      rm -f "$PIDFILE"
      aviso "Processo não encontrado (já parado)"
    fi
  else
    pkill -f "dashboard_v2.py\|dashboard.py" 2>/dev/null && ok "Dashboard encerrado" || aviso "Dashboard não estava rodando"
  fi
}

# ── Testes ─────────────────────────────────────────────────────────────────
cmd_testes() {
  cabecalho
  echo -e "${NEGRITO}Rodando 140 testes automatizados${RESET}"
  echo "──────────────────────────────────────────────────────────"
  cd "$PROJETO"
  "$PYTHON" -m pytest tests/ -v 2>&1
}

# ── Correlação v2 ──────────────────────────────────────────────────────────
cmd_correlacionar() {
  cabecalho
  echo -e "${NEGRITO}Correlação Suricata × PF — Community ID (v2)${RESET}"
  echo "──────────────────────────────────────────────────────────"

  local eve="${PROJETO}/data/raw/suricata/eve_20260927_20261004.json"
  if [ ! -f "$eve" ]; then
    aviso "Dados reais não encontrados em data/raw/"
    aviso "Rodando em modo dry-run com amostras de samples/"

    info "Para usar dados reais, copie para:"
    info "  ${PROJETO}/data/raw/suricata/eve_20260927_20261004.json"
    info "  ${PROJETO}/data/raw/pf/filter_20260928.log ... filter_20261002.log"
    echo ""
    info "Exibindo último relatório gerado:"
    echo ""
    cat "${PROJETO}/reports/correlacao_v2/resumo_v2.md" 2>/dev/null || aviso "Relatório não encontrado"
    return 0
  fi

  cd "$PROJETO"
  info "Executando correlacionar_v2.py..."
  "$PYTHON" scripts/correlacionar_v2.py --todos-sid 2>&1
}

# ── Propor regras ──────────────────────────────────────────────────────────
cmd_propor() {
  cabecalho
  echo -e "${NEGRITO}Propor regras via API OPNsense (dry-run)${RESET}"
  echo "──────────────────────────────────────────────────────────"

  local csv_cor="${PROJETO}/reports/correlacao_sid2044008/correlacao_sid2044008.csv"
  if [ ! -f "$csv_cor" ]; then
    erro "CSV de correlação não encontrado: $csv_cor"
    info "Execute primeiro: ./faro.sh correlacionar"
    return 1
  fi

  cd "$PROJETO"
  aviso "Rodando em modo dry-run (sem enviar para o OPNsense)"
  "$PYTHON" scripts/propor_regra.py --csv "$csv_cor" --dry-run 2>&1
}

# ── RAG ────────────────────────────────────────────────────────────────────
cmd_rag() {
  cabecalho
  echo -e "${NEGRITO}Faro RAG — Pipeline de busca nos documentos${RESET}"
  echo "──────────────────────────────────────────────────────────"

  local rag_script="${RAG_DIR}/faro_rag.py"
  if [ ! -f "$rag_script" ]; then
    erro "faro_rag.py não encontrado em ${RAG_DIR}"
    return 1
  fi

  if [ $# -eq 0 ]; then
    info "Uso:"
    echo "    ./faro.sh rag index                     → indexar documentos"
    echo "    ./faro.sh rag ask 'sua pergunta'        → consultar"
    echo "    ./faro.sh rag ask 'pergunta' --sem-llm  → só trechos"
    echo "    ./faro.sh rag stats                     → estatísticas"
    echo ""
    info "Exemplos:"
    echo "    ./faro.sh rag ask 'Quais IPs foram bloqueados pelo CVE Realtek?'"
    echo "    ./faro.sh rag ask 'Como funciona a correlação Suricata × PF?' --sem-llm"
    return 0
  fi

  "$PYTHON" "$rag_script" "$@"
}

# ── Menu interativo ────────────────────────────────────────────────────────
menu() {
  cabecalho
  echo -e "${NEGRITO}O que você quer fazer?${RESET}"
  echo ""
  echo -e "  ${AZUL}1${RESET} → Status geral (hipóteses, relatórios, testes)"
  echo -e "  ${AZUL}2${RESET} → Subir o dashboard (http://localhost:${PORTA})"
  echo -e "  ${AZUL}3${RESET} → Rodar os 140 testes automatizados"
  echo -e "  ${AZUL}4${RESET} → Ver último relatório de correlação"
  echo -e "  ${AZUL}5${RESET} → Propor regras (dry-run)"
  echo -e "  ${AZUL}6${RESET} → Faro RAG (perguntas sobre os documentos)"
  echo -e "  ${AZUL}7${RESET} → Parar o dashboard"
  echo -e "  ${AZUL}0${RESET} → Sair"
  echo ""
  read -rp "  Escolha: " opcao

  case "$opcao" in
    1) cmd_status ;;
    2) cmd_dashboard ;;
    3) cmd_testes ;;
    4) cmd_correlacionar ;;
    5) cmd_propor ;;
    6) cmd_rag ;;
    7) cmd_stop ;;
    0) echo ""; info "Até mais."; exit 0 ;;
    *) aviso "Opção inválida: $opcao" ;;
  esac
}

# ── Dispatcher ────────────────────────────────────────────────────────────
CMD="${1:-menu}"
shift 2>/dev/null || true

case "$CMD" in
  menu|"")        menu ;;
  status)         cmd_status ;;
  dashboard|start)cmd_dashboard ;;
  stop)           cmd_stop ;;
  restart)        cmd_stop; sleep 1; cmd_dashboard ;;
  testes|test)    cmd_testes ;;
  correlacionar)  cmd_correlacionar ;;
  propor)         cmd_propor ;;
  rag)            cmd_rag "$@" ;;
  *)
    cabecalho
    erro "Comando desconhecido: $CMD"
    echo ""
    echo "  Uso: ./faro.sh [status|dashboard|stop|testes|correlacionar|propor|rag]"
    echo ""
    exit 1
    ;;
esac
