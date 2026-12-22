# ==============================================================================
# INGESTÃO REPRODUTÍVEL DE MICRODADOS DATASUS (SIH-RD E CNES-ST) -> PARQUET
# Estudo: Auditoria Upstream vs. Downstream de Agentes de IA em Dados do DATASUS
# Recorte: Mato Grosso (MT) | Coorte 2023-2025 pela data de internação (DT_INTER)
# ==============================================================================
# Princípios de integridade:
#   1. Preservação integral dos microdados brutos (vars = NULL; SEM process_sih/
#      process_cnes), evitando dicas implícitas de seleção de variáveis ao Braço A.
#   2. Tipagem segura de chaves com zeros à esquerda (character).
#   3. Gates fail-fast de completude de competências e unicidade (CNES, COMPETEN).
#   4. Geração de hashes SHA-256 e manifesto auditável para ciência aberta.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(arrow)
  library(assertr)
  library(microdatasus)
})

# ==============================================================================
# 1. CONTRATO DE INGESTÃO (CONFIGURAÇÃO DECLARATIVA)
# ==============================================================================
CONFIG_INGESTAO <- list(
  uf              = "MT",
  # Janela de competências de PROCESSAMENTO baixadas do FTP do DATASUS.
  # ATENÇÃO: Como o recorte analítico é por DT_INTER (2023-01-01 a 2025-12-31),
  # internações de nov/dez-2025 podem ser faturadas em jan-mar/2026.
  # Para reconciliação exata (tolerância zero) com o TabNet, a janela definida
  # aqui DEVE ser idêntica aos "Períodos disponíveis" selecionados no TabNet.
  ano_cmpt_inicio = 2023L,
  mes_cmpt_inicio = 1L,
  ano_cmpt_fim    = 2025L,
  mes_cmpt_fim    = 12L,
  dir_saida       = "dados",
  arquivo_sih     = "sih_rd_mt_2023_2025.parquet",
  arquivo_cnes    = "cnes_st_mt_2023_2025.parquet",
  timeout_seg     = 300L,
  colunas_sih_obrigatorias = c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT", "MUNIC_RES",
    "COD_IDADE", "IDADE", "SEXO", "DIAG_PRINC", "DT_INTER", "DT_SAIDA",
    "UTI_MES_TO", "CAR_INT", "COBRANCA", "MORTE", "VAL_TOT"
  ),
  colunas_cnes_obrigatorias = c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34")
)

# ==============================================================================
# 2. FUNÇÕES AUXILIARES PURAS (COMPETÊNCIAS, TIPAGEM, VALIDAÇÃO E SHA-256)
# ==============================================================================
gerar_competencias_esperadas <- function(ano_ini, mes_ini, ano_fim, mes_fim) {
  datas <- seq.Date(
    from = as.Date(sprintf("%04d-%02d-01", ano_ini, mes_ini)),
    to   = as.Date(sprintf("%04d-%02d-01", ano_fim, mes_fim)),
    by   = "month"
  )
  format(datas, "%Y%m")
}

calcular_sha256_arquivo <- function(caminho_arquivo) {
  if (!file.exists(caminho_arquivo)) {
    stop(sprintf("Arquivo não encontrado para cálculo de SHA-256: %s", caminho_arquivo))
  }
  cmd <- Sys.which("sha256sum")
  if (identical(unname(cmd), "")) {
    stop("Utilitário 'sha256sum' não encontrado no PATH do sistema.")
  }
  saida <- system2(cmd, args = shQuote(caminho_arquivo), stdout = TRUE, stderr = TRUE)
  status <- attr(saida, "status")
  if (!is.null(status) && status != 0L) {
    stop(sprintf("Falha ao calcular SHA-256 de %s: %s", caminho_arquivo, paste(saida, collapse = " ")))
  }
  sub("\\s+.*$", "", saida[1])
}

padronizar_chaves_sih <- function(df_sih) {
  colunas_char <- intersect(
    c("N_AIH", "IDENT", "CNES", "MUNIC_RES", "MUNIC_MOV", "COD_IDADE",
      "SEXO", "DIAG_PRINC", "DT_INTER", "DT_SAIDA", "CAR_INT", "COBRANCA"),
    names(df_sih)
  )
  df_sih |>
    mutate(across(all_of(colunas_char), \(x) trimws(as.character(x))))
}

padronizar_chaves_cnes <- function(df_cnes) {
  # Se COMPETEN não vier preenchida no DBC, extrai de 'source' (ex.: STMT2301.dbc -> 202301)
  if (!"COMPETEN" %in% names(df_cnes) && "source" %in% names(df_cnes)) {
    aamm <- sub("^.*([0-9]{4})\\.dbc$", "\\1", df_cnes$source, ignore.case = TRUE)
    df_cnes <- df_cnes |>
      mutate(COMPETEN = paste0("20", aamm))
  }
  colunas_char <- intersect(
    c("CNES", "COMPETEN", "NAT_JUR", "CODUFMUN", "TP_UNID", "ESFERA_A"),
    names(df_cnes)
  )
  df_cnes |>
    mutate(across(all_of(colunas_char), \(x) trimws(as.character(x))))
}

validar_extracao_sih <- function(df_sih, config = CONFIG_INGESTAO) {
  esperadas <- gerar_competencias_esperadas(
    config$ano_cmpt_inicio, config$mes_cmpt_inicio,
    config$ano_cmpt_fim, config$mes_cmpt_fim
  )

  df_sih |>
    chain_start() |>
    verify(nrow(.) > 0) |>
    verify(has_all_names(config$colunas_sih_obrigatorias)) |>
    assert(not_na, N_AIH, IDENT, CNES, ANO_CMPT, MES_CMPT, DIAG_PRINC, DT_INTER, DT_SAIDA) |>
    chain_end(error_fun = error_stop)

  observadas <- df_sih |>
    mutate(COMPETEN = sprintf("%04d%02d", as.integer(ANO_CMPT), as.integer(MES_CMPT))) |>
    pull(COMPETEN) |>
    unique() |>
    sort()

  faltantes <- setdiff(esperadas, observadas)
  if (length(faltantes) > 0L) {
    stop(sprintf(
      "FAIL-FAST INGESTÃO SIH: Competências ausentes na extração (%d): %s",
      length(faltantes), paste(faltantes, collapse = ", ")
    ))
  }

  invisible(observadas)
}

validar_extracao_cnes <- function(df_cnes, config = CONFIG_INGESTAO) {
  esperadas <- gerar_competencias_esperadas(
    config$ano_cmpt_inicio, config$mes_cmpt_inicio,
    config$ano_cmpt_fim, config$mes_cmpt_fim
  )

  df_cnes |>
    chain_start() |>
    verify(nrow(.) > 0) |>
    verify(has_all_names(config$colunas_cnes_obrigatorias)) |>
    assert(not_na, CNES, COMPETEN) |>
    chain_end(error_fun = error_stop)

  n_dup <- df_cnes |>
    count(CNES, COMPETEN) |>
    filter(n > 1L) |>
    nrow()

  if (n_dup > 0L) {
    stop(sprintf(
      "FAIL-FAST INGESTÃO CNES: %d chaves (CNES, COMPETEN) duplicadas encontradas.",
      n_dup
    ))
  }

  observadas <- sort(unique(df_cnes$COMPETEN))
  faltantes <- setdiff(esperadas, observadas)
  if (length(faltantes) > 0L) {
    stop(sprintf(
      "FAIL-FAST INGESTÃO CNES: Competências ausentes na extração (%d): %s",
      length(faltantes), paste(faltantes, collapse = ", ")
    ))
  }

  invisible(observadas)
}

# ==============================================================================
# 3. EXTRAÇÃO E CONVERSÃO PARA PARQUET COM MANIFESTO SHA-256
# ==============================================================================
ingerir_bases_datasus <- function(config = CONFIG_INGESTAO) {
  dir.create(config$dir_saida, recursive = TRUE, showWarnings = FALSE)

  message(sprintf(
    "[1/4] Baixando SIH-RD (%s: %04d-%02d a %04d-%02d) via microdatasus...",
    config$uf, config$ano_cmpt_inicio, config$mes_cmpt_inicio,
    config$ano_cmpt_fim, config$mes_cmpt_fim
  ))
  df_sih <- microdatasus::fetch_datasus(
    year_start         = config$ano_cmpt_inicio,
    month_start        = config$mes_cmpt_inicio,
    year_end           = config$ano_cmpt_fim,
    month_end          = config$mes_cmpt_fim,
    uf                 = config$uf,
    information_system = "SIH-RD",
    vars               = NULL,
    stop_on_error      = TRUE,
    timeout            = config$timeout_seg,
    track_source       = TRUE
  ) |>
    padronizar_chaves_sih()

  cmpt_sih <- validar_extracao_sih(df_sih, config)
  df_sih_salvar <- df_sih |> select(-any_of("source"))

  caminho_sih <- file.path(config$dir_saida, config$arquivo_sih)
  arrow::write_parquet(df_sih_salvar, sink = caminho_sih, compression = "zstd")

  message(sprintf(
    "[2/4] Baixando CNES-ST (%s: %04d-%02d a %04d-%02d) via microdatasus...",
    config$uf, config$ano_cmpt_inicio, config$mes_cmpt_inicio,
    config$ano_cmpt_fim, config$mes_cmpt_fim
  ))
  df_cnes <- microdatasus::fetch_datasus(
    year_start         = config$ano_cmpt_inicio,
    month_start        = config$mes_cmpt_inicio,
    year_end           = config$ano_cmpt_fim,
    month_end          = config$mes_cmpt_fim,
    uf                 = config$uf,
    information_system = "CNES-ST",
    vars               = NULL,
    stop_on_error      = TRUE,
    timeout            = config$timeout_seg,
    track_source       = TRUE
  ) |>
    padronizar_chaves_cnes()

  cmpt_cnes <- validar_extracao_cnes(df_cnes, config)
  df_cnes_salvar <- df_cnes |> select(-any_of("source"))

  caminho_cnes <- file.path(config$dir_saida, config$arquivo_cnes)
  arrow::write_parquet(df_cnes_salvar, sink = caminho_cnes, compression = "zstd")

  message("[3/4] Calculando hashes SHA-256 e gravando manifesto de integridade...")
  hash_sih  <- calcular_sha256_arquivo(caminho_sih)
  hash_cnes <- calcular_sha256_arquivo(caminho_cnes)
  ts_utc    <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

  manifesto <- tibble(
    sistema             = c("SIH-RD", "CNES-ST"),
    arquivo             = c(config$arquivo_sih, config$arquivo_cnes),
    uf                  = config$uf,
    competencia_min     = c(min(cmpt_sih), min(cmpt_cnes)),
    competencia_max     = c(max(cmpt_sih), max(cmpt_cnes)),
    n_competencias      = c(length(cmpt_sih), length(cmpt_cnes)),
    n_linhas            = c(nrow(df_sih_salvar), nrow(df_cnes_salvar)),
    n_colunas           = c(ncol(df_sih_salvar), ncol(df_cnes_salvar)),
    tamanho_bytes       = c(file.info(caminho_sih)$size, file.info(caminho_cnes)$size),
    sha256              = c(hash_sih, hash_cnes),
    versao_microdatasus = as.character(packageVersion("microdatasus")),
    versao_arrow        = as.character(packageVersion("arrow")),
    extraido_utc        = ts_utc
  )

  caminho_manifesto <- file.path(config$dir_saida, "manifesto_ingestao_sha256.csv")
  utils::write.csv(manifesto, file = caminho_manifesto, row.names = FALSE)

  # Formato padrão verificável via `cd dados && sha256sum -c checksums_sha256.txt`
  linhas_sha <- sprintf("%s  %s", manifesto$sha256, manifesto$arquivo)
  writeLines(linhas_sha, con = file.path(config$dir_saida, "checksums_sha256.txt"))

  message("[4/4] Ingestão concluída e verificada com sucesso.")
  print(manifesto)
  invisible(manifesto)
}

# ==============================================================================
# 4. AUXILIAR DE ISOLAMENTO EXPERIMENTAL (BRAÇO A)
# Copia APENAS os dois Parquets brutos para uma pasta externa limpa (sem scripts,
# sem protocolo e sem gabarito) e verifica integridade por SHA-256.
# ==============================================================================
preparar_workspace_isolado_braco_a <- function(dir_destino_externo,
                                               config = CONFIG_INGESTAO) {
  dir_data <- file.path(dir_destino_externo, "data")
  dir_out  <- file.path(dir_destino_externo, "outputs")
  dir.create(dir_data, recursive = TRUE, showWarnings = FALSE)
  dir.create(dir_out,  recursive = TRUE, showWarnings = FALSE)

  arquivos <- c(config$arquivo_sih, config$arquivo_cnes)
  for (arq in arquivos) {
    origem  <- file.path(config$dir_saida, arq)
    destino <- file.path(dir_data, arq)
    if (!file.exists(origem)) {
      stop(sprintf("Arquivo de origem não encontrado: %s. Execute ingerir_bases_datasus() primeiro.", origem))
    }
    ok_cp <- file.copy(origem, destino, overwrite = TRUE)
    if (!ok_cp) stop(sprintf("Falha ao copiar %s para %s.", origem, destino))

    h_orig <- calcular_sha256_arquivo(origem)
    h_dest <- calcular_sha256_arquivo(destino)
    if (!identical(h_orig, h_dest)) {
      stop(sprintf("Divergência de SHA-256 após cópia de %s!", arq))
    }
  }

  message(sprintf(
    "Workspace isolado do Braço A pronto em: %s (contendo apenas data/*.parquet verificados por SHA-256).",
    normalizePath(dir_destino_externo, mustWork = FALSE)
  ))
  invisible(TRUE)
}

# ==============================================================================
# USO:
#   source("scripts/01_ingerir_dados_datasus.R")
#   manifesto <- ingerir_bases_datasus(CONFIG_INGESTAO)
#
# Se desejar incluir competências de processamento de início de 2026 (capturando
# AIHs de nov/dez-2025 faturadas no 1o trimestre de 2026):
#   cfg <- CONFIG_INGESTAO
#   cfg$ano_cmpt_fim <- 2026L
#   cfg$mes_cmpt_fim <- 3L
#   manifesto <- ingerir_bases_datasus(cfg)
# ==============================================================================
