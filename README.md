# Faro — regras de firewall geradas por correlação de logs

O Faro correlaciona os alertas do Suricata com o filterlog do OPNsense por
**Community ID**, classifica cada alerta por desfecho (BLOQUEADO / PASSOU /
SEM_REGISTRO), separa o resíduo em três trilhas (interna, reputação,
comportamento) e propõe regras de bloqueio via API REST do OPNsense — sem
LLM escrevendo direto no firewall.

Site do projeto: https://liaa-aparecido.github.io/

## Resultados (período de estudo: set–out/2026)

| Indicador | Valor |
|---|---|
| Alertas Suricata analisados | 48.915 |
| Tratados pelo PF (SEM_REGISTRO + BLOQUEADO) | 42.639 + 165 (87,3%) |
| Fluxos que passaram (PASSOU + AMBOS) | 6.012 + 99 |
| Trilha interna (host 192.168.15.200) | 6.495 alertas |
| Exploit real (CVE-2021-35394, UDP 9034) | 8 alertas → 5 IPs bloqueados |
| Falso positivo (336.049 fluxos benignos rotulados) | 0% |

Fontes por número: `reports/correlacao_v2/resumo_v2.json` (desfechos e
trilhas), `reports/correlacao_sid2044008/resumo.json` (SID 2044008) e
`exports/validacao_trafego_benigno.json` (rotulagem benigna: fluxos com
desfecho `pass` e origem RFC1918 no filterlog de 7 dias).

## Início rápido (3 comandos)

```bash
git clone https://github.com/liaa-aparecido/firewall-ia.git
cd firewall-ia
./instalar.sh
```

O instalador pede apenas host do OPNsense e, opcionalmente, a API key/secret.
Sem credenciais, os dashboards sobem mesmo assim (sem dados do OPNsense).

### O que o instalador faz

1. Cria `.venv` e instala `requirements.txt`
2. Copia `config/opnsense_api.conf.example` → `config/opnsense_api.conf`
   e preenche com o que você digitar
3. Gera chave SSH (`~/.ssh/id_ed25519`) e mostra a pública para colar no
   OPNsense (habilita PF ao vivo + sincronização de logs)
4. Testa a API do OPNsense
5. Pergunta se sobe o dashboard

### Credenciais do OPNsense

Em **System > Access > API Keys**, gere uma chave para um usuário com permissão
de firewall. Cole key e secret no instalador (ou direto em
`config/opnsense_api.conf`). Para o SSH, cole a chave pública exibida no
campo *authorized keys* do usuário root do OPNsense.

## Uso diário

```bash
bash scripts/sync_once.sh                        # copia eve.json + filterlogs
.venv/bin/python scripts/correlacionar_v2.py     # correlação por Community ID
.venv/bin/python scripts/propor_regra.py         # propõe/aplica regras (API REST)
.venv/bin/python scripts/validar_trafego_benigno.py  # valida falso positivo
.venv/bin/python scripts/dashboard_v2.py --port 8082 # dashboard com mapa
```

(Se a sua máquina não tiver `python3-venv`, o instalador cai para o `python3`
do sistema — nesse caso troque `.venv/bin/python` por `python3` nos comandos.)

Sincronização contínua de logs (a cada 5 min):

```bash
bash scripts/sincronizar_logs.sh   # loop em background
```

## Estrutura

```
scripts/    correlacionar_v2.py, propor_regra.py, avaliar_familias.py,
            split_temporal.py, validar_trafego_benigno.py, coletar_feeds.py,
            dashboard.py (v1), dashboard_v2.py (mapa), sync_once.sh
reports/    saídas por execução (resumos JSON/MD, CSVs, propostas)
exports/    validações e resultados consolidados (JSON/MD/CSV)
docs/       especificacao_ia.md, mapa_cobertura.md
samples/    amostras de eve.json e filterlog para teste offline
tests/      testes dos correlacionadores e do propor_regra
static/     d3, topojson e GeoJSON usados pelo dashboard v2
```

## Pipeline

```
eve.json (Suricata) ─┐
                     ├─ Community ID ─> desfecho por alerta
filterlog (OPNsense) ┘        │
              ┌───────────────┼────────────────┐
        trilha interna   trilha reputação   trilha comportamento
        6.495 alertas    1.377 alertas       8 exploit real (CVE-2021-35394)
        suppress no IDS  medir latência de   └─> propor_regra.py ─> API REST
                          feeds                   (heurística determinística)
```

As 5 regras aplicadas vêm do `propor_regra.py` sobre os candidatos do
correlacionador; o LLM (Claude 3.5 Sonnet, arquitetura de seleção) não gerou
regra nesta rodada por falta de resíduo novo (H5 em aberto).

## Reproduzir offline

Os arquivos em `samples/` permitem rodar correlação e proposta de regras sem
OPNsense: aponte `data/raw/` para os samples e execute os scripts normalmente.

## Testes

```bash
python3 -m unittest discover -s tests   # ou .venv/bin/python -m unittest ...
```

## Licença e contexto

Projeto da disciplina LIAA 2026/2 (PPGES/Unipampa, prof. Diego Kreutz).
Veja `LICENSE` e `DATASET.md` para detalhes de dados e proveniência.
