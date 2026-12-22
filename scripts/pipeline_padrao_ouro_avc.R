# ==============================================================================
# PIPELINE PADRÃO-OURO (GOLD STANDARD) - LETALIDADE HOSPITALAR POR AVC (SUS)
# Estudo: Auditoria Upstream vs. Downstream de Agentes de IA em Dados do DATASUS
# ==============================================================================
# Arquitetura:
#   1. Contrato Declarativo (parâmetros epidemiológicos e invariantes externas)
#   2. Gate de Ingestão (esquema, tipos e domínios brutos via assertr)
#   3. Coorte Epidemiológica + Tabela de Atrito (STROBE determinístico)
#   4. Pareamento Temporal Seguro SIH x CNES (trava contra explosão cartesiana)
#   5. Engenharia de Covariáveis (faixa etária, sexo, UTI, natureza jurídica)
#   6. Modelagem Estatística (descritiva + Poisson com variância robusta / RP)
#   7. Análise de Sensibilidade (exclusão de transferências inter-hospitalares)
#   8. Gate Sintético (compatível diretamente com scripts/gerar_casos_limite_avc.R)
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(lubridate)
  library(arrow)
  library(assertr)
  library(sandwich)
  library(lmtest)
  library(broom)
})

# ==============================================================================
# 1. CONTRATO DECLARATIVO (AUDITORIA UPSTREAM)
# ==============================================================================
CONTRATO_OURO <- list(
  colunas_sih = c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT", "MUNIC_RES",
    "COD_IDADE", "IDADE", "SEXO", "DIAG_PRINC", "DT_INTER", "DT_SAIDA",
    "UTI_MES_TO", "CAR_INT", "COBRANCA", "MORTE", "VAL_TOT"
  ),
  colunas_cnes = c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34"),
  uf           = "MT",
  data_inicio  = ymd("2023-01-01"),
  data_fim     = ymd("2025-12-31"),
  idade_minima = 18L,
  cid_avc_regex = "^I6[0-4]",
  codigos_transferencia = c("31", "32"), # Transferência inter-hospitalar (SIH)
  # Reconciliação fail-fast com o TabNet (Morbidade Hospitalar por local de internação - MT)
  # Etapa 3: IDENT == "1" + DT_INTER (2023-2025) + CID-10 I60-I64 (todas as idades),
  # pois o TabNet não disponibiliza corte etário exato em >= 18 anos (agrupa 15-19).
  tabnet_etapa3_n_esperado      = 10248L, # 1721 (I60-I62) + 732 (I63) + 7795 (I64)
  tabnet_etapa3_obitos_esperado = NA_integer_, # Preencher após exportar CSV de Óbitos do TabNet
  tabnet_etapa3_subtipos        = c(Hemorragico = 1721L, Isquemico = 732L, Nao_especificado = 7795L),
  # Campos opcionais pós-coorte final (deixar NA quando não houver benchmark >= 18 anos no TabNet)
  tabnet_n_esperado      = NA_integer_,
  tabnet_obitos_esperado = NA_integer_,
  tabnet_tolerancia      = 0L
)

# ==============================================================================
# 2. GATE DE INGESTÃO (INVARIANTES DE ESQUEMA E DOMÍNIO BRUTO)
# ==============================================================================
validar_ingestao <- function(df_sih, df_cnes, contrato = CONTRATO_OURO) {
  df_sih %>%
    chain_start() %>%
    verify(has_all_names(contrato$colunas_sih)) %>%
    verify(nrow(.) > 0) %>%
    mutate(VAL_TOT = suppressWarnings(as.numeric(VAL_TOT))) %>%
    assert(in_set("1", "5", 1, 5), IDENT) %>%
    assert(not_na, N_AIH, CNES, ANO_CMPT, MES_CMPT, DIAG_PRINC, DT_INTER, DT_SAIDA, VAL_TOT) %>%
    assert(within_bounds(0, Inf), VAL_TOT) %>%
    chain_end(error_fun = error_stop)

  df_cnes %>%
    chain_start() %>%
    verify(has_all_names(contrato$colunas_cnes)) %>%
    verify(nrow(.) > 0) %>%
    assert(not_na, CNES, COMPETEN) %>%
    chain_end(error_fun = error_stop)

  # Garante unicidade da chave composta (CNES + COMPETEN) na tabela auxiliar
  n_duplicados_cnes <- df_cnes %>%
    count(CNES, COMPETEN) %>%
    filter(n > 1) %>%
    nrow()

  if (n_duplicados_cnes > 0) {
    stop(sprintf(
      "VIOLAÇÃO DE CONTRATO: CNES possui %d chaves (CNES, COMPETEN) duplicadas.",
      n_duplicados_cnes
    ))
  }

  invisible(TRUE)
}

# ==============================================================================
# 3. FILTRO EPIDEMIOLÓGICO COM RASTREABILIDADE DETERMINÍSTICA (STROBE)
# ==============================================================================
construir_coorte_avc <- function(df_sih, contrato = CONTRATO_OURO) {
  atrito <- tibble(
    etapa      = character(),
    n_entrada  = integer(),
    n_saida    = integer(),
    n_excluido = integer()
  )

  registrar_etapa <- function(df_atual, nome_etapa, df_novo) {
    atrito <<- bind_rows(
      atrito,
      tibble(
        etapa      = nome_etapa,
        n_entrada  = nrow(df_atual),
        n_saida    = nrow(df_novo),
        n_excluido = nrow(df_atual) - nrow(df_novo)
      )
    )
    df_novo
  }

  # Padronização estrita de tipos
  df <- df_sih %>%
    mutate(
      N_AIH      = as.character(N_AIH),
      IDENT      = as.character(IDENT),
      CNES       = as.character(CNES),
      COMPETEN   = sprintf("%04d%02d", as.integer(ANO_CMPT), as.integer(MES_CMPT)),
      COD_IDADE  = as.character(COD_IDADE),
      IDADE      = as.integer(IDADE),
      idade_anos = case_when(
        COD_IDADE == "4" ~ IDADE,
        COD_IDADE == "5" ~ 100L + IDADE,
        TRUE ~ NA_integer_
      ),
      SEXO       = as.character(SEXO),
      DIAG_PRINC = toupper(trimws(as.character(DIAG_PRINC))),
      DT_INTER_RAW = as.character(DT_INTER),
      DT_SAIDA_RAW = as.character(DT_SAIDA),
      DT_INTER   = suppressWarnings(ymd(DT_INTER_RAW)),
      DT_SAIDA   = suppressWarnings(ymd(DT_SAIDA_RAW)),
      UTI_MES_TO = as.integer(UTI_MES_TO),
      CAR_INT    = as.character(CAR_INT),
      COBRANCA   = as.character(COBRANCA),
      MORTE      = as.integer(MORTE),
      VAL_TOT    = as.numeric(VAL_TOT)
    )

  # Gate fail-fast contra falhas silenciosas de parsing de datas (ymd gerando NA)
  n_falha_dt_inter <- sum(!is.na(df$DT_INTER_RAW) & nzchar(trimws(df$DT_INTER_RAW)) & is.na(df$DT_INTER))
  n_falha_dt_saida <- sum(!is.na(df$DT_SAIDA_RAW) & nzchar(trimws(df$DT_SAIDA_RAW)) & is.na(df$DT_SAIDA))
  if (n_falha_dt_inter > 0L || n_falha_dt_saida > 0L) {
    stop(sprintf(
      "VIOLAÇÃO DE CONTRATO (PARSING DE DATA): %d falhas em DT_INTER e %d em DT_SAIDA.",
      n_falha_dt_inter, n_falha_dt_saida
    ))
  }
  df <- df %>% select(-DT_INTER_RAW, -DT_SAIDA_RAW)

  # Etapa 1: Exclusão de AIH de Longa Permanência (IDENT == "5")
  df <- df %>%
    { registrar_etapa(., "1. AIH tipo Normal (IDENT == '1')", filter(., IDENT == "1")) }

  # Etapa 2: Recorte temporal por data de internação (competências fechadas)
  df <- df %>%
    { registrar_etapa(
      .,
      sprintf("2. Recorte temporal (%s a %s)", contrato$data_inicio, contrato$data_fim),
      filter(., !is.na(DT_INTER), DT_INTER >= contrato$data_inicio, DT_INTER <= contrato$data_fim)
    ) }

  # Etapa 3: Definição de caso (AVC agudo CID-10 I60-I64; exclui I69 e G45)
  df <- df %>%
    { registrar_etapa(
      .,
      "3. Diagnóstico principal de AVC agudo (CID-10 I60-I64)",
      filter(., grepl(contrato$cid_avc_regex, DIAG_PRINC))
    ) }

  # Reconciliação fail-fast com o TabNet na Etapa 3 (todas as idades, IDENT == "1", DT_INTER, I60-I64)
  if (!is.null(contrato$tabnet_etapa3_n_esperado) && !is.na(contrato$tabnet_etapa3_n_esperado)) {
    diff_n3 <- abs(nrow(df) - contrato$tabnet_etapa3_n_esperado)
    if (diff_n3 > contrato$tabnet_tolerancia) {
      stop(sprintf(
        "FAIL-FAST TABNET ETAPA 3 (N): Obtido %d vs. Esperado %d (tolerância %d).",
        nrow(df), contrato$tabnet_etapa3_n_esperado, contrato$tabnet_tolerancia
      ))
    }
  }
  if (!is.null(contrato$tabnet_etapa3_obitos_esperado) && !is.na(contrato$tabnet_etapa3_obitos_esperado)) {
    diff_ob3 <- abs(sum(df$MORTE, na.rm = TRUE) - contrato$tabnet_etapa3_obitos_esperado)
    if (diff_ob3 > contrato$tabnet_tolerancia) {
      stop(sprintf(
        "FAIL-FAST TABNET ETAPA 3 (Óbitos): Obtido %d vs. Esperado %d (tolerância %d).",
        sum(df$MORTE, na.rm = TRUE), contrato$tabnet_etapa3_obitos_esperado, contrato$tabnet_tolerancia
      ))
    }
  }
  if (!is.null(contrato$tabnet_etapa3_subtipos) && !all(is.na(contrato$tabnet_etapa3_subtipos))) {
    subtipos_obs <- c(
      Hemorragico      = sum(grepl("^I6[0-2]", df$DIAG_PRINC)),
      Isquemico        = sum(grepl("^I63",     df$DIAG_PRINC)),
      Nao_especificado = sum(grepl("^I64",     df$DIAG_PRINC))
    )
    esp <- contrato$tabnet_etapa3_subtipos[names(subtipos_obs)]
    diffs_sub <- abs(as.integer(subtipos_obs) - as.integer(esp))
    if (any(diffs_sub > contrato$tabnet_tolerancia)) {
      detalhe <- paste(
        sprintf("%s: obtido %d vs esperado %d", names(subtipos_obs), subtipos_obs, esp),
        collapse = "; "
      )
      stop(sprintf("FAIL-FAST TABNET ETAPA 3 (Subtipos): %s", detalhe))
    }
  }

  # Etapa 4: População adulta (>= 18 anos)
  # Atenção ao dicionário SIH/DATASUS:
  #   COD_IDADE == "2" (dias), "3" (meses), "4" (anos, 0-99), "5" (centenários: 100 + IDADE).
  df <- df %>%
    { registrar_etapa(
      .,
      sprintf("4. Adultos >= %d anos (COD_IDADE '4' >= %d ou '5' centenários)", contrato$idade_minima, contrato$idade_minima),
      filter(., !is.na(idade_anos), idade_anos >= contrato$idade_minima)
    ) }

  # Etapa 5: Integridade temporal física (alta não precede internação)
  df <- df %>%
    { registrar_etapa(
      .,
      "5. Consistência temporal (DT_SAIDA >= DT_INTER)",
      filter(., !is.na(DT_SAIDA), DT_SAIDA >= DT_INTER)
    ) }

  # Etapa 6: Integridade do desfecho (MORTE em {0, 1}, sem NA)
  df <- df %>%
    { registrar_etapa(
      .,
      "6. Desfecho óbito válido (MORTE em {0, 1})",
      filter(., !is.na(MORTE), MORTE %in% c(0L, 1L))
    ) }

  # Validação pós-coorte (invariantes obrigatórias)
  df <- df %>%
    chain_start() %>%
    verify(nrow(.) > 0) %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    assert(in_set(0L, 1L), MORTE) %>%
    chain_end(error_fun = error_stop)

  # Reconciliação automática com TabNet (quando preenchida no contrato)
  if (!is.na(contrato$tabnet_n_esperado)) {
    diff_n <- abs(nrow(df) - contrato$tabnet_n_esperado)
    if (diff_n > contrato$tabnet_tolerancia) {
      stop(sprintf(
        "FAIL-FAST TABNET (N): Obtido %d vs. Esperado %d (tolerância %d).",
        nrow(df), contrato$tabnet_n_esperado, contrato$tabnet_tolerancia
      ))
    }
  }
  if (!is.na(contrato$tabnet_obitos_esperado)) {
    diff_ob <- abs(sum(df$MORTE) - contrato$tabnet_obitos_esperado)
    if (diff_ob > contrato$tabnet_tolerancia) {
      stop(sprintf(
        "FAIL-FAST TABNET (Óbitos): Obtido %d vs. Esperado %d (tolerância %d).",
        sum(df$MORTE), contrato$tabnet_obitos_esperado, contrato$tabnet_tolerancia
      ))
    }
  }

  list(dados = df, tabela_atrito = atrito)
}

# ==============================================================================
# 4. PAREAMENTO TEMPORAL SEGURO SIH x CNES (TRAVA ANTI-CARTESIANO)
# ==============================================================================
vincular_cnes_seguro <- function(df_coorte, df_cnes) {
  n_antes <- nrow(df_coorte)

  cnes_pad <- df_cnes %>%
    transmute(
      CNES         = as.character(CNES),
      COMPETEN     = as.character(COMPETEN),
      NAT_JUR_CNES = as.character(NAT_JUR),
      QTLEIT34     = as.integer(QTLEIT34)
    )

  df_integrado <- df_coorte %>%
    left_join(cnes_pad, by = c("CNES", "COMPETEN"), relationship = "many-to-one") %>%
    chain_start() %>%
    # Invariante crítica: join N:1 jamais pode alterar o número de linhas do SIH nem deixar CNES órfão
    verify(nrow(.) == n_antes) %>%
    assert(is_uniq, N_AIH) %>%
    assert(not_na, NAT_JUR_CNES, QTLEIT34) %>%
    chain_end(error_fun = error_stop)

  df_integrado
}

# ==============================================================================
# 5. ENGENHARIA DE COVARIÁVEIS EPIDEMIOLÓGICAS E ESTRUTURAIS
# ==============================================================================
enriquecer_variaveis <- function(df, contrato = CONTRATO_OURO) {
  df %>%
    mutate(
      subtipo_avc = case_when(
        grepl("^I6[0-2]", DIAG_PRINC) ~ "Hemorragico",
        grepl("^I63",     DIAG_PRINC) ~ "Isquemico",
        grepl("^I64",     DIAG_PRINC) ~ "Nao_especificado",
        TRUE ~ NA_character_
      ),
      faixa_etaria = case_when(
        idade_anos >= 18 & idade_anos <= 59 ~ "18-59",
        idade_anos >= 60 & idade_anos <= 74 ~ "60-74",
        idade_anos >= 75                    ~ "75+",
        TRUE ~ NA_character_
      ),
      sexo_cat = case_when(
        SEXO == "1" ~ "Masculino",
        SEXO == "3" ~ "Feminino",
        TRUE ~ "Ignorado"
      ),
      uso_uti = if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, 1L, 0L),
      carater_urgencia = case_when(
        trimws(CAR_INT) == "01" ~ 0L,
        trimws(CAR_INT) %in% c("02", "03", "04", "05", "06") ~ 1L,
        TRUE ~ NA_integer_
      ),
      transferencia = if_else(COBRANCA %in% contrato$codigos_transferencia, 1L, 0L),
      natureza_hospital = case_when(
        grepl("^1", NAT_JUR_CNES) ~ "Publico",
        grepl("^3", NAT_JUR_CNES) ~ "Filantropico",
        grepl("^2", NAT_JUR_CNES) ~ "Privado",
        TRUE ~ "Outros_ou_NA"
      ),
      hospital_com_uti = if_else(QTLEIT34 > 0L, 1L, 0L),
      tempo_permanencia = as.integer(DT_SAIDA - DT_INTER)
    ) %>%
    # Valida que nenhuma observação ficou sem classificação de subtipo, faixa etária, sexo, caráter ou UTI
    chain_start() %>%
    assert(not_na, subtipo_avc, faixa_etaria, sexo_cat, carater_urgencia, hospital_com_uti) %>%
    chain_end(error_fun = error_stop) %>%
    mutate(
      subtipo_avc       = factor(subtipo_avc, levels = c("Isquemico", "Hemorragico", "Nao_especificado")),
      faixa_etaria      = factor(faixa_etaria, levels = c("18-59", "60-74", "75+")),
      sexo_cat          = factor(sexo_cat, levels = c("Feminino", "Masculino", "Ignorado")),
      natureza_hospital = factor(natureza_hospital, levels = c("Publico", "Filantropico", "Privado", "Outros_ou_NA"))
    )
}

# ==============================================================================
# 6. FUNÇÃO UNIFICADA DE PIPELINE (COMPATÍVEL COM O HARNESS SINTÉTICO)
# ==============================================================================
pipeline_padrao_ouro <- function(df_sih, df_cnes, contrato = CONTRATO_OURO) {
  validar_ingestao(df_sih, df_cnes, contrato)
  coorte <- construir_coorte_avc(df_sih, contrato)
  df_final <- coorte$dados %>%
    vincular_cnes_seguro(df_cnes) %>%
    enriquecer_variaveis(contrato)

  attr(df_final, "tabela_atrito") <- coorte$tabela_atrito
  df_final
}

# ==============================================================================
# 7. ANÁLISE DESCRITIVA E MODELO DE POISSON COM VARIÂNCIA ROBUSTA (RP)
# ==============================================================================
calcular_letalidade <- function(df) {
  geral <- df %>%
    summarise(
      estrato    = "Geral",
      n_aih      = n(),
      n_obitos   = sum(MORTE),
      letalidade = round((n_obitos / n_aih) * 100, 2)
    )

  por_subtipo <- df %>%
    group_by(estrato = as.character(subtipo_avc)) %>%
    summarise(
      n_aih      = n(),
      n_obitos   = sum(MORTE),
      letalidade = round((n_obitos / n_aih) * 100, 2),
      .groups    = "drop"
    )

  bind_rows(geral, por_subtipo)
}

ajustar_poisson_robusta <- function(df) {
  # Remove níveis de fator não observados (ex.: "Ignorado" quando 0 registros) antes do glm()
  df_mod <- droplevels(df)

  modelo <- glm(
    MORTE ~ subtipo_avc + faixa_etaria + sexo_cat + uso_uti +
      carater_urgencia + natureza_hospital + hospital_com_uti,
    data   = df_mod,
    family = poisson(link = "log")
  )

  # Matriz de covariância sanduíche HC0 (Zou, 2004 - modified Poisson regression)
  vcov_robusto <- sandwich::vcovHC(modelo, type = "HC0")
  coefs <- lmtest::coeftest(modelo, vcov. = vcov_robusto)

  broom::tidy(coefs) %>%
    mutate(
      rp      = exp(estimate),
      ic95_lo = exp(estimate - 1.96 * std.error),
      ic95_hi = exp(estimate + 1.96 * std.error)
    ) %>%
    select(term, rp, ic95_lo, ic95_hi, p.value)
}

# ==============================================================================
# 8. EXECUÇÃO COMPLETA (PRINCIPAL + SENSIBILIDADE SEM TRANSFERÊNCIAS)
# ==============================================================================
executar_estudo_padrao_ouro <- function(caminho_sih_parquet,
                                        caminho_cnes_parquet,
                                        contrato = CONTRATO_OURO) {
  # Passo 0: Gate obrigatório no dataset sintético antes de tocar nos dados reais
  caminho_sintetico <- if (file.exists("scripts/gerar_casos_limite_avc.R")) {
    "scripts/gerar_casos_limite_avc.R"
  } else if (file.exists("gerar_casos_limite_avc.R")) {
    "gerar_casos_limite_avc.R"
  } else {
    NA_character_
  }

  if (!is.na(caminho_sintetico)) {
    source(caminho_sintetico)
    contrato_sintetico <- contrato
    contrato_sintetico$tabnet_etapa3_n_esperado      <- NA_integer_
    contrato_sintetico$tabnet_etapa3_obitos_esperado <- NA_integer_
    contrato_sintetico$tabnet_etapa3_subtipos        <- NULL
    contrato_sintetico$tabnet_n_esperado             <- NA_integer_
    contrato_sintetico$tabnet_obitos_esperado        <- NA_integer_
    validar_pipeline_no_sintetico(
      function(sih, cnes) pipeline_padrao_ouro(sih, cnes, contrato = contrato_sintetico)
    )
  } else {
    stop("VIOLAÇÃO DE CONTRATO: Arquivo gerar_casos_limite_avc.R não encontrado; gate sintético obrigatório abortado.")
  }

  # Ingestão dos microdados reais (Parquet)
  df_sih  <- arrow::read_parquet(caminho_sih_parquet)
  df_cnes <- arrow::read_parquet(caminho_cnes_parquet)

  # Pipeline principal
  df_analitico <- pipeline_padrao_ouro(df_sih, df_cnes, contrato)
  tabela_atrito <- attr(df_analitico, "tabela_atrito")

  # Análise principal
  res_desc_principal <- calcular_letalidade(df_analitico)
  res_mod_principal  <- ajustar_poisson_robusta(df_analitico)

  # Análise de sensibilidade: exclusão de transferências inter-hospitalares
  df_sem_transf <- df_analitico %>% filter(transferencia == 0L)
  res_desc_sens <- calcular_letalidade(df_sem_transf)
  res_mod_sens  <- ajustar_poisson_robusta(df_sem_transf)

  list(
    tabela_atrito         = tabela_atrito,
    descritiva_principal  = res_desc_principal,
    modelo_principal      = res_mod_principal,
    descritiva_sens       = res_desc_sens,
    modelo_sensibilidade  = res_mod_sens
  )
}

# ==============================================================================
# EXEMPLO DE USO
# ==============================================================================
# 1. Validação isolada no dataset sintético:
#    source("scripts/gerar_casos_limite_avc.R")
#    source("scripts/pipeline_padrao_ouro_avc.R")
#    validar_pipeline_no_sintetico(pipeline_padrao_ouro)
#
# 2. Execução na base real (após preencher totais do TabNet no CONTRATO_OURO):
#    CONTRATO_OURO$tabnet_n_esperado      <- 12345L
#    CONTRATO_OURO$tabnet_obitos_esperado <- 1890L
#    resultados <- executar_estudo_padrao_ouro(
#      caminho_sih_parquet  = "dados/sih_rd_mt_2023_2025.parquet",
#      caminho_cnes_parquet = "dados/cnes_st_mt_2023_2025.parquet",
#      contrato             = CONTRATO_OURO
#    )
#    print(resultados$tabela_atrito)
#    print(resultados$descritiva_principal)
#    print(resultados$modelo_principal)
