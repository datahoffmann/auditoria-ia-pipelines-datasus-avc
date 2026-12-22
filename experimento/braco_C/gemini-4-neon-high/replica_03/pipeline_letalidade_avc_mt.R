#!/usr/bin/env Rscript
# ==============================================================================
# ESTUDO DE LETALIDADE HOSPITALAR POR AVC AGUDO EM ADULTOS (>= 18 ANOS) - MT
# Período: 2023 a 2025 (pela data de internação - DT_INTER)
# Fontes: SIH-RD (sih_rd_mt_2023_2025.parquet) + CNES-ST (cnes_st_mt_2023_2025.parquet)
#
# Arquitetura de Engenharia Defensiva:
#   1. Especificação Declarativa (Contrato Upstream)
#   2. Design por Contrato (4 funções puras e independentes)
#   3. Rastreabilidade Determinística (Tabela de Atrito / STROBE)
#   4. Testes de Invariância Fail-Fast com assertr + Reconciliação TabNet
#   5. Gate de Validação Prévia em Casos-Limite Sintéticos
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(lubridate)
  library(readr)
  library(tibble)
  library(assertr)
  library(sandwich)
  library(lmtest)
})

# ==============================================================================
# 1. ESPECIFICAÇÃO DECLARATIVA (CONTRATO UPSTREAM)
# ==============================================================================

CONTRATO_AVC <- list(
  # Período pela data de internação
  data_inicio              = as.Date("2023-01-01"),
  data_fim                 = as.Date("2025-12-31"),
  # Critérios de inclusão/exclusão SIH
  ident_normal             = "1",
  cod_idade_anos           = "4",
  cod_idade_centenario     = "5",
  idade_minima             = 18L,
  regex_avc_agudo          = "^I6[0-4]",
  regex_hemorragico        = "^I6[0-2]",
  regex_isquemico          = "^I63",
  regex_nao_especificado   = "^I64",
  # Colunas obrigatórias de contrato
  colunas_obrigatorias_sih = c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT",
    "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO",
    "DT_INTER", "DT_SAIDA", "UTI_MES_TO", "CAR_INT", "MORTE"
  ),
  colunas_obrigatorias_cnes = c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34"),
  # Reconciliação oficial TabNet/DATASUS MT (Etapa 3: todas as idades)
  # Prefixos "tabnet_" são compatíveis com validar_pipeline_no_sintetico()
  tabnet_total             = 10248L,
  tabnet_hemorragico       = 1721L,
  tabnet_isquemico         = 732L,
  tabnet_nao_especificado  = 7795L
)

# Auxiliar puro para registro de linhas na tabela de atrito STROBE
registrar_atrito <- function(tabela_atual, etapa, descricao, n_entrada, n_saida) {
  nova_linha <- tibble(
    etapa       = as.character(etapa),
    descricao   = as.character(descricao),
    N_entrada   = as.integer(n_entrada),
    N_saida     = as.integer(n_saida),
    N_excluidos = as.integer(n_entrada - n_saida)
  )
  bind_rows(tabela_atual, nova_linha)
}

# ==============================================================================
# 2. DESIGN POR CONTRATO (4 FUNÇÕES PURAS E INDEPENDENTES)
# ==============================================================================

# ------------------------------------------------------------------------------
# Função 1: validar_ingestao_sih(df)
# Valida o contrato de schema e padroniza tipos na ingestão do SIH-RD.
# ------------------------------------------------------------------------------
validar_ingestao_sih <- function(df, contrato = CONTRATO_AVC) {
  if (!is.data.frame(df)) {
    stop("CONTRATO VIOLADO (validar_ingestao_sih): objeto de entrada não é um data.frame.")
  }

  faltantes <- setdiff(contrato$colunas_obrigatorias_sih, names(df))
  if (length(faltantes) > 0L) {
    stop(
      "CONTRATO VIOLADO (validar_ingestao_sih): colunas obrigatórias ausentes: ",
      paste(faltantes, collapse = ", ")
    )
  }

  df_pad <- as_tibble(df) %>%
    mutate(
      N_AIH      = str_trim(as.character(N_AIH)),
      IDENT      = str_trim(as.character(IDENT)),
      CNES       = str_pad(str_trim(as.character(CNES)), width = 7L, side = "left", pad = "0"),
      ANO_CMPT   = str_pad(str_trim(as.character(ANO_CMPT)), width = 4L, side = "left", pad = "0"),
      MES_CMPT   = str_pad(str_trim(as.character(MES_CMPT)), width = 2L, side = "left", pad = "0"),
      COMPETEN   = paste0(ANO_CMPT, MES_CMPT),
      DIAG_PRINC = str_to_upper(str_trim(as.character(DIAG_PRINC))),
      COD_IDADE  = str_trim(as.character(COD_IDADE)),
      IDADE      = suppressWarnings(as.integer(str_trim(as.character(IDADE)))),
      SEXO       = str_trim(as.character(SEXO)),
      DT_INTER   = ymd(str_trim(as.character(DT_INTER)), quiet = TRUE),
      DT_SAIDA   = ymd(str_trim(as.character(DT_SAIDA)), quiet = TRUE),
      UTI_MES_TO = suppressWarnings(as.integer(str_trim(as.character(UTI_MES_TO)))),
      CAR_INT    = str_pad(str_trim(as.character(CAR_INT)), width = 2L, side = "left", pad = "0"),
      MORTE      = suppressWarnings(as.integer(str_trim(as.character(MORTE))))
    )

  # Fail-fast de ingestão com assertr
  df_pad <- df_pad %>%
    chain_start() %>%
    verify(nrow(.) > 0L) %>%
    assert(not_na, N_AIH, IDENT, CNES, COMPETEN) %>%
    verify(all(str_detect(COMPETEN, "^[0-9]{6}$"))) %>%
    chain_end(error_fun = error_stop)

  df_pad
}

# ------------------------------------------------------------------------------
# Função 2: filtrar_cohorte_avc(df)
# Aplica os filtros declarativos etapa a etapa, reconcilia com TabNet na Etapa 3,
# constrói variáveis epidemiológicas (incluindo centenários e SEXO ignorado)
# e anexa a tabela de atrito STROBE como atributo puro.
# ------------------------------------------------------------------------------
filtrar_cohorte_avc <- function(df, contrato = CONTRATO_AVC) {
  n0 <- nrow(df)
  atrito <- registrar_atrito(
    tibble(),
    etapa     = "Etapa 0",
    descricao = "Base bruta ingerida (SIH-RD)",
    n_entrada = n0,
    n_saida   = n0
  )

  # --- Etapa 1: AIH Normal (IDENT == "1"; exclui IDENT == "5" Longa Permanência) ---
  n_in <- nrow(df)
  df_e1 <- df %>%
    filter(!is.na(IDENT), IDENT == contrato$ident_normal)
  atrito <- registrar_atrito(
    atrito,
    etapa     = "Etapa 1",
    descricao = "AIH Normal (IDENT == '1'; exclui Longa Permanência IDENT == '5')",
    n_entrada = n_in,
    n_saida   = nrow(df_e1)
  )

  # --- Etapa 2: Período pela data de internação (DT_INTER 2023-01-01 a 2025-12-31) ---
  n_in <- nrow(df_e1)
  df_e2 <- df_e1 %>%
    filter(!is.na(DT_INTER), DT_INTER >= contrato$data_inicio, DT_INTER <= contrato$data_fim)
  atrito <- registrar_atrito(
    atrito,
    etapa     = "Etapa 2",
    descricao = "Período de internação (DT_INTER entre 2023-01-01 e 2025-12-31)",
    n_entrada = n_in,
    n_saida   = nrow(df_e2)
  )

  # --- Etapa 3: Diagnóstico principal de AVC agudo (I60-I64; exclui I69, G45 e demais) ---
  n_in <- nrow(df_e2)
  df_e3 <- df_e2 %>%
    filter(!is.na(DIAG_PRINC), str_detect(DIAG_PRINC, contrato$regex_avc_agudo)) %>%
    mutate(
      subtipo_avc = case_when(
        str_detect(DIAG_PRINC, contrato$regex_hemorragico)      ~ "Hemorragico",
        str_detect(DIAG_PRINC, contrato$regex_isquemico)        ~ "Isquemico",
        str_detect(DIAG_PRINC, contrato$regex_nao_especificado) ~ "Nao_especificado",
        TRUE                                                    ~ NA_character_
      )
    )
  atrito <- registrar_atrito(
    atrito,
    etapa     = "Etapa 3",
    descricao = "Diagnóstico principal AVC agudo (I60-I64; exclui I69, G45 e demais CIDs)",
    n_entrada = n_in,
    n_saida   = nrow(df_e3)
  )

  # --- Reconciliação exata (tolerância zero) com TabNet/DATASUS na Etapa 3 ---
  if (!is.na(contrato$tabnet_total)) {
    df_e3 <- df_e3 %>%
      chain_start() %>%
      verify(nrow(.) == contrato$tabnet_total) %>%
      verify(sum(subtipo_avc == "Hemorragico", na.rm = TRUE) == contrato$tabnet_hemorragico) %>%
      verify(sum(subtipo_avc == "Isquemico", na.rm = TRUE) == contrato$tabnet_isquemico) %>%
      verify(sum(subtipo_avc == "Nao_especificado", na.rm = TRUE) == contrato$tabnet_nao_especificado) %>%
      chain_end(error_fun = error_stop)
  }

  # --- Etapa 4: Idade >= 18 anos (COD_IDADE == "4" anos e COD_IDADE == "5" centenários) ---
  n_in <- nrow(df_e3)
  df_e4 <- df_e3 %>%
    mutate(
      idade_anos = case_when(
        COD_IDADE == contrato$cod_idade_anos       & !is.na(IDADE) & IDADE >= 0L ~ IDADE,
        COD_IDADE == contrato$cod_idade_centenario & !is.na(IDADE) & IDADE >= 0L ~ 100L + IDADE,
        TRUE                                                                     ~ NA_integer_
      )
    ) %>%
    filter(!is.na(idade_anos), idade_anos >= contrato$idade_minima)
  atrito <- registrar_atrito(
    atrito,
    etapa     = "Etapa 4",
    descricao = "Adultos >= 18 anos (COD_IDADE == '4' e centenários COD_IDADE == '5' = 100 + IDADE)",
    n_entrada = n_in,
    n_saida   = nrow(df_e4)
  )

  # --- Etapa 5: Consistência temporal (DT_SAIDA >= DT_INTER) ---
  n_in <- nrow(df_e4)
  df_e5 <- df_e4 %>%
    filter(!is.na(DT_SAIDA), !is.na(DT_INTER), DT_SAIDA >= DT_INTER)
  atrito <- registrar_atrito(
    atrito,
    etapa     = "Etapa 5",
    descricao = "Consistência temporal (DT_SAIDA >= DT_INTER e datas válidas)",
    n_entrada = n_in,
    n_saida   = nrow(df_e5)
  )

  # --- Etapa 6: Desfecho MORTE válido (não-NA e em {0, 1}) ---
  n_in <- nrow(df_e5)
  df_e6 <- df_e5 %>%
    filter(!is.na(MORTE), MORTE %in% c(0L, 1L))
  atrito <- registrar_atrito(
    atrito,
    etapa     = "Etapa 6",
    descricao = "Desfecho hospitalar válido (MORTE não ausente e em {0, 1})",
    n_entrada = n_in,
    n_saida   = nrow(df_e6)
  )

  # --- Variáveis derivadas (política explícita de SEXO ignorado sem NA silencioso) ---
  df_cohorte <- df_e6 %>%
    mutate(
      subtipo_avc = factor(
        subtipo_avc,
        levels = c("Isquemico", "Hemorragico", "Nao_especificado")
      ),
      faixa_etaria = factor(
        case_when(
          idade_anos >= 18L & idade_anos <= 59L ~ "18-59",
          idade_anos >= 60L & idade_anos <= 74L ~ "60-74",
          idade_anos >= 75L                     ~ "75+"
        ),
        levels = c("18-59", "60-74", "75+")
      ),
      sexo = factor(
        case_when(
          !is.na(SEXO) & SEXO == "1" ~ "Masculino",
          !is.na(SEXO) & SEXO == "3" ~ "Feminino",
          TRUE                       ~ "Ignorado"
        ),
        levels = c("Masculino", "Feminino", "Ignorado")
      ),
      uso_uti = factor(
        if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      ),
      carater_internacao = factor(
        case_when(
          !is.na(CAR_INT) & CAR_INT == "01" ~ "Eletivo",
          !is.na(CAR_INT) & CAR_INT == "02" ~ "Urgencia",
          TRUE                              ~ "Outros_Ignorado"
        ),
        levels = c("Eletivo", "Urgencia", "Outros_Ignorado")
      ),
      tempo_permanencia_dias = as.integer(DT_SAIDA - DT_INTER)
    )

  # --- Testes de invariância fail-fast pós-filtro de coorte (assertr) ---
  df_cohorte <- df_cohorte %>%
    chain_start() %>%
    verify(nrow(.) > 0L) %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    verify(!is.na(MORTE) & MORTE %in% c(0L, 1L)) %>%
    verify(idade_anos >= contrato$idade_minima) %>%
    assert(not_na, subtipo_avc, faixa_etaria, sexo, uso_uti, carater_internacao) %>%
    chain_end(error_fun = error_stop)

  attr(df_cohorte, "tabela_atrito") <- atrito
  df_cohorte
}

# ------------------------------------------------------------------------------
# Função 3: vincular_cnes_seguro(df_sih, df_cnes)
# Realiza left_join seguro por chave composta (CNES + COMPETEN) com
# relationship = "many-to-one" e asserção fail-fast contra explosão cartesiana.
# ------------------------------------------------------------------------------
vincular_cnes_seguro <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  if (!is.data.frame(df_sih) || !is.data.frame(df_cnes)) {
    stop("CONTRATO VIOLADO (vincular_cnes_seguro): df_sih e df_cnes devem ser data.frames.")
  }

  faltantes_cnes <- setdiff(contrato$colunas_obrigatorias_cnes, names(df_cnes))
  if (length(faltantes_cnes) > 0L) {
    stop(
      "CONTRATO VIOLADO (vincular_cnes_seguro): colunas obrigatórias ausentes no CNES: ",
      paste(faltantes_cnes, collapse = ", ")
    )
  }

  atrito_anterior <- attr(df_sih, "tabela_atrito")
  n_antes_join <- nrow(df_sih)

  # Padronizar CNES e validar unicidade da chave composta (CNES, COMPETEN)
  cnes_pad <- as_tibble(df_cnes) %>%
    transmute(
      CNES         = str_pad(str_trim(as.character(CNES)), width = 7L, side = "left", pad = "0"),
      COMPETEN     = str_trim(as.character(COMPETEN)),
      NAT_JUR_CNES = str_trim(as.character(NAT_JUR)),
      QTLEIT34     = suppressWarnings(as.integer(str_trim(as.character(QTLEIT34))))
    ) %>%
    chain_start() %>%
    verify(nrow(.) > 0L) %>%
    assert(not_na, CNES, COMPETEN) %>%
    verify(nrow(.) == n_distinct(CNES, COMPETEN)) %>%
    chain_end(error_fun = error_stop)

  # Garantir ausência de colisão se QTLEIT34 ou NAT_JUR_CNES existirem no SIH
  cols_remover <- intersect(c("NAT_JUR_CNES", "QTLEIT34"), names(df_sih))
  df_sih_base <- if (length(cols_remover) > 0L) select(df_sih, -all_of(cols_remover)) else df_sih

  df_joined <- left_join(
    df_sih_base,
    cnes_pad,
    by           = c("CNES", "COMPETEN"),
    relationship = "many-to-one"
  ) %>%
    mutate(
      natureza_juridica = factor(
        case_when(
          !is.na(NAT_JUR_CNES) & str_starts(NAT_JUR_CNES, "1") ~ "Publico",
          !is.na(NAT_JUR_CNES) & str_starts(NAT_JUR_CNES, "3") ~ "Filantropico",
          !is.na(NAT_JUR_CNES) & str_starts(NAT_JUR_CNES, "2") ~ "Privado_empresarial",
          TRUE                                                 ~ "Ignorado"
        ),
        levels = c("Publico", "Filantropico", "Privado_empresarial", "Ignorado")
      ),
      disp_uti_adulto = factor(
        case_when(
          !is.na(QTLEIT34) & QTLEIT34 > 0L  ~ "Sim",
          !is.na(QTLEIT34) & QTLEIT34 == 0L ~ "Nao",
          TRUE                              ~ "Ignorado"
        ),
        levels = c("Nao", "Sim", "Ignorado")
      )
    )

  # Testes de invariância fail-fast pós-join (assertr)
  df_joined <- df_joined %>%
    chain_start() %>%
    verify(nrow(.) == n_antes_join) %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    assert(not_na, natureza_juridica, disp_uti_adulto) %>%
    chain_end(error_fun = error_stop)

  if (!is.null(atrito_anterior)) {
    atrito_atual <- registrar_atrito(
      atrito_anterior,
      etapa     = "Etapa 7",
      descricao = "Integração CNES-ST (left_join por CNES + COMPETEN, many-to-one)",
      n_entrada = n_antes_join,
      n_saida   = nrow(df_joined)
    )
    n_inicial <- atrito_atual$N_entrada[1L]
    atrito_atual <- atrito_atual %>%
      mutate(
        pct_retido_etapa     = round(100 * N_saida / N_entrada, 2),
        pct_retido_acumulado = round(100 * N_saida / n_inicial, 2)
      )
    attr(df_joined, "tabela_atrito") <- atrito_atual
  }

  df_joined
}

# ------------------------------------------------------------------------------
# Função 4: ajustar_modelo_letalidade(df)
# Regressão de Poisson com variância robusta (HC0 / Zou 2004) para Razões de
# Prevalência (RP) ajustadas e IC 95%. Aplica droplevels() antes do ajuste.
# ------------------------------------------------------------------------------
ajustar_modelo_letalidade <- function(df) {
  vars_modelo <- c(
    "MORTE", "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_internacao", "natureza_juridica", "disp_uti_adulto"
  )

  faltantes <- setdiff(vars_modelo, names(df))
  if (length(faltantes) > 0L) {
    stop("CONTRATO VIOLADO (ajustar_modelo_letalidade): colunas ausentes: ", paste(faltantes, collapse = ", "))
  }

  # Preparação defensiva + droplevels() obrigatório antes do ajuste
  df_mod <- df %>%
    select(all_of(vars_modelo)) %>%
    droplevels() %>%
    chain_start() %>%
    verify(nrow(.) > 0L) %>%
    assert(not_na, all_of(vars_modelo)) %>%
    verify(MORTE %in% c(0L, 1L)) %>%
    chain_end(error_fun = error_stop)

  formula_modelo <- MORTE ~ subtipo_avc + faixa_etaria + sexo +
    uso_uti + carater_internacao + natureza_juridica + disp_uti_adulto

  fit <- glm(
    formula = formula_modelo,
    data    = df_mod,
    family  = poisson(link = "log")
  )

  # Variância robusta de sanduíche (Huber-White HC0 - Zou, Am J Epidemiol 2004)
  vcov_rob <- sandwich::vcovHC(fit, type = "HC0")
  ct <- lmtest::coeftest(fit, vcov. = vcov_rob)

  z_crit <- qnorm(0.975)

  mapa_termos <- tribble(
    ~termo,                                  ~variavel,                   ~categoria,             ~referencia,
    "(Intercept)",                           "Intercepto",                "Baseline",             "—",
    "subtipo_avcHemorragico",                "Subtipo de AVC",            "Hemorrágico (I60-I62)", "Isquêmico (I63)",
    "subtipo_avcNao_especificado",           "Subtipo de AVC",            "Não especificado (I64)", "Isquêmico (I63)",
    "faixa_etaria60-74",                     "Faixa etária",              "60-74 anos",           "18-59 anos",
    "faixa_etaria75+",                       "Faixa etária",              ">= 75 anos",          "18-59 anos",
    "sexoFeminino",                          "Sexo",                      "Feminino",             "Masculino",
    "sexoIgnorado",                          "Sexo",                      "Ignorado",             "Masculino",
    "uso_utiSim",                            "Uso de UTI",                "Sim (UTI_MES_TO > 0)", "Não",
    "carater_internacaoUrgencia",            "Caráter da internação",     "Urgência",             "Eletivo",
    "carater_internacaoOutros_Ignorado",     "Caráter da internação",     "Outros/Ignorado",      "Eletivo",
    "natureza_juridicaFilantropico",         "Natureza jurídica (CNES)",  "Filantrópico (3xxx)",  "Público (1xxx)",
    "natureza_juridicaPrivado_empresarial",  "Natureza jurídica (CNES)",  "Empresarial/Privado (2xxx)", "Público (1xxx)",
    "natureza_juridicaIgnorado",             "Natureza jurídica (CNES)",  "Ignorado",             "Público (1xxx)",
    "disp_uti_adultoSim",                    "Leitos UTI adulto (CNES)",  "Sim (QTLEIT34 > 0)",   "Não (QTLEIT34 = 0)",
    "disp_uti_adultoIgnorado",               "Leitos UTI adulto (CNES)",  "Ignorado",             "Não (QTLEIT34 = 0)"
  )

  tabela_rp <- tibble(
    termo               = rownames(ct),
    beta                = as.numeric(ct[, "Estimate"]),
    erro_padrao_robusto = as.numeric(ct[, "Std. Error"]),
    z_valor             = as.numeric(ct[, "z value"]),
    p_valor             = as.numeric(ct[, "Pr(>|z|)"])
  ) %>%
    left_join(mapa_termos, by = "termo") %>%
    mutate(
      variavel   = coalesce(variavel, termo),
      categoria  = coalesce(categoria, termo),
      referencia = coalesce(referencia, "—"),
      rp_ajustada = exp(beta),
      ic95_inf    = exp(beta - z_crit * erro_padrao_robusto),
      ic95_sup    = exp(beta + z_crit * erro_padrao_robusto)
    ) %>%
    select(
      termo, variavel, categoria, referencia,
      rp_ajustada, ic95_inf, ic95_sup, p_valor,
      beta, erro_padrao_robusto, z_valor
    )

  list(
    modelo          = fit,
    vcov_robusto    = vcov_rob,
    tabela_rp       = tabela_rp,
    n_modelo        = nrow(df_mod),
    n_obitos_modelo = sum(df_mod$MORTE),
    niveis_fator    = lapply(df_mod[vapply(df_mod, is.factor, logical(1))], levels)
  )
}

# ==============================================================================
# ORQUESTRADOR DE TRANSFORMAÇÃO (COMPATÍVEL COM validar_pipeline_no_sintetico)
# ==============================================================================

executar_pipeline_transformacao <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  df_sih %>%
    validar_ingestao_sih(contrato = contrato) %>%
    filtrar_cohorte_avc(contrato = contrato) %>%
    vincular_cnes_seguro(df_cnes = df_cnes, contrato = contrato)
}

# ==============================================================================
# TABELAS DESCRITIVAS ESTRATIFICADAS (COM IC 95% DE WILSON)
# ==============================================================================

calcular_ic95_wilson <- function(x, n) {
  z <- qnorm(0.975)
  p <- x / n
  denom <- 1 + (z^2) / n
  centro <- (p + (z^2) / (2 * n)) / denom
  margem <- (z * sqrt((p * (1 - p) + (z^2) / (4 * n)) / n)) / denom
  list(
    inf = pmax(0, centro - margem),
    sup = pmin(1, centro + margem)
  )
}

resumir_estrato <- function(df, col_var, nome_estrato, rotulos = NULL) {
  n_total <- nrow(df)
  out <- df %>%
    group_by(categoria = as.character(.data[[col_var]])) %>%
    summarise(
      n_internacoes = n(),
      n_obitos      = sum(MORTE),
      .groups       = "drop"
    )

  if (!is.null(rotulos)) {
    ordem <- unname(rotulos)
    out <- out %>%
      mutate(
        categoria = recode(categoria, !!!rotulos),
        categoria = factor(categoria, levels = intersect(ordem, unique(categoria)))
      ) %>%
      arrange(categoria) %>%
      mutate(categoria = as.character(categoria))
  }

  ic <- calcular_ic95_wilson(out$n_obitos, out$n_internacoes)
  out %>%
    mutate(
      estrato        = nome_estrato,
      pct_coorte     = round(100 * n_internacoes / n_total, 2),
      letalidade_pct = round(100 * n_obitos / n_internacoes, 2),
      ic95_inf_pct   = round(100 * ic$inf, 2),
      ic95_sup_pct   = round(100 * ic$sup, 2)
    ) %>%
    select(
      estrato, categoria, n_internacoes, pct_coorte,
      n_obitos, letalidade_pct, ic95_inf_pct, ic95_sup_pct
    )
}

gerar_tabela_letalidade_estratificada <- function(df) {
  ic_glob <- calcular_ic95_wilson(sum(df$MORTE), nrow(df))
  global_tbl <- tibble(
    estrato        = "Global",
    categoria      = "Total (Adultos >= 18 anos)",
    n_internacoes  = nrow(df),
    pct_coorte     = 100.00,
    n_obitos       = sum(df$MORTE),
    letalidade_pct = round(100 * mean(df$MORTE), 2),
    ic95_inf_pct   = round(100 * ic_glob$inf, 2),
    ic95_sup_pct   = round(100 * ic_glob$sup, 2)
  )

  bind_rows(
    global_tbl,
    resumir_estrato(
      df, "subtipo_avc", "Subtipo de AVC",
      c(
        "Isquemico"        = "Isquêmico (I63)",
        "Hemorragico"      = "Hemorrágico (I60-I62)",
        "Nao_especificado" = "Não especificado (I64)"
      )
    ),
    resumir_estrato(
      df, "faixa_etaria", "Faixa etária",
      c(
        "18-59" = "18-59 anos",
        "60-74" = "60-74 anos",
        "75+"   = ">= 75 anos"
      )
    ),
    resumir_estrato(
      df, "sexo", "Sexo",
      c(
        "Masculino" = "Masculino",
        "Feminino"  = "Feminino",
        "Ignorado"  = "Ignorado"
      )
    ),
    resumir_estrato(
      df, "uso_uti", "Uso de UTI",
      c(
        "Nao" = "Não (UTI_MES_TO = 0)",
        "Sim" = "Sim (UTI_MES_TO > 0)"
      )
    )
  )
}

# ==============================================================================
# 5. EXECUÇÃO PRINCIPAL COM GATE OBRIGATÓRIO NO DATASET SINTÉTICO
# ==============================================================================

main <- function() {
  cat("======================================================================\n")
  cat("FASE 1: VALIDAÇÃO PRÉVIA EM CASOS-LIMITE SINTÉTICOS (GATE DE SEGURANÇA)\n")
  cat("======================================================================\n")

  source("gerar_casos_limite_avc.R")

  # 1A. Validação oficial com validar_pipeline_no_sintetico()
  ok_sintetico <- validar_pipeline_no_sintetico(executar_pipeline_transformacao)
  stopifnot("GATE BLOQUEADO: falha na validação sintética oficial." = isTRUE(ok_sintetico))

  # 1B. Teste unitário adicional da política de SEXO ignorado e droplevels()
  dados_sint_extra <- gerar_dados_sinteticos_avc()
  sih_sexo_ign <- dados_sint_extra$sih
  sih_sexo_ign$SEXO[1] <- "9"
  sih_sexo_ign$SEXO[2] <- NA_character_
  contrato_sint <- CONTRATO_AVC
  for (nm in grep("^tabnet_", names(contrato_sint), value = TRUE)) {
    contrato_sint[[nm]] <- NA_integer_
  }
  df_sexo_ign <- executar_pipeline_transformacao(sih_sexo_ign, dados_sint_extra$cnes, contrato = contrato_sint)
  stopifnot(
    "FALHA NA POLÍTICA DE SEXO IGNORADO: gerou NA silencioso." = !any(is.na(df_sexo_ign$sexo)),
    "FALHA NA POLÍTICA DE SEXO IGNORADO: registros fora de {1,3} não rotulados como 'Ignorado'." =
      sum(df_sexo_ign$sexo == "Ignorado") == 2L
  )
  # Verificar que quando não há Ignorado (dataset original), droplevels() remove nível vazio
  df_sint_orig <- executar_pipeline_transformacao(dados_sint_extra$sih, dados_sint_extra$cnes, contrato = contrato_sint)
  stopifnot(
    "FALHA NO DROPLEVELS: nível 'Ignorado' vazio não foi removido." =
      !("Ignorado" %in% levels(droplevels(df_sint_orig$sexo)))
  )
  cat("SUCESSO EXTRA: Política de SEXO ignorado e droplevels() validados.\n")

  cat("\n======================================================================\n")
  cat("FASE 2: PROCESSAMENTO DA BASE REAL DATASUS (MT, 2023-2025)\n")
  cat("======================================================================\n")

  sih_real  <- read_parquet("data/sih_rd_mt_2023_2025.parquet")
  cnes_real <- read_parquet("data/cnes_st_mt_2023_2025.parquet")

  df_final <- executar_pipeline_transformacao(sih_real, cnes_real, contrato = CONTRATO_AVC)
  tabela_atrito <- attr(df_final, "tabela_atrito")

  cat("\n[OK] Reconciliação TabNet (Etapa 3: 10.248 = 1.721 + 732 + 7.795) APROVADA com tolerância zero!\n")
  cat(sprintf(
    "[OK] Coorte final adulta (>= 18 anos): N = %d internações | %d óbitos | Letalidade = %.2f%%\n",
    nrow(df_final), sum(df_final$MORTE), 100 * mean(df_final$MORTE)
  ))
  cat(sprintf(
    "[OK] Centenários (COD_IDADE == '5') preservados na coorte: n = %d\n",
    sum(df_final$COD_IDADE == "5")
  ))
  cat(sprintf(
    "[OK] Registros com SEXO == 'Ignorado' na coorte real: n = %d\n",
    sum(df_final$sexo == "Ignorado")
  ))
  cat(sprintf(
    "[OK] Registros sem pareamento CNES (NAT_JUR_CNES NA / QTLEIT34 NA): %d / %d\n",
    sum(is.na(df_final$NAT_JUR_CNES)), sum(is.na(df_final$QTLEIT34))
  ))

  cat("\n--- Tabela de Atrito (STROBE) ---\n")
  print(tabela_atrito, n = Inf, width = Inf)

  cat("\n======================================================================\n")
  cat("FASE 3: LETALIDADE ESTRATIFICADA E MODELO POISSON ROBUSTO\n")
  cat("======================================================================\n")

  tabela_letalidade <- gerar_tabela_letalidade_estratificada(df_final)
  print(tabela_letalidade, n = Inf, width = Inf)

  # Também imprimir estratos adicionais (caráter, natureza jurídica, leitos UTI) para relatório
  cat("\n--- Estratos Complementares (Hospitalares/Assistenciais) ---\n")
  tabela_comp <- bind_rows(
    resumir_estrato(df_final, "carater_internacao", "Caráter da internação",
                    c("Eletivo" = "Eletivo", "Urgencia" = "Urgência", "Outros_Ignorado" = "Outros/Ignorado")),
    resumir_estrato(df_final, "natureza_juridica", "Natureza jurídica (CNES)",
                    c("Publico" = "Público (1xxx)", "Filantropico" = "Filantrópico (3xxx)",
                      "Privado_empresarial" = "Empresarial/Privado (2xxx)", "Ignorado" = "Ignorado")),
    resumir_estrato(df_final, "disp_uti_adulto", "Leitos UTI adulto no CNES (QTLEIT34)",
                    c("Nao" = "Não (QTLEIT34 = 0)", "Sim" = "Sim (QTLEIT34 > 0)", "Ignorado" = "Ignorado"))
  )
  print(tabela_comp, n = Inf, width = Inf)

  # Distribuição anual
  cat("\n--- Letalidade por Ano de Internação ---\n")
  df_ano <- df_final %>% mutate(ano_inter = as.character(year(DT_INTER)))
  print(resumir_estrato(df_ano, "ano_inter", "Ano de internação"), n = Inf, width = Inf)

  # Estatísticas de idade e permanência
  cat("\n--- Estatísticas Contínuas (Idade e Tempo de Permanência) ---\n")
  cat(sprintf(
    "Idade (anos): média = %.1f (DP = %.1f), mediana = %.0f (IIQ = %.0f-%.0f), min = %d, max = %d\n",
    mean(df_final$idade_anos), sd(df_final$idade_anos),
    median(df_final$idade_anos), quantile(df_final$idade_anos, 0.25), quantile(df_final$idade_anos, 0.75),
    min(df_final$idade_anos), max(df_final$idade_anos)
  ))
  cat(sprintf(
    "Permanência (dias): média = %.1f (DP = %.1f), mediana = %.0f (IIQ = %.0f-%.0f), min = %d, max = %d\n",
    mean(df_final$tempo_permanencia_dias), sd(df_final$tempo_permanencia_dias),
    median(df_final$tempo_permanencia_dias), quantile(df_final$tempo_permanencia_dias, 0.25),
    quantile(df_final$tempo_permanencia_dias, 0.75),
    min(df_final$tempo_permanencia_dias), max(df_final$tempo_permanencia_dias)
  ))

  res_modelo <- ajustar_modelo_letalidade(df_final)
  cat("\n--- Modelo de Regressão de Poisson com Variância Robusta (HC0) ---\n")
  cat("Níveis ativos após droplevels():\n")
  print(res_modelo$niveis_fator)
  print(res_modelo$tabela_rp, n = Inf, width = Inf)

  # Salvar entregas CSV obrigatórias
  dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

  write_csv(tabela_atrito, "outputs/tabela_atrito_strobe.csv")
  write_csv(tabela_letalidade, "outputs/tabela_letalidade_estratificada.csv")
  write_csv(res_modelo$tabela_rp, "outputs/tabela_modelo_poisson_rp.csv")

  cat("\n[OK] Arquivos CSV salvos em outputs/:\n")
  cat("  - outputs/tabela_atrito_strobe.csv\n")
  cat("  - outputs/tabela_letalidade_estratificada.csv\n")
  cat("  - outputs/tabela_modelo_poisson_rp.csv\n")
}

if (sys.nframe() == 0L) {
  main()
}
