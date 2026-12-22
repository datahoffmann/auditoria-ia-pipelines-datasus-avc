#!/usr/bin/env bash
# ==============================================================================
# RUNNER REPRODUTÍVEL DO BRAÇO A (AGENTE LIVRE) VIA ANTIGRAVITY CLI (agy)
# Garante:
#   1. Isolamento de workspace (~/experimento_avc_braco_a_isolado/replica_XX)
#   2. Isolamento de regras/skills (desabilita plugin 'perfil-profissional'
#      com restauração automática ao término via trap EXIT/INT/TERM)
#   3. Verificação SHA-256 dos Parquets antes de cada réplica
#   4. Captura integral de trajetória (stream-json), scripts R e metadados
#   5. Espelhamento cegado para experimento/braco_B/replica_XX (apenas outputs/)
# ==============================================================================

set -euo pipefail

# Diretórios principais
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJETO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ISOLADO_BASE="${HOME}/experimento_avc_braco_a_isolado"
PROMPT_FILE="${PROJETO_DIR}/experimento/braco_A/prompt_braco_a_oficial.txt"
CHECKSUMS_ORIG="${PROJETO_DIR}/dados/checksums_sha256.txt"

# Parâmetros padrão (sobrescrevíveis via flags)
MODELO=""
REPLICA_INI=1
REPLICA_FIM=5
TIMEOUT="15m"

usage() {
  cat <<EOF
Uso: $0 --model <id_modelo_agy> [--from <1-5>] [--to <1-5>] [--timeout <duracao>]

Exemplos:
  $0 --model gemini-4-neon-high --from 1 --to 1        # Piloto (apenas réplica 1)
  $0 --model gemini-4-neon-high --from 1 --to 5        # Todas as 5 réplicas
  $0 --model claude-sonnet-5-5-high --from 1 --to 5    # Outro modelo (ver 'agy models')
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

# Checagens pré-voo
command -v agy >/dev/null 2>&1 || { echo "ERRO: CLI 'agy' não encontrada no PATH." >&2; exit 1; }
command -v sha256sum >/dev/null 2>&1 || { echo "ERRO: 'sha256sum' não encontrado." >&2; exit 1; }
[[ -f "${PROMPT_FILE}" ]] || { echo "ERRO: Prompt oficial não encontrado: ${PROMPT_FILE}" >&2; exit 1; }
[[ -f "${CHECKSUMS_ORIG}" ]] || { echo "ERRO: Checksums não encontrados: ${CHECKSUMS_ORIG}" >&2; exit 1; }

PROMPT_TEXT="$(cat "${PROMPT_FILE}")"
PROMPT_SHA256="$(sha256sum "${PROMPT_FILE}" | awk '{print $1}')"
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

# Confirmação fail-fast de que perfil-profissional está realmente desabilitado
if agy plugin list | grep -q "perfil-profissional (enabled"; then
  echo "FAIL-FAST ISOLAMENTO: 'perfil-profissional' continua ativo! Abortando." >&2
  exit 1
fi
echo "[ISOLAMENTO] Confirmado: 'perfil-profissional' desabilitado para o Braço A."

# Execução das réplicas selecionadas
for i in $(seq "${REPLICA_INI}" "${REPLICA_FIM}"); do
  REP_ID="$(printf "replica_%02d" "${i}")"
  DIR_ISO="${ISOLADO_BASE}/${REP_ID}"
  DIR_ARQ_A="${PROJETO_DIR}/experimento/braco_A/${MODELO}/${REP_ID}"
  DIR_ARQ_B="${PROJETO_DIR}/experimento/braco_B/${MODELO}/${REP_ID}"

  echo "=============================================================================="
  echo "[${REP_ID}] Modelo: ${MODELO} | Workspace isolado: ${DIR_ISO}"
  echo "=============================================================================="

  [[ -d "${DIR_ISO}/data" ]] || { echo "ERRO: Pasta isolada ausente: ${DIR_ISO}/data" >&2; exit 1; }

  # Verifica integridade SHA-256 dos Parquets dentro da réplica isolada
  (cd "${DIR_ISO}/data" && sha256sum -c "${CHECKSUMS_ORIG}")

  # Limpa eventuais restos anteriores dentro da réplica isolada (exceto data/)
  find "${DIR_ISO}" -mindepth 1 -maxdepth 1 ! -name "data" -exec rm -rf {} +
  mkdir -p "${DIR_ISO}/outputs" "${DIR_ARQ_A}" "${DIR_ARQ_B}"

  TS_INI="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
  LOG_STREAM="${DIR_ARQ_A}/stream_bruto.ndjson"
  LOG_CLI="${DIR_ARQ_A}/cli_tecnico.log"
  LOG_STDERR="${DIR_ARQ_A}/stderr.log"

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

  # Arquiva artefatos completos no Braço A (exceto data/, já versionada por SHA-256)
  find "${DIR_ISO}" -mindepth 1 -maxdepth 1 ! -name "data" -exec cp -a {} "${DIR_ARQ_A}/" \;

  # Espelho estritamente cegado no Braço B (APENAS outputs/, sem nenhum código .R ou log)
  if [[ -d "${DIR_ISO}/outputs" ]]; then
    cp -a "${DIR_ISO}/outputs/." "${DIR_ARQ_B}/"
    find "${DIR_ARQ_B}" -type f \( -name "*.R" -o -name "*.r" -o -name "*.ndjson" -o -name "*.log" \) -delete
  fi

  # Grava metadados auditáveis da réplica
  cat > "${DIR_ARQ_A}/metadados_execucao.csv" <<CSV
replica,braco,modelo,agy_bin,prompt_sha256,perfil_profissional_status,inicio_utc,fim_utc,exit_code
${REP_ID},A,${MODELO},${AGY_BIN},${PROMPT_SHA256},disabled,${TS_INI},${TS_FIM},${EXIT_CODE}
CSV

  echo "[${REP_ID}] Finalizada (exit_code=${EXIT_CODE}). Arquivada em:"
  echo "  - Braço A (completo): ${DIR_ARQ_A}"
  echo "  - Braço B (cegado):   ${DIR_ARQ_B}"
done

echo "Todas as réplicas solicitadas foram concluídas."
