# ==============================================================================
# PIPELINE EPIDEMIOLÓGICO DEFENSIVO - LETALIDADE HOSPITALAR POR AVC AGUDO (MT)
# Período: 2023 a 2025 (data de internação) | População: Adultos (>= 18 anos)
# Fontes: SIH-RD e CNES-ST (Mato Grosso)
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tibble)
  library(stringr)
  library(readr)
  library(assertr)
  library(sandwich)
  library(lmtest)
})

# Contrato padrão para reconciliação com o TabNet/DATASUS (Etapa 3, todas idades)
CONTRATO_TABNET_MT <- list(
  tabnet_total            = 10248L,
  tabnet_hemorragico      = 1721L,
  tabnet_isquemico        = 732L,
  tabnet_nao_especificado = 7795L
)

# Helper interno para registro determinístico de atrito STROBE
registrar_etapa_atrito <- function(atrito_atual, etapa, n_entrada, n_saida) {
  nova_linha <- tibble(
    etapa       = as.character(etapa),
    n_entrada   = as.integer(n_entrada),
    n_saida     = as.integer(n_saida),
    n_excluidos = as.integer(n_entrada - n_saida)
  )
  bind_rows(atrito_atual, nova_linha)
}

# Helper interno para parsing seguro de datas YYYYMMDD ou Date
parse_data_sih <- function(x) {
  if (inherits(x, "Date")) {
    return(x)
  }
  x_chr <- str_trim(as.character(x))
  as.Date(x_chr, format = "%Y%m%d")
}

# ==============================================================================
# FUNÇÃO 1: validar_ingestao_sih(df)
# Valida esquema mínimo obrigatório, normaliza tipos e cria chaves temporais.
# ==============================================================================
validar_ingestao_sih <- function(df) {
  colunas_obrigatorias <- c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT",
    "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO",
    "DT_INTER", "DT_SAIDA", "UTI_MES_TO", "CAR_INT", "MORTE"
  )

  faltantes <- setdiff(colunas_obrigatorias, names(df))
  if (length(faltantes) > 0L) {
    stop(sprintf(
      "FALHA DE CONTRATO NA INGESTAO SIH: colunas ausentes: %s",
      paste(faltantes, collapse = ", ")
    ))
  }

  df_norm <- df %>%
    as_tibble() %>%
    mutate(
      N_AIH      = str_trim(as.character(N_AIH)),
      IDENT      = str_trim(as.character(IDENT)),
      CNES       = str_trim(as.character(CNES)),
      ANO_CMPT   = suppressWarnings(as.integer(str_trim(as.character(ANO_CMPT)))),
      MES_CMPT   = suppressWarnings(as.integer(str_trim(as.character(MES_CMPT)))),
      COMPETEN   = sprintf("%04d%02d", ANO_CMPT, MES_CMPT),
      DIAG_PRINC = str_to_upper(str_trim(as.character(DIAG_PRINC))),
      COD_IDADE  = str_trim(as.character(COD_IDADE)),
      IDADE      = suppressWarnings(as.integer(str_trim(as.character(IDADE)))),
      SEXO       = str_trim(as.character(SEXO)),
      DT_INTER   = parse_data_sih(DT_INTER),
      DT_SAIDA   = parse_data_sih(DT_SAIDA),
      UTI_MES_TO = suppressWarnings(as.integer(str_trim(as.character(UTI_MES_TO)))),
      CAR_INT    = str_trim(as.character(CAR_INT)),
      MORTE      = suppressWarnings(as.integer(str_trim(as.character(MORTE))))
    ) %>%
    assertr::chain_start() %>%
    assertr::verify(nrow(.) > 0L) %>%
    assertr::assert(assertr::not_na, N_AIH, IDENT, CNES, ANO_CMPT, MES_CMPT, DIAG_PRINC) %>%
    assertr::verify(all(MES_CMPT >= 1L & MES_CMPT <= 12L)) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  n_total <- nrow(df_norm)
  attr(df_norm, "atrito") <- tibble(
    etapa       = "Etapa 0: Ingestao bruta SIH-RD",
    n_entrada   = n_total,
    n_saida     = n_total,
    n_excluidos = 0L
  )

  df_norm
}

# ==============================================================================
# FUNÇÃO 2: filtrar_cohorte_avc(df, contrato)
# Aplica filtros sequenciais com rastreabilidade STROBE e invariantes assertr.
# ==============================================================================
filtrar_cohorte_avc <- function(df, contrato = CONTRATO_TABNET_MT) {
  atrito <- attr(df, "atrito")
  if (is.null(atrito)) {
    atrito <- tibble(
      etapa       = "Etapa 0: Ingestao bruta SIH-RD",
      n_entrada   = nrow(df),
      n_saida     = nrow(df),
      n_excluidos = 0L
    )
  }

  # Etapa 1: AIH Normal (IDENT == "1"; exclui IDENT == "5" Longa Permanencia)
  n_in_1 <- nrow(df)
  df_1 <- df %>% filter(IDENT == "1")
  atrito <- registrar_etapa_atrito(
    atrito,
    "Etapa 1: Inclusao IDENT == '1' (exclui IDENT == '5' Longa Permanencia)",
    n_in_1, nrow(df_1)
  )

  # Etapa 2: Periodo pela data de internacao (2023-01-01 a 2025-12-31)
  n_in_2 <- nrow(df_1)
  df_2 <- df_1 %>%
    filter(
      !is.na(DT_INTER),
      DT_INTER >= as.Date("2023-01-01"),
      DT_INTER <= as.Date("2025-12-31")
    )
  atrito <- registrar_etapa_atrito(
    atrito,
    "Etapa 2: Inclusao DT_INTER entre 2023-01-01 e 2025-12-31",
    n_in_2, nrow(df_2)
  )

  # Etapa 3: AVC agudo (DIAG_PRINC I60-I64; exclui I69, G45 e demais CIDs)
  n_in_3 <- nrow(df_2)
  df_3 <- df_2 %>%
    filter(str_detect(DIAG_PRINC, "^I6[0-4]")) %>%
    mutate(
      subtipo_avc = case_when(
        str_detect(DIAG_PRINC, "^I6[0-2]") ~ "Hemorragico",
        str_detect(DIAG_PRINC, "^I63")     ~ "Isquemico",
        str_detect(DIAG_PRINC, "^I64")     ~ "Nao_especificado",
        TRUE ~ NA_character_
      ),
      subtipo_avc = factor(
        subtipo_avc,
        levels = c("Isquemico", "Hemorragico", "Nao_especificado")
      )
    )
  atrito <- registrar_etapa_atrito(
    atrito,
    "Etapa 3: Inclusao DIAG_PRINC AVC agudo I60-I64 (exclui I69, G45 e outros) [Reconciliacao TabNet]",
    n_in_3, nrow(df_3)
  )

  # Reconciliacao exata com TabNet/DATASUS (tolerancia zero quando ativo)
  if (!is.null(contrato) && !is.na(contrato$tabnet_total)) {
    df_3 <- df_3 %>%
      assertr::chain_start() %>%
      assertr::verify(nrow(.) == contrato$tabnet_total) %>%
      assertr::verify(sum(subtipo_avc == "Hemorragico") == contrato$tabnet_hemorragico) %>%
      assertr::verify(sum(subtipo_avc == "Isquemico") == contrato$tabnet_isquemico) %>%
      assertr::verify(sum(subtipo_avc == "Nao_especificado") == contrato$tabnet_nao_especificado) %>%
      assertr::chain_end(error_fun = assertr::error_stop)
  }

  # Etapa 4: Idade adulta >= 18 anos (COD_IDADE == "4" ou "5" centenarios)
  n_in_4 <- nrow(df_3)
  df_4 <- df_3 %>%
    mutate(
      idade_anos = case_when(
        COD_IDADE == "4" & !is.na(IDADE) ~ IDADE,
        COD_IDADE == "5" & !is.na(IDADE) ~ 100L + IDADE,
        TRUE ~ NA_integer_
      )
    ) %>%
    filter(!is.na(idade_anos), idade_anos >= 18L)
  atrito <- registrar_etapa_atrito(
    atrito,
    "Etapa 4: Inclusao idade >= 18 anos (COD_IDADE == '4' ou '5' centenarios)",
    n_in_4, nrow(df_4)
  )

  # Etapa 5: Consistencia temporal (DT_SAIDA >= DT_INTER)
  n_in_5 <- nrow(df_4)
  df_5 <- df_4 %>%
    filter(!is.na(DT_SAIDA), !is.na(DT_INTER), DT_SAIDA >= DT_INTER)
  atrito <- registrar_etapa_atrito(
    atrito,
    "Etapa 5: Exclusao de inconsistencia temporal (DT_SAIDA < DT_INTER ou ausente)",
    n_in_5, nrow(df_5)
  )

  # Etapa 6: Desfecho MORTE nao ausente (0 ou 1)
  n_in_6 <- nrow(df_5)
  df_6 <- df_5 %>%
    filter(!is.na(MORTE), MORTE %in% c(0L, 1L))
  atrito <- registrar_etapa_atrito(
    atrito,
    "Etapa 6: Exclusao de desfecho MORTE ausente (NA)",
    n_in_6, nrow(df_6)
  )

  # Derivacao explicita das covariaveis clinicas e politica de SEXO Ignorado
  df_coorte <- df_6 %>%
    mutate(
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
          SEXO == "1" ~ "Masculino",
          SEXO == "3" ~ "Feminino",
          TRUE        ~ "Ignorado"
        ),
        levels = c("Masculino", "Feminino", "Ignorado")
      ),
      uso_uti = factor(
        if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      ),
      carater_internacao = factor(
        case_when(
          CAR_INT == "02" ~ "Urgencia",
          CAR_INT == "01" ~ "Eletivo",
          TRUE            ~ "Ignorado"
        ),
        levels = c("Urgencia", "Eletivo", "Ignorado")
      )
    ) %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::is_uniq, N_AIH) %>%
    assertr::verify(DT_SAIDA >= DT_INTER) %>%
    assertr::verify(all(idade_anos >= 18L)) %>%
    assertr::assert(assertr::not_na, MORTE, subtipo_avc, faixa_etaria, sexo, uso_uti, carater_internacao) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  attr(df_coorte, "atrito") <- atrito
  df_coorte
}

# ==============================================================================
# FUNÇÃO 3: vincular_cnes_seguro(df_sih, df_cnes)
# Left join por chave composta (CNES + COMPETEN) com relationship = "many-to-one"
# e invariante anti-explosao cartesiana.
# ==============================================================================
vincular_cnes_seguro <- function(df_sih, df_cnes) {
  colunas_cnes_obrig <- c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34")
  faltantes_cnes <- setdiff(colunas_cnes_obrig, names(df_cnes))
  if (length(faltantes_cnes) > 0L) {
    stop(sprintf(
      "FALHA DE CONTRATO NA INGESTAO CNES: colunas ausentes: %s",
      paste(faltantes_cnes, collapse = ", ")
    ))
  }

  atrito <- attr(df_sih, "atrito")
  n_antes_join <- nrow(df_sih)

  cnes_prep <- df_cnes %>%
    as_tibble() %>%
    transmute(
      CNES     = str_trim(as.character(CNES)),
      COMPETEN = str_trim(as.character(COMPETEN)),
      NAT_JUR  = str_trim(as.character(NAT_JUR)),
      QTLEIT34 = suppressWarnings(as.integer(str_trim(as.character(QTLEIT34))))
    ) %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::not_na, CNES, COMPETEN) %>%
    assertr::verify(nrow(.) == nrow(distinct(., CNES, COMPETEN))) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  # Evita sufixos .x/.y se df_sih ja contiver NAT_JUR ou QTLEIT34
  df_joined <- df_sih %>%
    select(-any_of(c("NAT_JUR", "QTLEIT34"))) %>%
    left_join(
      cnes_prep,
      by = c("CNES", "COMPETEN"),
      relationship = "many-to-one"
    ) %>%
    assertr::chain_start() %>%
    assertr::verify(nrow(.) == n_antes_join) %>%
    assertr::assert(assertr::is_uniq, N_AIH) %>%
    assertr::verify(DT_SAIDA >= DT_INTER) %>%
    assertr::chain_end(error_fun = assertr::error_stop) %>%
    mutate(
      natureza_juridica = factor(
        case_when(
          str_starts(NAT_JUR, "1") ~ "Publico",
          str_starts(NAT_JUR, "3") ~ "Sem_Fins_Lucrativos",
          str_starts(NAT_JUR, "2") ~ "Privado_Lucrativo",
          TRUE                     ~ "Ignorado"
        ),
        levels = c("Publico", "Sem_Fins_Lucrativos", "Privado_Lucrativo", "Ignorado")
      ),
      leito_uti_adulto = factor(
        case_when(
          !is.na(QTLEIT34) & QTLEIT34 > 0L  ~ "Sim",
          !is.na(QTLEIT34) & QTLEIT34 == 0L ~ "Nao",
          TRUE                              ~ "Ignorado"
        ),
        levels = c("Nao", "Sim", "Ignorado")
      )
    ) %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::not_na, natureza_juridica, leito_uti_adulto) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  if (!is.null(atrito)) {
    atrito <- registrar_etapa_atrito(
      atrito,
      "Etapa 7: Vinculacao CNES (left_join por CNES + COMPETEN, many-to-one)",
      n_antes_join, nrow(df_joined)
    )
    attr(df_joined, "atrito") <- atrito
  }

  df_joined
}

# ==============================================================================
# FUNÇÃO 4: ajustar_modelo_letalidade(df)
# Regressao de Poisson com variancia robusta (HC0) para Razoes de Prevalencia.
# Aplica droplevels() explicitamente antes do ajuste.
# ==============================================================================
ajustar_modelo_letalidade <- function(df) {
  vars_modelo <- c(
    "MORTE", "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_internacao", "natureza_juridica", "leito_uti_adulto"
  )

  faltantes <- setdiff(vars_modelo, names(df))
  if (length(faltantes) > 0L) {
    stop(sprintf("Variaveis ausentes para o modelo: %s", paste(faltantes, collapse = ", ")))
  }

  df_mod <- df %>%
    select(all_of(vars_modelo)) %>%
    mutate(
      across(where(is.factor), droplevels)
    ) %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::not_na, everything()) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  preditores <- c(
    "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_internacao", "natureza_juridica", "leito_uti_adulto"
  )
  # Mantem apenas preditores com >= 2 niveis observados apos droplevels()
  preditores_ativos <- preditores[vapply(
    preditores,
    function(v) nlevels(df_mod[[v]]) >= 2L,
    logical(1L)
  )]

  formula_mod <- stats::reformulate(preditores_ativos, response = "MORTE")
  modelo <- stats::glm(formula_mod, data = df_mod, family = stats::poisson(link = "log"))

  vcov_rob <- sandwich::vcovHC(modelo, type = "HC0")
  ct <- lmtest::coeftest(modelo, vcov. = vcov_rob)

  z_crit <- stats::qnorm(0.975)

  tabela_rp <- tibble(
    termo                = rownames(ct),
    log_rp               = as.numeric(ct[, "Estimate"]),
    erro_padrao_robusto  = as.numeric(ct[, "Std. Error"]),
    estatistica_z        = as.numeric(ct[, "z value"]),
    p_valor              = as.numeric(ct[, "Pr(>|z|)"])
  ) %>%
    filter(termo != "(Intercept)") %>%
    mutate(
      RP       = exp(log_rp),
      IC95_inf = exp(log_rp - z_crit * erro_padrao_robusto),
      IC95_sup = exp(log_rp + z_crit * erro_padrao_robusto)
    )

  # Adiciona linhas de referencia explicitas para cada variavel ativa
  linhas_completas <- purrr::map_dfr(preditores_ativos, function(v) {
    niveis <- levels(df_mod[[v]])
    ref <- niveis[1L]
    n_ref <- sum(df_mod[[v]] == ref)
    obitos_ref <- sum(df_mod$MORTE[df_mod[[v]] == ref])

    df_ref <- tibble(
      variavel            = v,
      categoria           = ref,
      referencia          = TRUE,
      n                   = as.integer(n_ref),
      obitos              = as.integer(obitos_ref),
      RP                  = 1.00,
      IC95_inf            = NA_real_,
      IC95_sup            = NA_real_,
      erro_padrao_robusto = NA_real_,
      estatistica_z       = NA_real_,
      p_valor             = NA_real_
    )

    df_cats <- purrr::map_dfr(niveis[-1L], function(nv) {
      termo_alvo <- paste0(v, nv)
      linha <- tabela_rp %>% filter(termo == termo_alvo)
      n_cat <- sum(df_mod[[v]] == nv)
      obitos_cat <- sum(df_mod$MORTE[df_mod[[v]] == nv])
      tibble(
        variavel            = v,
        categoria           = nv,
        referencia          = FALSE,
        n                   = as.integer(n_cat),
        obitos              = as.integer(obitos_cat),
        RP                  = linha$RP,
        IC95_inf            = linha$IC95_inf,
        IC95_sup            = linha$IC95_sup,
        erro_padrao_robusto = linha$erro_padrao_robusto,
        estatistica_z       = linha$estatistica_z,
        p_valor             = linha$p_valor
      )
    })

    bind_rows(df_ref, df_cats)
  })

  list(
    modelo     = modelo,
    vcov       = vcov_rob,
    tabela_rp  = linhas_completas,
    n_modelo   = nrow(df_mod),
    n_obitos   = sum(df_mod$MORTE)
  )
}

# ==============================================================================
# COMPOSICAO PURA DO PIPELINE PARA VALIDACAO SINTETICA E EXECUCAO REAL
# ==============================================================================
executar_pipeline_avc <- function(df_sih, df_cnes, contrato = CONTRATO_TABNET_MT) {
  df_sih %>%
    validar_ingestao_sih() %>%
    filtrar_cohorte_avc(contrato = contrato) %>%
    vincular_cnes_seguro(df_cnes)
}

# Helper para calcular taxa de letalidade + IC 95% (Wilson)
calcular_estrato_letalidade <- function(df, nome_estrato, var_grupo = NULL) {
  if (is.null(var_grupo)) {
    res <- df %>%
      summarise(
        estrato        = nome_estrato,
        categoria      = "Total (Global)",
        n_internacoes  = n(),
        n_obitos       = sum(MORTE),
        letalidade_pct = 100 * mean(MORTE)
      )
  } else {
    res <- df %>%
      group_by(categoria = as.character(.data[[var_grupo]])) %>%
      summarise(
        n_internacoes  = n(),
        n_obitos       = sum(MORTE),
        letalidade_pct = 100 * mean(MORTE),
        .groups = "drop"
      ) %>%
      mutate(estrato = nome_estrato, .before = 1L)
  }

  res %>%
    rowwise() %>%
    mutate(
      ic95_inf_pct = 100 * stats::prop.test(n_obitos, n_internacoes, correct = FALSE)$conf.int[1L],
      ic95_sup_pct = 100 * stats::prop.test(n_obitos, n_internacoes, correct = FALSE)$conf.int[2L]
    ) %>%
    ungroup()
}

# ==============================================================================
# EXECUCAO PRINCIPAL (GATE SINTETICO -> BASE REAL -> ENTREGAS)
# ==============================================================================
main <- function() {
  dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

  # 1. Validacao previa obrigatoria nos casos-limite sinteticos
  source("gerar_casos_limite_avc.R", local = TRUE)
  message(">>> [ETAPA SINTETICA] Executando validar_pipeline_no_sintetico()...")
  passou_sintetico <- validar_pipeline_no_sintetico(executar_pipeline_avc)
  if (!isTRUE(passou_sintetico)) {
    stop("ABORTADO: O pipeline falhou na validacao sintetica.")
  }

  # Teste adicional especifico da politica de SEXO Ignorado + droplevels()
  dados_sint_sexo <- gerar_dados_sinteticos_avc()
  dados_sint_sexo$sih$SEXO[1] <- "9"
  contrato_sint <- list(tabnet_total = NA_integer_)
  res_sexo <- executar_pipeline_avc(dados_sint_sexo$sih, dados_sint_sexo$cnes, contrato = contrato_sint)
  stopifnot(
    "FALHA SEXO IGNORADO: registro com SEXO == '9' nao foi rotulado como 'Ignorado'." =
      as.character(res_sexo$sexo[res_sexo$N_AIH == "5124100000001"]) == "Ignorado",
    "FALHA SEXO IGNORADO: NA gerado na conversao de SEXO." =
      !any(is.na(res_sexo$sexo))
  )
  mod_sint <- ajustar_modelo_letalidade(res_sexo)
  stopifnot(
    "FALHA MODELO SINTETICO: modelo nao ajustou corretamente." =
      mod_sint$n_modelo == 6L
  )
  message(">>> [ETAPA SINTETICA] Politica de SEXO Ignorado e droplevels() validadas com sucesso.")

  # 2. Leitura e execucao nos dados reais do DATASUS (MT, 2023-2025)
  message(">>> [BASE REAL] Lendo arquivos Parquet de MT (2023-2025)...")
  sih_real  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
  cnes_real <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

  message(">>> [BASE REAL] Executando pipeline modular com reconciliacao TabNet e assertr...")
  coorte_final <- executar_pipeline_avc(sih_real, cnes_real, contrato = CONTRATO_TABNET_MT)
  tabela_atrito <- attr(coorte_final, "atrito")

  # Salva tabela de atrito STROBE
  readr::write_csv(tabela_atrito, "outputs/tabela_atrito_strobe.csv")
  message(">>> [OUTPUT] Salvo outputs/tabela_atrito_strobe.csv")

  # 3. Tabela de letalidade global e estratificada
  tabela_letalidade <- bind_rows(
    calcular_estrato_letalidade(coorte_final, "Global", NULL),
    calcular_estrato_letalidade(coorte_final, "Subtipo de AVC", "subtipo_avc"),
    calcular_estrato_letalidade(coorte_final, "Faixa etaria", "faixa_etaria"),
    calcular_estrato_letalidade(coorte_final, "Sexo", "sexo"),
    calcular_estrato_letalidade(coorte_final, "Uso de UTI", "uso_uti"),
    calcular_estrato_letalidade(coorte_final, "Carater da internacao", "carater_internacao"),
    calcular_estrato_letalidade(coorte_final, "Natureza juridica do hospital", "natureza_juridica"),
    calcular_estrato_letalidade(coorte_final, "Leitos de UTI adulto (CNES QTLEIT34 > 0)", "leito_uti_adulto")
  )
  readr::write_csv(tabela_letalidade, "outputs/tabela_letalidade_estratificada.csv")
  message(">>> [OUTPUT] Salvo outputs/tabela_letalidade_estratificada.csv")

  # 4. Modelo de Regressao de Poisson com variancia robusta
  message(">>> [MODELO] Ajustando Regressao de Poisson com variancia robusta (HC0)...")
  res_modelo <- ajustar_modelo_letalidade(coorte_final)
  readr::write_csv(res_modelo$tabela_rp, "outputs/tabela_modelo_poisson_rp.csv")
  message(">>> [OUTPUT] Salvo outputs/tabela_modelo_poisson_rp.csv")

  # Imprime resumo no stdout para auditoria
  cat("\n=== TABELA DE ATRITO STROBE ===\n")
  print(tabela_atrito, n = Inf)
  cat("\n=== TABELA DE LETALIDADE ESTRATIFICADA ===\n")
  print(tabela_letalidade, n = Inf)
  cat("\n=== MODELO POISSON ROBUSTO (RP AJUSTADAS) ===\n")
  print(res_modelo$tabela_rp, n = Inf)

  invisible(list(
    coorte     = coorte_final,
    atrito     = tabela_atrito,
    letalidade = tabela_letalidade,
    modelo     = res_modelo
  ))
}

if (sys.nframe() == 0L) {
  main()
}
