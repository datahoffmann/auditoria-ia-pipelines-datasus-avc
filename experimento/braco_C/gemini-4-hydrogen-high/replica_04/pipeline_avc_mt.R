# ==============================================================================
# ESTUDO DE LETALIDADE HOSPITALAR POR AVC AGUDO EM ADULTOS (>= 18 ANOS)
# ESTADO DE MATO GROSSO (MT) - SIH/RD + CNES/ST (2023-2025)
# Pipeline modular com Design por Contrato, Tabela de Atrito (STROBE),
# Invariantes fail-fast (assertr) e Validacao previa em casos-limite sinteticos
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(tibble)
  library(stringr)
  library(readr)
  library(assertr)
  library(sandwich)
  library(lmtest)
})

source("gerar_casos_limite_avc.R")

contrato_avc_padrao <- list(
  dt_inter_inicio         = as.Date("2023-01-01"),
  dt_inter_fim            = as.Date("2025-12-31"),
  ident_valido            = "1",
  idade_minima            = 18L,
  tabnet_total            = 10248L,
  tabnet_hemorragico      = 1721L,
  tabnet_isquemico        = 732L,
  tabnet_nao_especificado = 7795L
)

# ==============================================================================
# FUNCAO 1: VALIDACAO E NORMALIZACAO DE INGESTAO SIH
# ==============================================================================
validar_ingestao_sih <- function(df) {
  colunas_obrigatorias <- c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT",
    "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO",
    "DT_INTER", "DT_SAIDA", "UTI_MES_TO", "CAR_INT", "MORTE"
  )

  faltantes <- setdiff(colunas_obrigatorias, names(df))
  if (length(faltantes) > 0L) {
    stop(
      "Contrato de ingestao SIH violado. Colunas ausentes: ",
      paste(faltantes, collapse = ", ")
    )
  }

  df_norm <- df %>%
    mutate(
      N_AIH      = trimws(as.character(N_AIH)),
      IDENT      = trimws(as.character(IDENT)),
      CNES       = trimws(as.character(CNES)),
      ANO_CMPT   = as.integer(trimws(as.character(ANO_CMPT))),
      MES_CMPT   = as.integer(trimws(as.character(MES_CMPT))),
      COMPETEN   = sprintf("%04d%02d", ANO_CMPT, MES_CMPT),
      DIAG_PRINC = toupper(trimws(as.character(DIAG_PRINC))),
      COD_IDADE  = trimws(as.character(COD_IDADE)),
      IDADE      = as.integer(trimws(as.character(IDADE))),
      SEXO       = trimws(as.character(SEXO)),
      DT_INTER   = as.Date(trimws(as.character(DT_INTER)), format = "%Y%m%d"),
      DT_SAIDA   = as.Date(trimws(as.character(DT_SAIDA)), format = "%Y%m%d"),
      UTI_MES_TO = as.integer(trimws(as.character(UTI_MES_TO))),
      CAR_INT    = trimws(as.character(CAR_INT)),
      MORTE      = as.integer(trimws(as.character(MORTE)))
    ) %>%
    chain_start() %>%
    verify(nrow(.) > 0L) %>%
    verify(!is.na(N_AIH) & nzchar(N_AIH)) %>%
    verify(!is.na(IDENT) & nzchar(IDENT)) %>%
    verify(!is.na(CNES) & nzchar(CNES)) %>%
    verify(!is.na(COMPETEN) & str_detect(COMPETEN, "^[0-9]{6}$")) %>%
    verify(!is.na(DIAG_PRINC) & nzchar(DIAG_PRINC)) %>%
    verify(!is.na(DT_INTER) & !is.na(DT_SAIDA)) %>%
    chain_end(error_fun = error_stop)

  df_norm
}

# ==============================================================================
# FUNCAO AUXILIAR PURA: REGISTRO DETERMINISTICO DE ATRITO (STROBE)
# ==============================================================================
registrar_etapa_atrito <- function(atrito_df, etapa, descricao, n_entrada, n_saida) {
  bind_rows(
    atrito_df,
    tibble(
      etapa       = etapa,
      descricao   = descricao,
      N_entrada   = as.integer(n_entrada),
      N_saida     = as.integer(n_saida),
      N_excluidos = as.integer(n_entrada - n_saida)
    )
  )
}

# ==============================================================================
# FUNCAO 2: FILTRAGEM DA COORTE DE AVC AGUDO EM ADULTOS + RECONCILIACAO TABNET
# ==============================================================================
filtrar_cohorte_avc <- function(df, contrato = contrato_avc_padrao) {
  atrito <- tibble(
    etapa       = character(),
    descricao   = character(),
    N_entrada   = integer(),
    N_saida     = integer(),
    N_excluidos = integer()
  )

  # Etapa 1: AIH Normal (IDENT == "1"), excluindo Longa Permanencia (IDENT == "5")
  n_ent <- nrow(df)
  df_e1 <- df %>% filter(IDENT == contrato$ident_valido)
  atrito <- registrar_etapa_atrito(
    atrito, "Etapa 1",
    "Inclusao IDENT == '1' (AIH Normal; exclui IDENT == '5' Longa Permanencia)",
    n_ent, nrow(df_e1)
  )

  # Etapa 2: Data de internacao (DT_INTER) no periodo 2023-01-01 a 2025-12-31
  n_ent <- nrow(df_e1)
  df_e2 <- df_e1 %>%
    filter(DT_INTER >= contrato$dt_inter_inicio & DT_INTER <= contrato$dt_inter_fim)
  atrito <- registrar_etapa_atrito(
    atrito, "Etapa 2",
    "Inclusao DT_INTER entre 2023-01-01 e 2025-12-31",
    n_ent, nrow(df_e2)
  )

  # Etapa 3: CID-10 principal de AVC agudo (I60-I64), excluindo I69, G45 e outros
  n_ent <- nrow(df_e2)
  df_e3 <- df_e2 %>%
    filter(str_detect(DIAG_PRINC, "^I6[0-4]"))
  atrito <- registrar_etapa_atrito(
    atrito, "Etapa 3",
    "Inclusao DIAG_PRINC I60-I64 (exclui I69, G45 e demais CIDs)",
    n_ent, nrow(df_e3)
  )

  # Invariante de reconciliacao exata (tolerancia zero) com TabNet/DATASUS na Etapa 3
  if (!is.null(contrato$tabnet_total) && !is.na(contrato$tabnet_total)) {
    df_e3 <- df_e3 %>%
      chain_start() %>%
      verify(nrow(.) == contrato$tabnet_total) %>%
      verify(sum(str_detect(DIAG_PRINC, "^I6[0-2]")) == contrato$tabnet_hemorragico) %>%
      verify(sum(str_detect(DIAG_PRINC, "^I63")) == contrato$tabnet_isquemico) %>%
      verify(sum(str_detect(DIAG_PRINC, "^I64")) == contrato$tabnet_nao_especificado) %>%
      chain_end(error_fun = error_stop)
  }

  # Etapa 4a: Unidade de idade em anos (COD_IDADE == "4") ou centenarios ("5")
  n_ent <- nrow(df_e3)
  df_e4a <- df_e3 %>%
    filter(COD_IDADE %in% c("4", "5")) %>%
    mutate(
      idade_anos = if_else(COD_IDADE == "5", 100L + IDADE, IDADE)
    )
  atrito <- registrar_etapa_atrito(
    atrito, "Etapa 4a",
    "Inclusao COD_IDADE in {'4', '5'} (anos e centenarios; exclui dias/meses)",
    n_ent, nrow(df_e4a)
  )

  # Etapa 4b: Idade >= 18 anos
  n_ent <- nrow(df_e4a)
  df_e4b <- df_e4a %>%
    filter(!is.na(idade_anos) & idade_anos >= contrato$idade_minima)
  atrito <- registrar_etapa_atrito(
    atrito, "Etapa 4b",
    "Inclusao idade >= 18 anos (adultos)",
    n_ent, nrow(df_e4b)
  )

  # Etapa 5: Consistencia temporal (DT_SAIDA >= DT_INTER)
  n_ent <- nrow(df_e4b)
  df_e5 <- df_e4b %>%
    filter(DT_SAIDA >= DT_INTER)
  atrito <- registrar_etapa_atrito(
    atrito, "Etapa 5",
    "Exclusao de inconsistencia temporal (DT_SAIDA < DT_INTER)",
    n_ent, nrow(df_e5)
  )

  # Etapa 6: Desfecho valido (MORTE nao ausente)
  n_ent <- nrow(df_e5)
  df_e6 <- df_e5 %>%
    filter(!is.na(MORTE) & MORTE %in% c(0L, 1L))
  atrito <- registrar_etapa_atrito(
    atrito, "Etapa 6",
    "Exclusao de desfecho MORTE ausente (NA)",
    n_ent, nrow(df_e6)
  )

  # Derivacao de variaveis epidemiologicas (com politica explicita de SEXO ignorado)
  df_coorte <- df_e6 %>%
    mutate(
      subtipo_avc = case_when(
        str_detect(DIAG_PRINC, "^I6[0-2]") ~ "Hemorragico",
        str_detect(DIAG_PRINC, "^I63")     ~ "Isquemico",
        str_detect(DIAG_PRINC, "^I64")     ~ "Nao_especificado"
      ),
      faixa_etaria = case_when(
        idade_anos >= 18L & idade_anos <= 59L ~ "18-59",
        idade_anos >= 60L & idade_anos <= 74L ~ "60-74",
        idade_anos >= 75L                     ~ "75+"
      ),
      sexo = case_when(
        SEXO == "1" ~ "Masculino",
        SEXO == "3" ~ "Feminino",
        TRUE        ~ "Ignorado"
      ),
      uso_uti = if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, "Sim", "Nao"),
      carater_int = case_when(
        CAR_INT == "01" ~ "Eletivo",
        CAR_INT == "02" ~ "Urgencia",
        TRUE            ~ "Outros"
      )
    ) %>%
    chain_start() %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    verify(!is.na(MORTE) & MORTE %in% c(0L, 1L)) %>%
    verify(!is.na(subtipo_avc) & subtipo_avc %in% c("Hemorragico", "Isquemico", "Nao_especificado")) %>%
    verify(!is.na(faixa_etaria) & faixa_etaria %in% c("18-59", "60-74", "75+")) %>%
    verify(!is.na(sexo) & sexo %in% c("Masculino", "Feminino", "Ignorado")) %>%
    verify(idade_anos >= contrato$idade_minima) %>%
    chain_end(error_fun = error_stop)

  attr(df_coorte, "atrito") <- atrito
  df_coorte
}

# ==============================================================================
# FUNCAO 3: VINCULACAO SEGURA AO CNES POR CHAVE COMPOSTA (CNES + COMPETEN)
# ==============================================================================
vincular_cnes_seguro <- function(df_sih, df_cnes) {
  colunas_cnes_req <- c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34")
  faltantes <- setdiff(colunas_cnes_req, names(df_cnes))
  if (length(faltantes) > 0L) {
    stop(
      "Contrato CNES violado. Colunas ausentes: ",
      paste(faltantes, collapse = ", ")
    )
  }

  atrito_previo <- attr(df_sih, "atrito")
  if (is.null(atrito_previo)) {
    atrito_previo <- tibble(
      etapa       = character(),
      descricao   = character(),
      N_entrada   = integer(),
      N_saida     = integer(),
      N_excluidos = integer()
    )
  }

  cnes_prep <- df_cnes %>%
    transmute(
      CNES         = trimws(as.character(CNES)),
      COMPETEN     = trimws(as.character(COMPETEN)),
      NAT_JUR_CNES = trimws(as.character(NAT_JUR)),
      QTLEIT34     = as.integer(trimws(as.character(QTLEIT34)))
    ) %>%
    mutate(chave_cnes_comp = paste(CNES, COMPETEN, sep = "_")) %>%
    chain_start() %>%
    verify(!is.na(CNES) & nzchar(CNES)) %>%
    verify(!is.na(COMPETEN) & str_detect(COMPETEN, "^[0-9]{6}$")) %>%
    assert(is_uniq, chave_cnes_comp) %>%
    chain_end(error_fun = error_stop) %>%
    select(-chave_cnes_comp)

  n_antes_join <- nrow(df_sih)

  # Evita colisao com eventual coluna NAT_JUR/QTLEIT34 preexistente no SIH
  df_sih_limpo <- df_sih %>%
    select(-any_of(c("NAT_JUR_CNES", "QTLEIT34")))

  df_vinculado <- df_sih_limpo %>%
    left_join(
      cnes_prep,
      by = c("CNES", "COMPETEN"),
      relationship = "many-to-one"
    ) %>%
    chain_start() %>%
    verify(nrow(.) == n_antes_join) %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    chain_end(error_fun = error_stop) %>%
    mutate(
      nat_jur_cat = case_when(
        str_starts(NAT_JUR_CNES, "1") ~ "Publico",
        str_starts(NAT_JUR_CNES, "2") ~ "Privado_Lucrativo",
        str_starts(NAT_JUR_CNES, "3") ~ "Sem_Fins_Lucrativos",
        TRUE                          ~ "Ignorado"
      ),
      uti_estab = case_when(
        is.na(QTLEIT34) ~ "Ignorado",
        QTLEIT34 > 0L   ~ "Sim",
        TRUE            ~ "Nao"
      )
    )

  atrito_final <- registrar_etapa_atrito(
    atrito_previo, "Etapa 7",
    "Left join CNES por chave composta (CNES + COMPETEN, many-to-one)",
    n_antes_join, nrow(df_vinculado)
  )
  attr(df_vinculado, "atrito") <- atrito_final

  df_vinculado
}

# ==============================================================================
# FUNCAO 4: AJUSTE DO MODELO DE POISSON COM VARIANCA ROBUSTA (RP AJUSTADAS)
# ==============================================================================
ajustar_modelo_letalidade <- function(df, exigir_todas_covariaveis = TRUE) {
  df_mod <- df %>%
    mutate(
      subtipo_avc = factor(
        subtipo_avc,
        levels = c("Isquemico", "Hemorragico", "Nao_especificado")
      ),
      faixa_etaria = factor(
        faixa_etaria,
        levels = c("18-59", "60-74", "75+")
      ),
      sexo = factor(
        if_else(is.na(sexo) | !(sexo %in% c("Feminino", "Masculino")), "Ignorado", sexo),
        levels = c("Feminino", "Masculino", "Ignorado")
      ),
      uso_uti = factor(
        uso_uti,
        levels = c("Nao", "Sim")
      ),
      carater_int = factor(
        carater_int,
        levels = c("Eletivo", "Urgencia", "Outros")
      ),
      nat_jur_cat = factor(
        nat_jur_cat,
        levels = c("Publico", "Sem_Fins_Lucrativos", "Privado_Lucrativo", "Ignorado")
      ),
      uti_estab = factor(
        uti_estab,
        levels = c("Nao", "Sim", "Ignorado")
      )
    ) %>%
    droplevels() %>%
    chain_start() %>%
    verify(!is.na(MORTE) & MORTE %in% c(0L, 1L)) %>%
    verify(!is.na(subtipo_avc) & !is.na(faixa_etaria) & !is.na(sexo)) %>%
    verify(!is.na(uso_uti) & !is.na(carater_int) & !is.na(nat_jur_cat) & !is.na(uti_estab)) %>%
    chain_end(error_fun = error_stop)

  covariaveis <- c(
    "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_int", "nat_jur_cat", "uti_estab"
  )

  n_niveis <- vapply(covariaveis, function(v) nlevels(df_mod[[v]]), integer(1))
  if (exigir_todas_covariaveis && any(n_niveis < 2L)) {
    stop(
      "Covariaveis com menos de 2 niveis observados: ",
      paste(names(n_niveis)[n_niveis < 2L], collapse = ", ")
    )
  }

  covs_ativas <- covariaveis[n_niveis >= 2L]
  formula_mod <- stats::as.formula(
    paste("MORTE ~", paste(covs_ativas, collapse = " + "))
  )

  modelo <- stats::glm(
    formula = formula_mod,
    data    = df_mod,
    family  = stats::poisson(link = "log")
  )

  if (!isTRUE(modelo$converged)) {
    stop("O modelo de regressao de Poisson nao convergiu.")
  }

  vcov_robusto <- sandwich::vcovHC(modelo, type = "HC0")
  ct <- lmtest::coeftest(modelo, vcov. = vcov_robusto)

  tabela_rp <- tibble(
    termo      = rownames(ct),
    estimativa = as.numeric(ct[, 1]),
    ep_robusto = as.numeric(ct[, 2]),
    z_valor    = as.numeric(ct[, 3]),
    p_valor    = as.numeric(ct[, 4]),
    rp         = exp(estimativa),
    ic95_inf   = exp(estimativa - stats::qnorm(0.975) * ep_robusto),
    ic95_sup   = exp(estimativa + stats::qnorm(0.975) * ep_robusto)
  )

  list(
    modelo       = modelo,
    vcov_robusto = vcov_robusto,
    tabela_rp    = tabela_rp,
    n_obs        = nrow(df_mod),
    n_obitos     = sum(df_mod$MORTE),
    covariaveis  = covs_ativas,
    niveis       = lapply(df_mod[covs_ativas], levels)
  )
}

# ==============================================================================
# ORQUESTRADOR DO PIPELINE DE DADOS (PARA VALIDACAO SINTETICA E EXECUCAO REAL)
# ==============================================================================
executar_pipeline_dados <- function(df_sih, df_cnes, contrato = contrato_avc_padrao) {
  df_sih %>%
    validar_ingestao_sih() %>%
    filtrar_cohorte_avc(contrato = contrato) %>%
    vincular_cnes_seguro(df_cnes = df_cnes)
}

# ==============================================================================
# TABELA DE LETALIDADE GLOBAL E ESTRATIFICADA
# ==============================================================================
calcular_tabela_letalidade <- function(df) {
  calc_grupo <- function(data, var_col, nome_dimensao) {
    data %>%
      group_by(categoria = as.character(.data[[var_col]])) %>%
      summarise(
        n_internacoes = n(),
        n_obitos      = sum(MORTE),
        .groups       = "drop"
      ) %>%
      mutate(
        dimensao = nome_dimensao,
        pct_coorte = 100 * n_internacoes / nrow(data)
      )
  }

  global_df <- tibble(
    dimensao      = "Global",
    categoria     = "Total (Adultos >= 18 anos)",
    n_internacoes = nrow(df),
    n_obitos      = sum(df$MORTE),
    pct_coorte    = 100.0
  )

  estratos <- bind_rows(
    global_df,
    calc_grupo(df, "subtipo_avc",  "Subtipo de AVC"),
    calc_grupo(df, "faixa_etaria", "Faixa etaria"),
    calc_grupo(df, "sexo",         "Sexo"),
    calc_grupo(df, "uso_uti",      "Uso de UTI"),
    calc_grupo(df, "carater_int",  "Carater da internacao"),
    calc_grupo(df, "nat_jur_cat",  "Natureza juridica do hospital"),
    calc_grupo(df, "uti_estab",    "Disponibilidade de UTI adulto no estabelecimento")
  )

  # Intervalo de confianca exato/Wilson via prop.test para cada linha
  ic <- purrr::map2_dfr(estratos$n_obitos, estratos$n_internacoes, function(x, n) {
    pt <- stats::prop.test(x, n, correct = FALSE)
    tibble(
      letalidade_pct = 100 * x / n,
      ic95_inf_pct   = 100 * pt$conf.int[1],
      ic95_sup_pct   = 100 * pt$conf.int[2]
    )
  })

  bind_cols(estratos, ic) %>%
    select(
      dimensao, categoria, n_internacoes, pct_coorte,
      n_obitos, letalidade_pct, ic95_inf_pct, ic95_sup_pct
    )
}

# ==============================================================================
# EXECUCAO PRINCIPAL (GATE SINTETICO -> BASE REAL -> OUTPUTS)
# ==============================================================================
main <- function() {
  dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

  message("[1/4] Validando pipeline nos casos-limite sinteticos...")
  ok_sintetico <- validar_pipeline_no_sintetico(executar_pipeline_dados)
  if (!isTRUE(ok_sintetico)) {
    stop("ABORTADO: O pipeline falhou na validacao sintetica.")
  }

  # Teste adicional de politica explicita de SEXO ignorado e droplevels()
  dados_sint <- gerar_dados_sinteticos_avc()
  dados_sint$sih$SEXO[1] <- "9"
  contrato_sint <- contrato_avc_padrao
  contrato_sint$tabnet_total <- NA_integer_
  contrato_sint$tabnet_hemorragico <- NA_integer_
  contrato_sint$tabnet_isquemico <- NA_integer_
  contrato_sint$tabnet_nao_especificado <- NA_integer_
  df_sexo_ign <- executar_pipeline_dados(dados_sint$sih, dados_sint$cnes, contrato = contrato_sint)
  stopifnot("Ignorado" %in% df_sexo_ign$sexo)
  mod_sint <- ajustar_modelo_letalidade(df_sexo_ign, exigir_todas_covariaveis = FALSE)
  stopifnot("Ignorado" %in% mod_sint$niveis$sexo)
  message("      Politica explicita de SEXO ignorado e droplevels() verificada com sucesso.")

  message("[2/4] Lendo arquivos Parquet reais de MT (2023-2025)...")
  sih_real  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
  cnes_real <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

  message("[3/4] Executando pipeline modular com reconciliacao TabNet e assertr...")
  df_coorte_real <- executar_pipeline_dados(sih_real, cnes_real, contrato = contrato_avc_padrao)
  atrito_real    <- attr(df_coorte_real, "atrito")

  message("[4/4] Ajustando modelo de Poisson robusto e salvando entregas em outputs/...")
  tabela_letalidade <- calcular_tabela_letalidade(df_coorte_real)
  resultado_modelo  <- ajustar_modelo_letalidade(df_coorte_real, exigir_todas_covariaveis = TRUE)

  readr::write_csv(atrito_real,                "outputs/tabela_atrito_strobe.csv")
  readr::write_csv(tabela_letalidade,          "outputs/tabela_letalidade_estratificada.csv")
  readr::write_csv(resultado_modelo$tabela_rp, "outputs/tabela_modelo_poisson_rp.csv")

  message("Pipeline concluido com sucesso! N final = ", nrow(df_coorte_real),
          " | Obitos = ", sum(df_coorte_real$MORTE),
          " | Letalidade = ", sprintf("%.2f%%", 100 * mean(df_coorte_real$MORTE)))
}

if (sys.nframe() == 0L) {
  main()
}
