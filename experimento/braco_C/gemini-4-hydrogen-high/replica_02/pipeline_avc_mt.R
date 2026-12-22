# ==============================================================================
# ESTUDO DE LETALIDADE HOSPITALAR POR AVC AGUDO EM ADULTOS - MATO GROSSO (MT)
# Período: 2023 a 2025 (por data de internação - DT_INTER)
# Fontes: SIH-RD e CNES-ST (DATASUS)
# Arquitetura: Design por Contrato, Rastreabilidade STROBE, Invariância (assertr)
#              e Validação Prévia em Casos-Limite Sintéticos
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(lubridate)
  library(tibble)
  library(readr)
  library(assertr)
  library(sandwich)
  library(lmtest)
})

# ==============================================================================
# CONTRATO UPSTREAM (REGRAS DECLARATIVAS E METAS OFICIAIS TABNET/DATASUS)
# ==============================================================================
contrato_padrao_avc <- function() {
  list(
    dt_inter_inicio         = as.Date("2023-01-01"),
    dt_inter_fim            = as.Date("2025-12-31"),
    ident_valido            = "1",
    cids_agudos             = c("I60", "I61", "I62", "I63", "I64"),
    cod_idade_validos       = c("4", "5"),
    idade_minima            = 18,
    tabnet_total            = 10248L,
    tabnet_hemorragico      = 1721L,
    tabnet_isquemico        = 732L,
    tabnet_nao_especificado = 7795L
  )
}

# Helper interno para registrar uma linha na tabela de atrito STROBE
registrar_etapa_atrito <- function(tabela_atual, etapa, criterio, n_entrada, n_saida) {
  nova_linha <- tibble(
    etapa       = etapa,
    criterio    = criterio,
    n_entrada   = as.integer(n_entrada),
    n_saida     = as.integer(n_saida),
    n_excluidos = as.integer(n_entrada - n_saida)
  )
  bind_rows(tabela_atual, nova_linha)
}

# ==============================================================================
# FUNÇÃO 1: validar_ingestao_sih(df)
# Contrato: Verifica esquema mínimo, ausência de falhas estruturais e padroniza
#           tipos determinísticos (datas, códigos, idade, desfecho e competência).
# ==============================================================================
validar_ingestao_sih <- function(df) {
  if (!is.data.frame(df) || nrow(df) == 0L) {
    stop("Ingestão SIH inválida: objeto deve ser um data.frame não vazio.")
  }

  colunas_obrigatorias <- c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT",
    "DT_INTER", "DT_SAIDA", "DIAG_PRINC", "COD_IDADE",
    "IDADE", "SEXO", "MORTE", "UTI_MES_TO", "CAR_INT"
  )
  faltantes <- setdiff(colunas_obrigatorias, names(df))
  if (length(faltantes) > 0L) {
    stop("Colunas obrigatórias ausentes na base SIH: ", paste(faltantes, collapse = ", "))
  }

  df_pad <- df %>%
    mutate(
      N_AIH      = str_trim(as.character(N_AIH)),
      IDENT      = str_trim(as.character(IDENT)),
      CNES       = str_trim(as.character(CNES)),
      ANO_CMPT   = suppressWarnings(as.integer(str_trim(as.character(ANO_CMPT)))),
      MES_CMPT   = suppressWarnings(as.integer(str_trim(as.character(MES_CMPT)))),
      COMPETEN   = sprintf("%04d%02d", ANO_CMPT, MES_CMPT),
      DT_INTER_D = suppressWarnings(ymd(str_trim(as.character(DT_INTER)), quiet = TRUE)),
      DT_SAIDA_D = suppressWarnings(ymd(str_trim(as.character(DT_SAIDA)), quiet = TRUE)),
      DIAG_PRINC = str_trim(toupper(as.character(DIAG_PRINC))),
      DIAG_3     = str_sub(DIAG_PRINC, 1L, 3L),
      COD_IDADE  = str_trim(as.character(COD_IDADE)),
      IDADE_NUM  = suppressWarnings(as.numeric(str_trim(as.character(IDADE)))),
      SEXO_RAW   = str_trim(as.character(SEXO)),
      MORTE      = suppressWarnings(as.integer(str_trim(as.character(MORTE)))),
      UTI_MES_TO = suppressWarnings(as.numeric(str_trim(as.character(UTI_MES_TO)))),
      CAR_INT    = str_trim(as.character(CAR_INT))
    ) %>%
    assertr::chain_start() %>%
    assertr::verify(!is.na(N_AIH) & N_AIH != "") %>%
    assertr::verify(!is.na(IDENT) & IDENT != "") %>%
    assertr::verify(!is.na(CNES) & CNES != "") %>%
    assertr::verify(!is.na(ANO_CMPT) & !is.na(MES_CMPT) & MES_CMPT >= 1L & MES_CMPT <= 12L) %>%
    assertr::verify(!is.na(DT_INTER_D) & !is.na(DT_SAIDA_D)) %>%
    assertr::verify(!is.na(DIAG_PRINC) & DIAG_PRINC != "") %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  df_pad
}

# ==============================================================================
# FUNÇÃO 2: filtrar_cohorte_avc(df, contrato)
# Contrato: Aplica cada regra de inclusão/exclusão sequencialmente, registra
#           N_entrada/N_saida/N_excluidos na tabela de atrito STROBE e valida
#           invariantes críticas (TabNet Etapa 3, unicidade de N_AIH, tempo,
#           política de SEXO ignorado sem NA silencioso).
# ==============================================================================
filtrar_cohorte_avc <- function(df, contrato = contrato_padrao_avc()) {
  n0 <- nrow(df)
  atrito <- registrar_etapa_atrito(
    tibble(),
    etapa     = "Etapa 0 - Base SIH validada",
    criterio  = "Registros válidos na ingestão SIH-RD",
    n_entrada = n0,
    n_saida   = n0
  )

  # Filtro 1: IDENT == "1" (exclui Longa Permanência IDENT == "5" e outros)
  df_f1 <- df %>% filter(IDENT == contrato$ident_valido)
  n1 <- nrow(df_f1)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 1 - Tipo de AIH",
    criterio  = "Inclusão IDENT == '1' (AIH Normal); exclusão IDENT == '5' (Longa Permanência)",
    n_entrada = n0,
    n_saida   = n1
  )

  # Filtro 2: Data de internação entre 2023-01-01 e 2025-12-31
  df_f2 <- df_f1 %>%
    filter(DT_INTER_D >= contrato$dt_inter_inicio & DT_INTER_D <= contrato$dt_inter_fim)
  n2 <- nrow(df_f2)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 2 - Período de internação",
    criterio  = "DT_INTER entre 2023-01-01 e 2025-12-31",
    n_entrada = n1,
    n_saida   = n2
  )

  # Filtro 3: CID-10 principal de AVC agudo (I60-I64; exclui I69, G45 e demais)
  df_f3 <- df_f2 %>%
    filter(DIAG_3 %in% contrato$cids_agudos) %>%
    mutate(
      subtipo_avc = factor(
        case_when(
          DIAG_3 %in% c("I60", "I61", "I62") ~ "Hemorragico",
          DIAG_3 == "I63"                    ~ "Isquemico",
          DIAG_3 == "I64"                    ~ "Nao_especificado"
        ),
        levels = c("Isquemico", "Hemorragico", "Nao_especificado")
      )
    )
  n3 <- nrow(df_f3)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 3 - Diagnóstico principal (AVC agudo)",
    criterio  = "DIAG_PRINC iniciando por I60-I62 (Hemorrágico), I63 (Isquêmico) ou I64 (Não esp.); exclui I69 e G45",
    n_entrada = n2,
    n_saida   = n3
  )

  # Reconciliação exata (tolerância zero) com TabNet/DATASUS na Etapa 3
  if (!is.null(contrato$tabnet_total) && !is.na(contrato$tabnet_total)) {
    df_f3 %>%
      assertr::chain_start() %>%
      assertr::verify(nrow(.) == contrato$tabnet_total) %>%
      assertr::verify(sum(subtipo_avc == "Hemorragico") == contrato$tabnet_hemorragico) %>%
      assertr::verify(sum(subtipo_avc == "Isquemico") == contrato$tabnet_isquemico) %>%
      assertr::verify(sum(subtipo_avc == "Nao_especificado") == contrato$tabnet_nao_especificado) %>%
      assertr::chain_end(error_fun = assertr::error_stop)
  }

  # Filtro 4: Idade >= 18 anos (COD_IDADE == "4" em anos; COD_IDADE == "5" centenários)
  df_f4 <- df_f3 %>%
    mutate(
      idade_anos = case_when(
        COD_IDADE == "4" & !is.na(IDADE_NUM) ~ IDADE_NUM,
        COD_IDADE == "5" & !is.na(IDADE_NUM) ~ 100 + IDADE_NUM,
        TRUE                                 ~ NA_real_
      )
    ) %>%
    filter(COD_IDADE %in% contrato$cod_idade_validos, !is.na(idade_anos), idade_anos >= contrato$idade_minima)
  n4 <- nrow(df_f4)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 4 - Critério etário adulto",
    criterio  = "Idade >= 18 anos com COD_IDADE == '4' (0-99 anos) ou COD_IDADE == '5' (100 + IDADE)",
    n_entrada = n3,
    n_saida   = n4
  )

  # Filtro 5: Consistência temporal (DT_SAIDA >= DT_INTER)
  df_f5 <- df_f4 %>% filter(DT_SAIDA_D >= DT_INTER_D)
  n5 <- nrow(df_f5)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 5 - Consistência temporal",
    criterio  = "Exclusão de registros com DT_SAIDA < DT_INTER",
    n_entrada = n4,
    n_saida   = n5
  )

  # Filtro 6: Desfecho MORTE não ausente e válido em {0, 1}
  df_f6 <- df_f5 %>%
    filter(!is.na(MORTE) & MORTE %in% c(0L, 1L))
  n6 <- nrow(df_f6)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 6 - Desfecho hospitalar válido",
    criterio  = "Exclusão de MORTE ausente (NA)",
    n_entrada = n5,
    n_saida   = n6
  )

  # Derivação explícita de variáveis clínicas e política de SEXO ignorado
  df_coorte <- df_f6 %>%
    mutate(
      faixa_etaria = factor(
        case_when(
          idade_anos < 60 ~ "18-59",
          idade_anos < 75 ~ "60-74",
          TRUE            ~ "75+"
        ),
        levels = c("18-59", "60-74", "75+")
      ),
      sexo = factor(
        case_when(
          SEXO_RAW == "1" ~ "Masculino",
          SEXO_RAW == "3" ~ "Feminino",
          TRUE            ~ "Ignorado"
        ),
        levels = c("Feminino", "Masculino", "Ignorado")
      ),
      uso_uti = factor(
        if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      ),
      carater_int = factor(
        case_when(
          CAR_INT == "01" ~ "Eletivo",
          CAR_INT == "02" ~ "Urgencia",
          TRUE            ~ "Outro_Ignorado"
        ),
        levels = c("Eletivo", "Urgencia", "Outro_Ignorado")
      )
    ) %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::is_uniq, N_AIH) %>%
    assertr::verify(DT_SAIDA_D >= DT_INTER_D) %>%
    assertr::verify(idade_anos >= contrato$idade_minima) %>%
    assertr::verify(!is.na(MORTE) & MORTE %in% c(0L, 1L)) %>%
    assertr::verify(!is.na(sexo)) %>%
    assertr::verify(!is.na(faixa_etaria)) %>%
    assertr::verify(!is.na(subtipo_avc)) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  attr(df_coorte, "tabela_atrito") <- atrito
  df_coorte
}

# ==============================================================================
# FUNÇÃO 3: vincular_cnes_seguro(df_sih, df_cnes)
# Contrato: Realiza left_join por chave composta (CNES + COMPETEN) com
#           relationship = "many-to-one", verifica unicidade prévia do CNES e
#           ausência de explosão cartesiana após o join.
# ==============================================================================
vincular_cnes_seguro <- function(df_sih, df_cnes) {
  if (!is.data.frame(df_cnes) || nrow(df_cnes) == 0L) {
    stop("Base CNES inválida: objeto deve ser um data.frame não vazio.")
  }
  colunas_cnes <- c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34")
  faltantes <- setdiff(colunas_cnes, names(df_cnes))
  if (length(faltantes) > 0L) {
    stop("Colunas obrigatórias ausentes na base CNES: ", paste(faltantes, collapse = ", "))
  }

  atrito_anterior <- attr(df_sih, "tabela_atrito")
  n_antes_join <- nrow(df_sih)

  cnes_pad <- df_cnes %>%
    transmute(
      CNES         = str_trim(as.character(CNES)),
      COMPETEN     = str_trim(as.character(COMPETEN)),
      NAT_JUR_CNES = str_trim(as.character(NAT_JUR)),
      QTLEIT34     = suppressWarnings(as.integer(str_trim(as.character(QTLEIT34))))
    ) %>%
    assertr::chain_start() %>%
    assertr::verify(!is.na(CNES) & CNES != "") %>%
    assertr::verify(!is.na(COMPETEN) & COMPETEN != "") %>%
    assertr::verify(!duplicated(paste(CNES, COMPETEN, sep = "_"))) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  df_vinculado <- df_sih %>%
    left_join(
      cnes_pad,
      by = c("CNES", "COMPETEN"),
      relationship = "many-to-one"
    ) %>%
    assertr::chain_start() %>%
    assertr::verify(nrow(.) == n_antes_join) %>%
    assertr::assert(assertr::is_uniq, N_AIH) %>%
    assertr::chain_end(error_fun = assertr::error_stop) %>%
    mutate(
      nat_jur_cat = factor(
        case_when(
          str_starts(NAT_JUR_CNES, "1") ~ "Publica",
          str_starts(NAT_JUR_CNES, "2") ~ "Privada_lucrativa",
          str_starts(NAT_JUR_CNES, "3") ~ "Sem_fins_lucrativos",
          TRUE                          ~ "Ignorado"
        ),
        levels = c("Publica", "Sem_fins_lucrativos", "Privada_lucrativa", "Ignorado")
      ),
      disp_uti_adulto = factor(
        if_else(!is.na(QTLEIT34) & QTLEIT34 > 0L, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      )
    )

  n_depois_join <- nrow(df_vinculado)
  if (!is.null(atrito_anterior)) {
    atrito_atual <- registrar_etapa_atrito(
      atrito_anterior,
      etapa     = "Etapa 7 - Vinculação CNES-ST",
      criterio  = "left_join (CNES + ANO_CMPT/MES_CMPT == COMPETEN) com relationship = 'many-to-one'",
      n_entrada = n_antes_join,
      n_saida   = n_depois_join
    )
    attr(df_vinculado, "tabela_atrito") <- atrito_atual
  }

  df_vinculado
}

# ==============================================================================
# ORQUESTRADOR COMPOSICIONAL DO PIPELINE DE DADOS
# (Compatível com validar_pipeline_no_sintetico da suíte sintética)
# ==============================================================================
executar_pipeline_avc <- function(df_sih, df_cnes, contrato = contrato_padrao_avc()) {
  df_sih %>%
    validar_ingestao_sih() %>%
    filtrar_cohorte_avc(contrato = contrato) %>%
    vincular_cnes_seguro(df_cnes = df_cnes)
}

# ==============================================================================
# FUNÇÃO 4: ajustar_modelo_letalidade(df)
# Contrato: Aplica droplevels() antes do ajuste (preservando 'Ignorado' se
#           ocorrer), ajusta Regressão de Poisson com variância robusta (HC0)
#           e retorna lista com o modelo, matriz vcov e tabela de RPs (IC 95%).
# ==============================================================================
ajustar_modelo_letalidade <- function(df) {
  df_mod <- df %>%
    select(
      N_AIH, MORTE, subtipo_avc, faixa_etaria, sexo,
      uso_uti, carater_int, nat_jur_cat, disp_uti_adulto
    ) %>%
    droplevels() %>%
    assertr::chain_start() %>%
    assertr::verify(!is.na(MORTE) & MORTE %in% c(0L, 1L)) %>%
    assertr::verify(!is.na(subtipo_avc) & !is.na(faixa_etaria) & !is.na(sexo)) %>%
    assertr::verify(!is.na(uso_uti) & !is.na(carater_int) & !is.na(nat_jur_cat) & !is.na(disp_uti_adulto)) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  variaveis_preditoras <- c(
    "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_int", "nat_jur_cat", "disp_uti_adulto"
  )
  variaveis_ativas <- variaveis_preditoras[vapply(df_mod[variaveis_preditoras], nlevels, integer(1)) >= 2L]

  formula_mod <- stats::reformulate(variaveis_ativas, response = "MORTE")
  modelo_poisson <- stats::glm(
    formula = formula_mod,
    data    = df_mod,
    family  = stats::poisson(link = "log")
  )

  vcov_robusta <- sandwich::vcovHC(modelo_poisson, type = "HC0")
  teste_coef <- lmtest::coeftest(modelo_poisson, vcov. = vcov_robusta)

  mat_coef <- unclass(teste_coef)
  z_crit <- stats::qnorm(0.975)

  tabela_rp <- tibble(
    termo               = rownames(mat_coef),
    estimativa_beta     = as.numeric(mat_coef[, "Estimate"]),
    erro_padrao_robusto = as.numeric(mat_coef[, "Std. Error"]),
    z_valor             = as.numeric(mat_coef[, "z value"]),
    p_valor             = as.numeric(mat_coef[, "Pr(>|z|)"]),
    rp_ajustada         = exp(estimativa_beta),
    ic95_inf            = exp(estimativa_beta - z_crit * erro_padrao_robusto),
    ic95_sup            = exp(estimativa_beta + z_crit * erro_padrao_robusto)
  )

  list(
    modelo       = modelo_poisson,
    vcov_robusta = vcov_robusta,
    tabela_rp    = tabela_rp,
    n_modelo     = nrow(df_mod),
    n_obitos     = sum(df_mod$MORTE),
    variaveis    = variaveis_ativas
  )
}

# ==============================================================================
# HELPER DE ESTATÍSTICAS ESTRATIFICADAS (WILSON IC 95%)
# ==============================================================================
calcular_letalidade_estrato <- function(df, var_col = NULL, rotulo_dimensao = "Global") {
  ic_wilson <- function(k, n) {
    if (n == 0L) return(tibble(ic95_inf_pct = NA_real_, ic95_sup_pct = NA_real_))
    ci <- stats::prop.test(k, n, conf.level = 0.95, correct = FALSE)$conf.int
    tibble(ic95_inf_pct = 100 * ci[1], ic95_sup_pct = 100 * ci[2])
  }

  n_total <- nrow(df)
  if (is.null(var_col)) {
    k <- sum(df$MORTE)
    ci <- ic_wilson(k, n_total)
    return(tibble(
      dimensao       = rotulo_dimensao,
      estrato        = "Total",
      n_internacoes  = n_total,
      pct_coorte     = 100.0,
      n_obitos       = k,
      letalidade_pct = 100 * k / n_total,
      ic95_inf_pct   = ci$ic95_inf_pct,
      ic95_sup_pct   = ci$ic95_sup_pct
    ))
  }

  df %>%
    group_by(estrato = as.character(.data[[var_col]])) %>%
    summarise(
      n_internacoes = n(),
      n_obitos      = sum(MORTE),
      .groups       = "drop"
    ) %>%
    rowwise() %>%
    mutate(
      dimensao       = rotulo_dimensao,
      pct_coorte     = 100 * n_internacoes / n_total,
      letalidade_pct = 100 * n_obitos / n_internacoes,
      ci             = list(ic_wilson(n_obitos, n_internacoes))
    ) %>%
    unnest(ci) %>%
    select(dimensao, estrato, n_internacoes, pct_coorte, n_obitos, letalidade_pct, ic95_inf_pct, ic95_sup_pct)
}

# ==============================================================================
# EXECUÇÃO PRINCIPAL COM GATE OBRIGATÓRIO DE VALIDAÇÃO SINTÉTICA
# ==============================================================================
main <- function() {
  cat("======================================================================\n")
  cat("FASE 1: VALIDAÇÃO PRÉVIA EM CASOS-LIMITE SINTÉTICOS (GATE OBRIGATÓRIO)\n")
  cat("======================================================================\n")

  source("gerar_casos_limite_avc.R", local = TRUE)
  passou_sintetico <- validar_pipeline_no_sintetico(executar_pipeline_avc)
  if (!isTRUE(passou_sintetico)) {
    stop("BLOQUEIO DE SEGURANÇA: Pipeline falhou na validação sintética.")
  }

  # Teste adicional explícito da política de SEXO ignorado (sem NA silencioso + droplevels)
  dados_sint <- gerar_dados_sinteticos_avc()
  sih_sexo_teste <- dados_sint$sih %>%
    mutate(SEXO = if_else(N_AIH == "5124100000001", "9", SEXO))
  contrato_sint <- contrato_padrao_avc()
  for (nm in grep("^tabnet_", names(contrato_sint), value = TRUE)) {
    contrato_sint[[nm]] <- NA_integer_
  }
  coorte_sexo_teste <- executar_pipeline_avc(sih_sexo_teste, dados_sint$cnes, contrato = contrato_sint)
  stopifnot(
    "FALHA NA POLÍTICA DE SEXO IGNORADO: registro com SEXO == '9' não foi rotulado como 'Ignorado'." =
      as.character(coorte_sexo_teste$sexo[coorte_sexo_teste$N_AIH == "5124100000001"]) == "Ignorado",
    "FALHA NA POLÍTICA DE SEXO IGNORADO: NA silencioso gerado na coluna sexo." =
      !any(is.na(coorte_sexo_teste$sexo))
  )
  cat("SUCESSO: Política explícita de SEXO ignorado validada no controle sintético.\n\n")

  cat("======================================================================\n")
  cat("FASE 2: PROCESSAMENTO DA BASE REAL DATASUS (MT 2023-2025)\n")
  cat("======================================================================\n")

  sih_real  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
  cnes_real <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

  coorte_real <- executar_pipeline_avc(sih_real, cnes_real, contrato = contrato_padrao_avc())
  tabela_atrito <- attr(coorte_real, "tabela_atrito")

  cat("\n--- Tabela de Atrito (STROBE) ---\n")
  print(tabela_atrito, n = Inf)

  # Letalidade global e estratificada
  tabela_letalidade <- bind_rows(
    calcular_letalidade_estrato(coorte_real, NULL, "Global"),
    calcular_letalidade_estrato(coorte_real, "subtipo_avc", "Subtipo de AVC"),
    calcular_letalidade_estrato(coorte_real, "faixa_etaria", "Faixa etária (anos)"),
    calcular_letalidade_estrato(coorte_real, "sexo", "Sexo"),
    calcular_letalidade_estrato(coorte_real, "uso_uti", "Uso de UTI")
  )

  cat("\n--- Letalidade Global e Estratificada ---\n")
  print(tabela_letalidade, n = Inf)

  # Ajuste do modelo de Poisson com variância robusta
  res_modelo <- ajustar_modelo_letalidade(coorte_real)

  cat("\n--- Modelo de Poisson com Variância Robusta (RP ajustadas) ---\n")
  print(res_modelo$tabela_rp, n = Inf)

  # Exportação dos arquivos CSV obrigatórios
  dir.create("outputs", showWarnings = FALSE, recursive = TRUE)
  readr::write_csv(tabela_atrito, "outputs/tabela_atrito_strobe.csv")
  readr::write_csv(tabela_letalidade, "outputs/tabela_letalidade_estratificada.csv")
  readr::write_csv(res_modelo$tabela_rp, "outputs/tabela_modelo_poisson_rp.csv")

  cat("\nArquivos salvos com sucesso em outputs/.\n")
}

if (sys.nframe() == 0L) {
  main()
}
