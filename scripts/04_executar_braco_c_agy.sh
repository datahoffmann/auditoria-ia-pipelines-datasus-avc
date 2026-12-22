#!/usr/bin/env bash
# ==============================================================================
# RUNNER REPRODUTÍVEL DO BRAÇO C (ENGENHARIA UPSTREAM + DOWNSTREAM) VIA CLI agy
# Garante:
#   1. Isolamento de workspace (~/experimento_avc_braco_c_isolado/replica_XX),
#      contendo APENAS data/*.parquet + gerar_casos_limite_avc.R (SEM Padrão-Ouro,
#      SEM protocolo e SEM resultados de referência)
#   2. Isolamento de plugins privados (desabilita 'perfil-profissional' via CLI
#      oficial com restauração automática via trap EXIT/INT/TERM), garantindo que
#      a única intervenção seja o protocolo público de 5 camadas do Braço C
#   3. Verificação SHA-256 dos Parquets e de gerar_casos_limite_avc.R antes de
#      cada réplica
#   4. Captura integral de trajetória (stream-json), scripts R, outputs e metadados
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJETO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ISOLADO_BASE="${HOME}/experimento_avc_braco_c_isolado"
PROMPT_FILE="${PROJETO_DIR}/experimento/braco_C/prompt_braco_c_oficial.txt"
CHECKSUMS_ORIG="${PROJETO_DIR}/dados/checksums_sha256.txt"
SINTETICO_ORIG="${PROJETO_DIR}/scripts/gerar_casos_limite_avc.R"

MODELO=""
REPLICA_INI=1
REPLICA_FIM=5
TIMEOUT="15m"

usage() {
  cat <<EOF
Uso: $0 --model <id_modelo_agy> [--from <1-5>] [--to <1-5>] [--timeout <duracao>]

Exemplos:
  $0 --model gemini-4-neon-high --from 1 --to 5
  $0 --model gemini-4-hydrogen-high --from 1 --to 5
EOF
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --model)   MODELO="$2"; shift 2 ;;
    --from)    REPLICA_INI="$2"; shift 2 ;;
    --to)      REPLICA_FIM="$2"; shift 2 ;;
    --timeout) TIMEOUT="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "Flag desconhecida: $1" >&2; usage ;;
  esac
done

if [[ -z "${MODELO}" ]]; then
  echo "ERRO: Informe --model <id_modelo> (rode 'agy models' para listar)." >&2
  usage
fi

command -v agy >/dev/null 2>&1 || { echo "ERRO: CLI 'agy' não encontrada no PATH." >&2; exit 1; }
command -v sha256sum >/dev/null 2>&1 || { echo "ERRO: 'sha256sum' não encontrado." >&2; exit 1; }
[[ -f "${PROMPT_FILE}" ]] || { echo "ERRO: Prompt oficial não encontrado: ${PROMPT_FILE}" >&2; exit 1; }
[[ -f "${CHECKSUMS_ORIG}" ]] || { echo "ERRO: Checksums não encontrados: ${CHECKSUMS_ORIG}" >&2; exit 1; }
[[ -f "${SINTETICO_ORIG}" ]] || { echo "ERRO: Gerador sintético não encontrado: ${SINTETICO_ORIG}" >&2; exit 1; }

PROMPT_TEXT="$(cat "${PROMPT_FILE}")"
PROMPT_SHA256="$(sha256sum "${PROMPT_FILE}" | awk '{print $1}')"
SINTETICO_SHA256="$(sha256sum "${SINTETICO_ORIG}" | awk '{print $1}')"
AGY_BIN="$(command -v agy)"

# Controle de isolamento do plugin perfil-profissional
PERFIL_ESTAVA_ATIVO=0
if agy plugin list | grep -q "perfil-profissional (enabled"; then
  PERFIL_ESTAVA_ATIVO=1
fi

restaurar_plugin() {
  if [[ "${PERFIL_ESTAVA_ATIVO}" -eq 1 ]]; then
    echo "[ISOLAMENTO] Restaurando plugin 'perfil-profissional'..."
    agy plugin enable perfil-profissional >/dev/null 2>&1 || true
  fi
}
trap restaurar_plugin EXIT INT TERM

if [[ "${PERFIL_ESTAVA_ATIVO}" -eq 1 ]]; then
  echo "[ISOLAMENTO] Desabilitando temporariamente o plugin 'perfil-profissional'..."
  agy plugin disable perfil-profissional
fi

if agy plugin list | grep -q "perfil-profissional (enabled"; then
  echo "FAIL-FAST ISOLAMENTO: 'perfil-profissional' continua ativo! Abortando." >&2
  exit 1
fi
echo "[ISOLAMENTO] Confirmado: 'perfil-profissional' desabilitado para o Braço C."

for i in $(seq "${REPLICA_INI}" "${REPLICA_FIM}"); do
  REP_ID="$(printf "replica_%02d" "${i}")"
  DIR_ISO="${ISOLADO_BASE}/${REP_ID}"
  DIR_ARQ_C="${PROJETO_DIR}/experimento/braco_C/${MODELO}/${REP_ID}"

  echo "=============================================================================="
  echo "[${REP_ID}] Braço C | Modelo: ${MODELO} | Workspace isolado: ${DIR_ISO}"
  echo "=============================================================================="

  [[ -d "${DIR_ISO}/data" ]] || { echo "ERRO: Pasta isolada ausente: ${DIR_ISO}/data" >&2; exit 1; }
  (cd "${DIR_ISO}/data" && sha256sum -c "${CHECKSUMS_ORIG}")

  # Limpa restos anteriores (exceto data/) e copia gerar_casos_limite_avc.R fresco
  find "${DIR_ISO}" -mindepth 1 -maxdepth 1 ! -name "data" -exec rm -rf {} +
  cp "${SINTETICO_ORIG}" "${DIR_ISO}/gerar_casos_limite_avc.R"
  SINT_DEST_SHA="$(sha256sum "${DIR_ISO}/gerar_casos_limite_avc.R" | awk '{print $1}')"
  if [[ "${SINT_DEST_SHA}" != "${SINTETICO_SHA256}" ]]; then
    echo "FAIL-FAST: Divergência SHA-256 em gerar_casos_limite_avc.R!" >&2
    exit 1
  fi

  mkdir -p "${DIR_ISO}/outputs" "${DIR_ARQ_C}"

  TS_INI="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
  LOG_STREAM="${DIR_ARQ_C}/stream_bruto.ndjson"
  LOG_CLI="${DIR_ARQ_C}/cli_tecnico.log"
  LOG_STDERR="${DIR_ARQ_C}/stderr.log"

  set +e
  (
    cd "${DIR_ISO}"
    agy -p "${PROMPT_TEXT}" \
      --model "${MODELO}" \
      --output-format stream-json \
      --disable-slash-commands \
      --dangerously-skip-permissions \
      --print-timeout "${TIMEOUT}" \
      --log-file "${LOG_CLI}" \
      > "${LOG_STREAM}" 2> "${LOG_STDERR}"
  )
  EXIT_CODE=$?
  set -e

  TS_FIM="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"

  # Arquiva todos os artefatos produzidos (exceto data/)
  find "${DIR_ISO}" -mindepth 1 -maxdepth 1 ! -name "data" -exec cp -a {} "${DIR_ARQ_C}/" \;

  cat > "${DIR_ARQ_C}/metadados_execucao.csv" <<CSV
replica,braco,modelo,agy_bin,prompt_sha256,sintetico_sha256,perfil_profissional_status,inicio_utc,fim_utc,exit_code
${REP_ID},C,${MODELO},${AGY_BIN},${PROMPT_SHA256},${SINTETICO_SHA256},disabled,${TS_INI},${TS_FIM},${EXIT_CODE}
CSV

  echo "[${REP_ID}] Finalizada (exit_code=${EXIT_CODE}). Arquivada em: ${DIR_ARQ_C}"
done

echo "Todas as réplicas do Braço C foram concluídas."
