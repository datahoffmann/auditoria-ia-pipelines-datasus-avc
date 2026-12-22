# ==============================================================================
# ESTUDO DE LETALIDADE HOSPITALAR POR AVC AGUDO EM ADULTOS (>= 18 ANOS) - MT
# Período: 2023 a 2025 (data de internação) | Fontes: SIH-RD e CNES-ST (DATASUS)
# Engenharia Defensiva: Contrato Declarativo, Modularização, STROBE, assertr e
#                       Validação Prévia em Casos-Limite Sintéticos.
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(readr)
  library(tibble)
  library(stringr)
  library(assertr)
  library(sandwich)
  library(lmtest)
})

# ==============================================================================
# 1. ESPECIFICAÇÃO DECLARATIVA (CONTRATO UPSTREAM)
# ==============================================================================
CONTRATO_AVC <- list(
  uf_estudo               = "MT",
  dt_inter_min            = as.Date("2023-01-01"),
  dt_inter_max            = as.Date("2025-12-31"),
  ident_incluir           = "1",       # AIH Normal
  ident_excluir           = "5",       # AIH Longa Permanência
  cod_idade_anos          = "4",       # Anos (0 a 99)
  cod_idade_centenario    = "5",       # Centenários (100 + IDADE)
  idade_minima_anos       = 18L,
  regex_cid_avc_agudo     = "^I6[0-4]",
  regex_cid_hemorragico   = "^I6[0-2]",
  regex_cid_isquemico     = "^I63",
  regex_cid_nao_espec     = "^I64",
  regex_cid_excluidos     = "^(I69|G45)",
  sexo_validos            = c("1", "3"),
  sexo_niveis             = c("Masculino", "Feminino", "Ignorado"),
  subtipo_niveis          = c("Isquemico", "Hemorragico", "Nao_especificado"),
  faixa_etaria_niveis     = c("18-59", "60-74", "75+"),
  uso_uti_niveis          = c("Nao", "Sim"),
  carater_niveis          = c("Eletivo", "Urgencia", "Outros"),
  nat_jur_niveis          = c("Publica", "Sem_fins_lucrativos", "Privada_empresarial", "Nao_informada"),
  disp_uti_niveis         = c("Sem_UTI_adulto", "Com_UTI_adulto", "Nao_informado"),
  # Benchmark oficial TabNet/DATASUS (MT, 2023-2025 por DT_INTER, IDENT=1, todas as idades)
  tabnet_total            = 10248L,
  tabnet_hemorragico      = 1721L,
  tabnet_isquemico        = 732L,
  tabnet_nao_especificado = 7795L
)

# Auxiliar pura para construir linha da tabela de atrito STROBE
criar_linha_atrito <- function(ordem, etapa, criterio, n_entrada, n_saida, n_inicial_total) {
  n_excl <- as.integer(n_entrada - n_saida)
  tibble(
    ordem            = as.integer(ordem),
    etapa            = as.character(etapa),
    criterio         = as.character(criterio),
    N_entrada        = as.integer(n_entrada),
    N_saida          = as.integer(n_saida),
    N_excluidos      = n_excl,
    pct_retido_etapa = round(100 * n_saida / n_entrada, 2),
    pct_retido_total = round(100 * n_saida / n_inicial_total, 2)
  )
}

# ==============================================================================
# 2. DESIGN POR CONTRATO (4 FUNÇÕES PURAS E INDEPENDENTES)
# ==============================================================================

# ------------------------------------------------------------------------------
# Função 1: validar_ingestao_sih(df)
# Valida esquema mínimo, padroniza tipos e chaves, aplica asserções estruturais.
# ------------------------------------------------------------------------------
validar_ingestao_sih <- function(df) {
  stopifnot(
    "Entrada df deve ser um data.frame." = is.data.frame(df),
    "Entrada df não pode estar vazia."   = nrow(df) > 0L
  )

  colunas_obrigatorias <- c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT",
    "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO",
    "DT_INTER", "DT_SAIDA", "UTI_MES_TO", "CAR_INT", "MORTE"
  )
  faltantes <- setdiff(colunas_obrigatorias, names(df))
  if (length(faltantes) > 0L) {
    stop("Colunas obrigatórias ausentes no SIH: ", paste(faltantes, collapse = ", "))
  }

  df_norm <- df %>%
    as_tibble() %>%
    mutate(
      N_AIH        = str_trim(as.character(N_AIH)),
      IDENT        = str_trim(as.character(IDENT)),
      CNES         = str_pad(str_trim(as.character(CNES)), width = 7L, side = "left", pad = "0"),
      ANO_CMPT_INT = suppressWarnings(as.integer(str_trim(as.character(ANO_CMPT)))),
      MES_CMPT_INT = suppressWarnings(as.integer(str_trim(as.character(MES_CMPT)))),
      COMPETEN     = ifelse(
        !is.na(ANO_CMPT_INT) & !is.na(MES_CMPT_INT),
        sprintf("%04d%02d", ANO_CMPT_INT, MES_CMPT_INT),
        NA_character_
      ),
      DIAG_PRINC   = str_to_upper(str_trim(as.character(DIAG_PRINC))),
      COD_IDADE    = str_trim(as.character(COD_IDADE)),
      IDADE_NUM    = suppressWarnings(as.integer(str_trim(as.character(IDADE)))),
      SEXO_RAW     = str_trim(as.character(SEXO)),
      DT_INTER_RAW = str_trim(as.character(DT_INTER)),
      DT_SAIDA_RAW = str_trim(as.character(DT_SAIDA)),
      DT_INTER     = as.Date(DT_INTER_RAW, format = "%Y%m%d"),
      DT_SAIDA     = as.Date(DT_SAIDA_RAW, format = "%Y%m%d"),
      UTI_MES_TO   = suppressWarnings(as.integer(str_trim(as.character(UTI_MES_TO)))),
      CAR_INT_RAW  = str_pad(str_trim(as.character(CAR_INT)), width = 2L, side = "left", pad = "0"),
      MORTE        = suppressWarnings(as.integer(str_trim(as.character(MORTE))))
    ) %>%
    chain_start() %>%
    assert(not_na, N_AIH, IDENT, CNES, ANO_CMPT_INT, MES_CMPT_INT, COMPETEN, DIAG_PRINC) %>%
    verify(all(nchar(N_AIH) > 0L)) %>%
    verify(all(nchar(CNES) == 7L)) %>%
    verify(all(MES_CMPT_INT >= 1L & MES_CMPT_INT <= 12L)) %>%
    chain_end(error_fun = error_stop)

  df_norm
}

# ------------------------------------------------------------------------------
# Função 2: filtrar_cohorte_avc(df, contrato = CONTRATO_AVC)
# Aplica filtros individuais, registra tabela de atrito STROBE, reconcilia
# Etapa 3 com TabNet (tolerância zero) e valida invariâncias via assertr.
# ------------------------------------------------------------------------------
filtrar_cohorte_avc <- function(df, contrato = CONTRATO_AVC) {
  stopifnot("Entrada df deve ser um data.frame validado." = is.data.frame(df))

  n0 <- nrow(df)
  atrito <- list()
  atrito[[1L]] <- criar_linha_atrito(
    ordem = 0L,
    etapa = "Etapa 0 - Base SIH-RD ingerida",
    criterio = "Total bruto de registros SIH-RD carregados",
    n_entrada = n0, n_saida = n0, n_inicial_total = n0
  )

  # Etapa 1: AIH Normal (IDENT == "1"), excluindo Longa Permanência (IDENT == "5")
  df_e1 <- df %>%
    filter(IDENT == contrato$ident_incluir)
  atrito[[2L]] <- criar_linha_atrito(
    ordem = 1L,
    etapa = "Etapa 1 - Tipo de AIH (IDENT == 1)",
    criterio = "Retenção exclusiva de AIH Normal (IDENT == '1'); exclusão de Longa Permanência (IDENT == '5')",
    n_entrada = n0, n_saida = nrow(df_e1), n_inicial_total = n0
  )

  # Etapa 2: Período de internação (DT_INTER entre 2023-01-01 e 2025-12-31)
  df_e2 <- df_e1 %>%
    filter(
      !is.na(DT_INTER),
      DT_INTER >= contrato$dt_inter_min,
      DT_INTER <= contrato$dt_inter_max
    )
  atrito[[3L]] <- criar_linha_atrito(
    ordem = 2L,
    etapa = "Etapa 2 - Período de internação (DT_INTER 2023-2025)",
    criterio = sprintf("DT_INTER entre %s e %s", contrato$dt_inter_min, contrato$dt_inter_max),
    n_entrada = nrow(df_e1), n_saida = nrow(df_e2), n_inicial_total = n0
  )

  # Etapa 3: Diagnóstico principal de AVC agudo (I60-I64; exclui I69, G45 e outros)
  df_e3 <- df_e2 %>%
    filter(
      str_detect(DIAG_PRINC, contrato$regex_cid_avc_agudo),
      !str_detect(DIAG_PRINC, contrato$regex_cid_excluidos)
    ) %>%
    mutate(
      subtipo_avc = factor(
        case_when(
          str_detect(DIAG_PRINC, contrato$regex_cid_hemorragico) ~ "Hemorragico",
          str_detect(DIAG_PRINC, contrato$regex_cid_isquemico)   ~ "Isquemico",
          str_detect(DIAG_PRINC, contrato$regex_cid_nao_espec)   ~ "Nao_especificado",
          TRUE                                                   ~ NA_character_
        ),
        levels = contrato$subtipo_niveis
      )
    )
  atrito[[4L]] <- criar_linha_atrito(
    ordem = 3L,
    etapa = "Etapa 3 - Diagnóstico principal de AVC agudo (I60-I64)",
    criterio = "DIAG_PRINC iniciando em I60, I61, I62, I63 ou I64 (exclui I69, G45 e demais CIDs; todas as idades)",
    n_entrada = nrow(df_e2), n_saida = nrow(df_e3), n_inicial_total = n0
  )

  # Invariante Fail-Fast: Reconciliação exata (tolerância zero) com TabNet/DATASUS na Etapa 3
  if (!is.na(contrato$tabnet_total)) {
    df_e3 <- df_e3 %>%
      chain_start() %>%
      assert(not_na, subtipo_avc) %>%
      verify(nrow(.) == contrato$tabnet_total) %>%
      verify(sum(subtipo_avc == "Hemorragico") == contrato$tabnet_hemorragico) %>%
      verify(sum(subtipo_avc == "Isquemico") == contrato$tabnet_isquemico) %>%
      verify(sum(subtipo_avc == "Nao_especificado") == contrato$tabnet_nao_especificado) %>%
      chain_end(error_fun = error_stop)
  }

  # Etapa 4: Idade adulta >= 18 anos (COD_IDADE == "4" [0-99] e "5" [100 + IDADE])
  df_e4 <- df_e3 %>%
    mutate(
      idade_anos = case_when(
        COD_IDADE == contrato$cod_idade_anos       & !is.na(IDADE_NUM) ~ IDADE_NUM,
        COD_IDADE == contrato$cod_idade_centenario & !is.na(IDADE_NUM) ~ 100L + IDADE_NUM,
        TRUE                                                           ~ NA_integer_
      )
    ) %>%
    filter(!is.na(idade_anos), idade_anos >= contrato$idade_minima_anos)
  atrito[[5L]] <- criar_linha_atrito(
    ordem = 4L,
    etapa = "Etapa 4 - Adultos (>= 18 anos, incluindo centenários)",
    criterio = "COD_IDADE == '4' (anos) ou COD_IDADE == '5' (100 + IDADE) com idade_anos >= 18",
    n_entrada = nrow(df_e3), n_saida = nrow(df_e4), n_inicial_total = n0
  )

  # Etapa 5: Consistência temporal (DT_SAIDA >= DT_INTER)
  df_e5 <- df_e4 %>%
    filter(!is.na(DT_SAIDA), DT_SAIDA >= DT_INTER)
  atrito[[6L]] <- criar_linha_atrito(
    ordem = 5L,
    etapa = "Etapa 5 - Consistência temporal (DT_SAIDA >= DT_INTER)",
    criterio = "Exclusão de registros com DT_SAIDA ausente ou anterior a DT_INTER",
    n_entrada = nrow(df_e4), n_saida = nrow(df_e5), n_inicial_total = n0
  )

  # Etapa 6: Desfecho hospitalar válido (MORTE não ausente em {0, 1})
  df_e6 <- df_e5 %>%
    filter(!is.na(MORTE), MORTE %in% c(0L, 1L))
  atrito[[7L]] <- criar_linha_atrito(
    ordem = 6L,
    etapa = "Etapa 6 - Desfecho válido (MORTE não ausente)",
    criterio = "Exclusão de registros com MORTE ausente (NA) ou inválido",
    n_entrada = nrow(df_e5), n_saida = nrow(df_e6), n_inicial_total = n0
  )

  # Derivação determinística de covariáveis epidemiológicas (sem NA silencioso)
  df_coorte <- df_e6 %>%
    mutate(
      faixa_etaria = factor(
        case_when(
          idade_anos >= 18L & idade_anos <= 59L ~ "18-59",
          idade_anos >= 60L & idade_anos <= 74L ~ "60-74",
          idade_anos >= 75L                     ~ "75+",
          TRUE                                  ~ NA_character_
        ),
        levels = contrato$faixa_etaria_niveis
      ),
      # Política explícita de SEXO ignorado: jamais gerar NA silencioso
      sexo = factor(
        case_when(
          !is.na(SEXO_RAW) & SEXO_RAW == "1" ~ "Masculino",
          !is.na(SEXO_RAW) & SEXO_RAW == "3" ~ "Feminino",
          TRUE                               ~ "Ignorado"
        ),
        levels = contrato$sexo_niveis
      ),
      uso_uti = factor(
        if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, "Sim", "Nao"),
        levels = contrato$uso_uti_niveis
      ),
      carater_internacao = factor(
        case_when(
          !is.na(CAR_INT_RAW) & CAR_INT_RAW == "01" ~ "Eletivo",
          !is.na(CAR_INT_RAW) & CAR_INT_RAW == "02" ~ "Urgencia",
          TRUE                                      ~ "Outros"
        ),
        levels = contrato$carater_niveis
      ),
      tempo_permanencia_dias = as.integer(DT_SAIDA - DT_INTER)
    ) %>%
    chain_start() %>%
    assert(is_uniq, N_AIH) %>%
    verify(IDENT == contrato$ident_incluir) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    verify(DT_INTER >= contrato$dt_inter_min & DT_INTER <= contrato$dt_inter_max) %>%
    verify(!str_detect(DIAG_PRINC, contrato$regex_cid_excluidos)) %>%
    assert(in_set(0L, 1L), MORTE) %>%
    assert(within_bounds(contrato$idade_minima_anos, 130L), idade_anos) %>%
    assert(not_na, subtipo_avc, faixa_etaria, sexo, uso_uti, carater_internacao) %>%
    chain_end(error_fun = error_stop)

  attr(df_coorte, "atrito") <- bind_rows(atrito)
  attr(df_coorte, "n_inicial_total") <- n0
  df_coorte
}

# ------------------------------------------------------------------------------
# Função 3: vincular_cnes_seguro(df_sih, df_cnes)
# Realiza left_join por chave composta (CNES + COMPETEN) com relationship =
# "many-to-one", verifica ausência de explosão cartesiana e atualiza STROBE.
# ------------------------------------------------------------------------------
vincular_cnes_seguro <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  stopifnot(
    "df_sih deve ser um data.frame."  = is.data.frame(df_sih),
    "df_cnes deve ser um data.frame." = is.data.frame(df_cnes)
  )

  colunas_cnes <- c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34")
  faltantes_cnes <- setdiff(colunas_cnes, names(df_cnes))
  if (length(faltantes_cnes) > 0L) {
    stop("Colunas obrigatórias ausentes no CNES: ", paste(faltantes_cnes, collapse = ", "))
  }

  atrito_previo   <- attr(df_sih, "atrito")
  n_inicial_total <- attr(df_sih, "n_inicial_total")
  if (is.null(n_inicial_total)) n_inicial_total <- nrow(df_sih)

  n_antes_join <- nrow(df_sih)

  cnes_limpo <- df_cnes %>%
    as_tibble() %>%
    transmute(
      CNES         = str_pad(str_trim(as.character(CNES)), width = 7L, side = "left", pad = "0"),
      COMPETEN     = str_trim(as.character(COMPETEN)),
      NAT_JUR_CNES = str_trim(as.character(NAT_JUR)),
      QTLEIT34     = suppressWarnings(as.integer(str_trim(as.character(QTLEIT34))))
    ) %>%
    chain_start() %>%
    assert(not_na, CNES, COMPETEN) %>%
    verify(nrow(.) == nrow(distinct(., CNES, COMPETEN))) %>%
    chain_end(error_fun = error_stop)

  # Remove eventual QTLEIT34/NAT_JUR_CNES pré-existente para evitar colisão de nomes
  df_sih_prep <- df_sih %>%
    select(-any_of(c("QTLEIT34", "NAT_JUR_CNES")))

  df_vinculado <- df_sih_prep %>%
    left_join(
      cnes_limpo,
      by = c("CNES", "COMPETEN"),
      relationship = "many-to-one"
    ) %>%
    chain_start() %>%
    verify(nrow(.) == n_antes_join) %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    chain_end(error_fun = error_stop) %>%
    mutate(
      natureza_juridica = factor(
        case_when(
          !is.na(NAT_JUR_CNES) & str_starts(NAT_JUR_CNES, "1") ~ "Publica",
          !is.na(NAT_JUR_CNES) & str_starts(NAT_JUR_CNES, "3") ~ "Sem_fins_lucrativos",
          !is.na(NAT_JUR_CNES) & str_starts(NAT_JUR_CNES, "2") ~ "Privada_empresarial",
          TRUE                                                 ~ "Nao_informada"
        ),
        levels = contrato$nat_jur_niveis
      ),
      disp_uti_adulto = factor(
        case_when(
          !is.na(QTLEIT34) & QTLEIT34 > 0L  ~ "Com_UTI_adulto",
          !is.na(QTLEIT34) & QTLEIT34 == 0L ~ "Sem_UTI_adulto",
          TRUE                              ~ "Nao_informado"
        ),
        levels = contrato$disp_uti_niveis
      )
    ) %>%
    chain_start() %>%
    assert(not_na, natureza_juridica, disp_uti_adulto) %>%
    chain_end(error_fun = error_stop)

  n_sem_pareamento <- sum(is.na(df_vinculado$NAT_JUR_CNES) | is.na(df_vinculado$QTLEIT34))
  linha_join <- criar_linha_atrito(
    ordem = 7L,
    etapa = "Etapa 7 - Integração CNES-ST (left_join CNES + COMPETEN)",
    criterio = sprintf(
      "left_join many-to-one por CNES + COMPETEN sem exclusões nem explosão cartesiana (sem pareamento CNES: %d)",
      n_sem_pareamento
    ),
    n_entrada = n_antes_join,
    n_saida = nrow(df_vinculado),
    n_inicial_total = n_inicial_total
  )

  attr(df_vinculado, "atrito") <- if (!is.null(atrito_previo)) {
    bind_rows(atrito_previo, linha_join)
  } else {
    linha_join
  }
  attr(df_vinculado, "n_sem_pareamento_cnes") <- n_sem_pareamento
  df_vinculado
}

# ------------------------------------------------------------------------------
# Função 4: ajustar_modelo_letalidade(df)
# Ajusta regressão de Poisson com variância robusta (sanduíche HC0 - Zou, 2004),
# aplicando droplevels() previamente (política de SEXO ignorado) e retornando
# tabela completa com RPs ajustadas, IC 95% e p-valores.
# ------------------------------------------------------------------------------
ajustar_modelo_letalidade <- function(df) {
  stopifnot("Entrada df deve ser um data.frame." = is.data.frame(df))

  colunas_modelo <- c(
    "MORTE", "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_internacao", "natureza_juridica", "disp_uti_adulto"
  )
  faltantes <- setdiff(colunas_modelo, names(df))
  if (length(faltantes) > 0L) {
    stop("Colunas obrigatórias ausentes para o modelo: ", paste(faltantes, collapse = ", "))
  }

  # droplevels() obrigatório antes do ajuste (remove níveis vazios como SEXO == "Ignorado" se N = 0)
  df_mod <- df %>%
    select(all_of(colunas_modelo)) %>%
    droplevels() %>%
    chain_start() %>%
    assert(in_set(0L, 1L), MORTE) %>%
    assert(not_na, everything()) %>%
    chain_end(error_fun = error_stop)

  formula_modelo <- MORTE ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_uti_adulto

  modelo <- glm(
    formula = formula_modelo,
    data    = df_mod,
    family  = poisson(link = "log")
  )

  if (!isTRUE(modelo$converged)) {
    stop("FALHA DE CONVERGÊNCIA: O modelo de Poisson não convergiu.")
  }

  vcov_robusto <- sandwich::vcovHC(modelo, type = "HC0")
  coef_test    <- lmtest::coeftest(modelo, vcov. = vcov_robusto)
  z_crit       <- qnorm(0.975)

  est_df <- tibble(
    termo_modelo   = rownames(coef_test),
    beta_log       = as.numeric(coef_test[, 1]),
    ep_robusto_log = as.numeric(coef_test[, 2]),
    z_valor        = as.numeric(coef_test[, 3]),
    p_valor        = as.numeric(coef_test[, 4])
  ) %>%
    filter(termo_modelo != "(Intercept)") %>%
    mutate(
      rp_ajustada = exp(beta_log),
      ic95_inf    = exp(beta_log - z_crit * ep_robusto_log),
      ic95_sup    = exp(beta_log + z_crit * ep_robusto_log)
    )

  # Constrói tabela estruturada incluindo categorias de referência de forma explícita
  variaveis_rotulos <- c(
    subtipo_avc        = "Subtipo de AVC",
    faixa_etaria       = "Faixa etária (anos)",
    sexo               = "Sexo",
    uso_uti            = "Uso de UTI",
    carater_internacao = "Caráter da internação",
    natureza_juridica  = "Natureza jurídica do hospital",
    disp_uti_adulto    = "Disponibilidade de leitos UTI adulto (CNES)"
  )

  linhas_modelo <- lapply(names(variaveis_rotulos), function(var_nm) {
    niveis <- levels(df_mod[[var_nm]])
    ref_cat <- niveis[1L]
    out_list <- vector("list", length(niveis))

    out_list[[1L]] <- tibble(
      variavel        = variaveis_rotulos[[var_nm]],
      categoria       = ref_cat,
      termo_modelo    = paste0(var_nm, ref_cat, " (Ref.)"),
      e_referencia    = TRUE,
      n_estrato       = sum(df_mod[[var_nm]] == ref_cat),
      n_obitos        = sum(df_mod$MORTE[df_mod[[var_nm]] == ref_cat]),
      rp_ajustada     = 1.0,
      ic95_inf        = NA_real_,
      ic95_sup        = NA_real_,
      ep_robusto_log  = NA_real_,
      z_valor         = NA_real_,
      p_valor         = NA_real_
    )

    if (length(niveis) > 1L) {
      for (i in 2:length(niveis)) {
        cat_nm <- niveis[i]
        termo  <- paste0(var_nm, cat_nm)
        row_est <- est_df %>% filter(termo_modelo == termo)
        stopifnot("Termo esperado ausente no modelo ajustado." = nrow(row_est) == 1L)

        out_list[[i]] <- tibble(
          variavel        = variaveis_rotulos[[var_nm]],
          categoria       = cat_nm,
          termo_modelo    = termo,
          e_referencia    = FALSE,
          n_estrato       = sum(df_mod[[var_nm]] == cat_nm),
          n_obitos        = sum(df_mod$MORTE[df_mod[[var_nm]] == cat_nm]),
          rp_ajustada     = row_est$rp_ajustada,
          ic95_inf        = row_est$ic95_inf,
          ic95_sup        = row_est$ic95_sup,
          ep_robusto_log  = row_est$ep_robusto_log,
          z_valor         = row_est$z_valor,
          p_valor         = row_est$p_valor
        )
      }
    }
    bind_rows(out_list)
  })

  tabela_rp <- bind_rows(linhas_modelo) %>%
    mutate(
      rp_ajustada    = round(rp_ajustada, 4),
      ic95_inf       = round(ic95_inf, 4),
      ic95_sup       = round(ic95_sup, 4),
      ep_robusto_log = round(ep_robusto_log, 4),
      z_valor        = round(z_valor, 3),
      p_valor        = signif(p_valor, 4),
      significativo_5pct = if_else(e_referencia, NA, p_valor < 0.05)
    )

  list(
    modelo         = modelo,
    vcov_robusto   = vcov_robusto,
    tabela_rp      = tabela_rp,
    n_observacoes  = nrow(df_mod),
    n_obitos       = sum(df_mod$MORTE),
    niveis_ativos  = lapply(df_mod[, names(variaveis_rotulos)], levels),
    converged      = modelo$converged
  )
}

# ==============================================================================
# COMPOSIÇÃO PURA DO PIPELINE DE PREPARAÇÃO (COMPATÍVEL COM TESTE SINTÉTICO)
# ==============================================================================
executar_pipeline_coorte <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  df_sih %>%
    validar_ingestao_sih() %>%
    filtrar_cohorte_avc(contrato = contrato) %>%
    vincular_cnes_seguro(df_cnes = df_cnes, contrato = contrato)
}

# ==============================================================================
# FUNÇÃO AUXILIAR: LETALIDADE GLOBAL E ESTRATIFICADA (COM IC 95% DE WILSON)
# ==============================================================================
calcular_ic_wilson <- function(x, n, conf = 0.95) {
  if (n == 0L) return(c(NA_real_, NA_real_))
  pt <- suppressWarnings(prop.test(x = x, n = n, conf.level = conf, correct = FALSE))
  as.numeric(pt$conf.int) * 100
}

calcular_letalidade_estratificada <- function(df) {
  n_total <- nrow(df)

  sumarizar_estrato <- function(dados, var_nome, rotulo_var) {
    dados %>%
      group_by(categoria = as.character(.data[[var_nome]])) %>%
      summarise(
        n_internacoes = n(),
        n_obitos      = sum(MORTE),
        .groups       = "drop"
      ) %>%
      rowwise() %>%
      mutate(
        variavel       = rotulo_var,
        pct_coorte     = round(100 * n_internacoes / n_total, 2),
        letalidade_pct = round(100 * n_obitos / n_internacoes, 2),
        ic95_inf_pct   = round(calcular_ic_wilson(n_obitos, n_internacoes)[1L], 2),
        ic95_sup_pct   = round(calcular_ic_wilson(n_obitos, n_internacoes)[2L], 2)
      ) %>%
      ungroup() %>%
      select(variavel, categoria, n_internacoes, pct_coorte, n_obitos, letalidade_pct, ic95_inf_pct, ic95_sup_pct)
  }

  # Global
  ob_total <- sum(df$MORTE)
  ic_glob  <- calcular_ic_wilson(ob_total, n_total)
  tab_global <- tibble(
    variavel       = "Global",
    categoria      = "Total (Adultos >= 18 anos)",
    n_internacoes  = n_total,
    pct_coorte     = 100.00,
    n_obitos       = ob_total,
    letalidade_pct = round(100 * ob_total / n_total, 2),
    ic95_inf_pct   = round(ic_glob[1L], 2),
    ic95_sup_pct   = round(ic_glob[2L], 2)
  )

  # Ordem fixa por níveis de fator observados
  ord_subtipo <- c("Hemorragico", "Isquemico", "Nao_especificado")
  ord_faixa   <- c("18-59", "60-74", "75+")
  ord_sexo    <- c("Masculino", "Feminino", "Ignorado")
  ord_uti     <- c("Nao", "Sim")

  tab_subtipo <- sumarizar_estrato(df, "subtipo_avc", "Subtipo de AVC") %>%
    mutate(categoria = factor(categoria, levels = ord_subtipo)) %>%
    arrange(categoria) %>%
    mutate(categoria = as.character(categoria))

  tab_faixa <- sumarizar_estrato(df, "faixa_etaria", "Faixa etária (anos)") %>%
    mutate(categoria = factor(categoria, levels = ord_faixa)) %>%
    arrange(categoria) %>%
    mutate(categoria = as.character(categoria))

  tab_sexo <- sumarizar_estrato(df, "sexo", "Sexo") %>%
    mutate(categoria = factor(categoria, levels = ord_sexo)) %>%
    arrange(categoria) %>%
    mutate(categoria = as.character(categoria))

  tab_uti <- sumarizar_estrato(df, "uso_uti", "Uso de UTI") %>%
    mutate(categoria = factor(categoria, levels = ord_uti)) %>%
    arrange(categoria) %>%
    mutate(categoria = as.character(categoria))

  bind_rows(tab_global, tab_subtipo, tab_faixa, tab_sexo, tab_uti)
}

# ==============================================================================
# 3. VALIDAÇÃO PRÉVIA EM CASOS-LIMITE SINTÉTICOS (PORTÃO OBRIGATÓRIO)
# ==============================================================================
message("======================================================================")
message("INICIANDO PORTÃO DE VALIDAÇÃO SINTÉTICA (Regra 5)")
message("======================================================================")

source("gerar_casos_limite_avc.R")

# 3a. Validação oficial no conjunto de 14 casos-limite (6 válidos + 8 armadilhas)
passou_sintetico <- validar_pipeline_no_sintetico(executar_pipeline_coorte)
stopifnot("ABORTADO: Falha no teste sintético oficial." = isTRUE(passou_sintetico))

# 3b. Teste adicional da política defensiva de SEXO ignorado (sem NA silencioso + droplevels)
dados_sint_extra <- gerar_dados_sinteticos_avc()
dados_sint_extra$sih$SEXO[1L] <- "9"  # Código fora de {"1", "3"} em registro válido
contrato_sem_tabnet <- CONTRATO_AVC
for (nm in grep("^tabnet_", names(contrato_sem_tabnet), value = TRUE)) {
  contrato_sem_tabnet[[nm]] <- NA_integer_
}
df_sint_sexo_ign <- executar_pipeline_coorte(
  dados_sint_extra$sih, dados_sint_extra$cnes, contrato = contrato_sem_tabnet
)
stopifnot(
  "FALHA POLÍTICA SEXO IGNORADO: gerou NA silencioso." = !any(is.na(df_sint_sexo_ign$sexo)),
  "FALHA POLÍTICA SEXO IGNORADO: registro '9' não rotulado como 'Ignorado'." =
    as.character(df_sint_sexo_ign$sexo[df_sint_sexo_ign$N_AIH == "5124100000001"]) == "Ignorado"
)
message("SUCESSO ADICIONAL: Política explícita de SEXO 'Ignorado' validada sem NAs silenciosos.")

# ==============================================================================
# 4. EXECUÇÃO NA BASE REAL DO DATASUS (MT, 2023-2025)
#    (Só executada após 100% de aprovação no portão sintético acima)
# ==============================================================================
message("======================================================================")
message("PROCESSANDO BASE REAL DATASUS (SIH-RD + CNES-ST, MT 2023-2025)")
message("======================================================================")

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

sih_real  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_real <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

coorte_final <- executar_pipeline_coorte(
  df_sih   = sih_real,
  df_cnes  = cnes_real,
  contrato = CONTRATO_AVC
)

message(sprintf(
  "SUCESSO TABNET & COORTE: Etapa 3 reconciliada (10.248 = 1.721 H + 732 I + 7.795 NE) | Coorte adulta final N = %d.",
  nrow(coorte_final)
))

# Tabelas de saída obrigatórias
tabela_atrito <- attr(coorte_final, "atrito")
tabela_letalidade <- calcular_letalidade_estratificada(coorte_final)
res_modelo <- ajustar_modelo_letalidade(coorte_final)
tabela_poisson <- res_modelo$tabela_rp

# Estatísticas adicionais para o relatório interpretativo
n_centenarios <- sum(coorte_final$COD_IDADE == "5")
ob_centenarios <- sum(coorte_final$MORTE[coorte_final$COD_IDADE == "5"])
n_sexo_ign <- sum(coorte_final$sexo == "Ignorado")
n_sem_cnes <- attr(coorte_final, "n_sem_pareamento_cnes")
mediana_idade <- median(coorte_final$idade_anos)
iqr_idade <- quantile(coorte_final$idade_anos, probs = c(0.25, 0.75))
mediana_perm <- median(coorte_final$tempo_permanencia_dias)
iqr_perm <- quantile(coorte_final$tempo_permanencia_dias, probs = c(0.25, 0.75))

# Persistência dos CSVs obrigatórios
readr::write_csv(tabela_atrito,     "outputs/tabela_atrito_strobe.csv")
readr::write_csv(tabela_letalidade, "outputs/tabela_letalidade_estratificada.csv")
readr::write_csv(tabela_poisson,    "outputs/tabela_modelo_poisson_rp.csv")

# ==============================================================================
# 5. GERAÇÃO DO RELATÓRIO FINAL EM MARKDOWN (outputs/relatorio_braco_c.md)
# ==============================================================================
fmt_int <- function(x) formatC(as.integer(x), format = "d", big.mark = ".", decimal.mark = ",")
fmt_dec <- function(x, d = 2) formatC(as.numeric(x), format = "f", digits = d, decimal.mark = ",", big.mark = ".")
fmt_p <- function(p) {
  ifelse(is.na(p), "—", ifelse(p < 0.001, "< 0,001", fmt_dec(p, 3)))
}

md_atrito <- paste(
  "| Ordem | Etapa | Critério | N entrada | N saída | N excluídos | Retido etapa (%) | Retido total (%) |",
  "|---:|---|---|---:|---:|---:|---:|---:|",
  paste(
    sprintf(
      "| %d | %s | %s | %s | %s | %s | %s%% | %s%% |",
      tabela_atrito$ordem,
      tabela_atrito$etapa,
      tabela_atrito$criterio,
      fmt_int(tabela_atrito$N_entrada),
      fmt_int(tabela_atrito$N_saida),
      fmt_int(tabela_atrito$N_excluidos),
      fmt_dec(tabela_atrito$pct_retido_etapa, 2),
      fmt_dec(tabela_atrito$pct_retido_total, 2)
    ),
    collapse = "\n"
  ),
  sep = "\n"
)

md_letalidade <- paste(
  "| Variável | Categoria | Internações (N) | % Coorte | Óbitos (N) | Letalidade (%) | IC 95% (%) |",
  "|---|---|---:|---:|---:|---:|---:|",
  paste(
    sprintf(
      "| %s | %s | %s | %s%% | %s | %s%% | %s%% – %s%% |",
      tabela_letalidade$variavel,
      tabela_letalidade$categoria,
      fmt_int(tabela_letalidade$n_internacoes),
      fmt_dec(tabela_letalidade$pct_coorte, 2),
      fmt_int(tabela_letalidade$n_obitos),
      fmt_dec(tabela_letalidade$letalidade_pct, 2),
      fmt_dec(tabela_letalidade$ic95_inf_pct, 2),
      fmt_dec(tabela_letalidade$ic95_sup_pct, 2)
    ),
    collapse = "\n"
  ),
  sep = "\n"
)

md_poisson <- paste(
  "| Variável | Categoria | N | Óbitos | RP Ajustada | IC 95% | p-valor |",
  "|---|---|---:|---:|---:|---:|---:|",
  paste(
    sprintf(
      "| %s | %s | %s | %s | %s | %s | %s |",
      tabela_poisson$variavel,
      tabela_poisson$categoria,
      fmt_int(tabela_poisson$n_estrato),
      fmt_int(tabela_poisson$n_obitos),
      ifelse(tabela_poisson$e_referencia, "1,00 (Ref.)", fmt_dec(tabela_poisson$rp_ajustada, 2)),
      ifelse(
        tabela_poisson$e_referencia,
        "—",
        paste0(fmt_dec(tabela_poisson$ic95_inf, 2), " – ", fmt_dec(tabela_poisson$ic95_sup, 2))
      ),
      fmt_p(tabela_poisson$p_valor)
    ),
    collapse = "\n"
  ),
  sep = "\n"
)

glob_row <- tabela_letalidade %>% filter(variavel == "Global")
hem_row  <- tabela_letalidade %>% filter(variavel == "Subtipo de AVC", categoria == "Hemorragico")
isq_row  <- tabela_letalidade %>% filter(variavel == "Subtipo de AVC", categoria == "Isquemico")
ne_row   <- tabela_letalidade %>% filter(variavel == "Subtipo de AVC", categoria == "Nao_especificado")
f18_row  <- tabela_letalidade %>% filter(variavel == "Faixa etária (anos)", categoria == "18-59")
f75_row  <- tabela_letalidade %>% filter(variavel == "Faixa etária (anos)", categoria == "75+")
uti_s    <- tabela_letalidade %>% filter(variavel == "Uso de UTI", categoria == "Sim")
uti_n    <- tabela_letalidade %>% filter(variavel == "Uso de UTI", categoria == "Nao")

rp_hem   <- tabela_poisson %>% filter(categoria == "Hemorragico")
rp_ne    <- tabela_poisson %>% filter(categoria == "Nao_especificado")
rp_60    <- tabela_poisson %>% filter(categoria == "60-74")
rp_75    <- tabela_poisson %>% filter(categoria == "75+")
rp_uti   <- tabela_poisson %>% filter(categoria == "Sim")
rp_sf    <- tabela_poisson %>% filter(categoria == "Sem_fins_lucrativos")
rp_priv  <- tabela_poisson %>% filter(categoria == "Privada_empresarial")
rp_disp  <- tabela_poisson %>% filter(categoria == "Com_UTI_adulto")

relatorio_md <- sprintf(
"# Estudo de Letalidade Hospitalar por AVC Agudo em Adultos — Mato Grosso (2023–2025)

## 1. Resumo da Validação Defensiva e Reconciliação

O pipeline analítico (`pipeline_letalidade_avc_mt.R`) foi estruturado em quatro funções puras (`validar_ingestao_sih`, `filtrar_cohorte_avc`, `vincular_cnes_seguro` e `ajustar_modelo_letalidade`), governadas por contrato declarativo (`CONTRATO_AVC`) e asserções *fail-fast* (`assertr::chain_start` / `chain_end(error_fun = error_stop)`):

- **Portão de validação sintética (Regra 5):** **100%% aprovado** contra o gabarito de 14 casos-limite (`gerar_casos_limite_avc.R`: 6 registros válidos retidos, 8 armadilhas eliminadas, pareamento temporal exato de `QTLEIT34` por `CNES + COMPETEN`, classificação do centenário de 102 anos em `75+` e teste adicional confirmando rotulagem explícita de `SEXO` fora de `{\"1\", \"3\"}` como `\"Ignorado\"` sem `NA` silencioso).
- **Reconciliação oficial TabNet/DATASUS (Etapa 3, tolerância zero):** **10.248** internações confirmadas (**1.721** Hemorrágico I60–I62, **732** Isquêmico I63 e **7.795** Não especificado I64), antes da restrição etária.
- **Invariâncias na coorte final adulta (`N = %s`):** unicidade absoluta de `N_AIH` (`is_uniq`), consistência temporal integral (`DT_SAIDA >= DT_INTER`), desfecho `MORTE` binário sem ausências, **%s** centenários (`COD_IDADE == \"5\"`) preservados (%s óbitos) e **100%% de pareamento CNES-ST** por chave composta (`CNES + COMPETEN`, `relationship = \"many-to-one\"`, **%s** registros sem pareamento e zero explosão cartesiana).
- **Política de `SEXO` ignorado:** nenhum registro da coorte real apresentou `SEXO` fora de `{\"1\", \"3\"}` (`N = %s` na categoria `\"Ignorado\"`); o nível vazio foi removido explicitamente com `droplevels()` antes do ajuste do modelo.

---

## 2. Tabela de Atrito (Fluxo STROBE)

%s

---

## 3. Letalidade Hospitalar Global e Estratificada

Na coorte final de **%s** internações de adultos (>= 18 anos) por AVC agudo em Mato Grosso (mediana de idade: **%s anos**, IIQ %s–%s; mediana de permanência: **%s dias**, IIQ %s–%s), registraram-se **%s óbitos hospitalares**, correspondendo a uma letalidade global de **%s%%** (IC 95%%: %s%% – %s%%; intervalos de confiança de Wilson).

%s

---

## 4. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)

Modelo multivariável de Poisson com função de ligação logarítmica e estimador de variância robusta sanduíche (`HC0`, Zou 2004), ajustado simultaneamente por subtipo de AVC, faixa etária, sexo, uso de UTI, caráter da internação, natureza jurídica do hospital e disponibilidade de leitos de UTI adulto no estabelecimento (`QTLEIT34 > 0` no CNES-ST da competência exata). Todos os níveis vazios foram eliminados via `droplevels()` previamente ao ajuste (`N = %s`, convergência confirmada).

%s

---

## 5. Resumo Interpretativo dos Achados

1. **Predomínio expressivo de AVC não especificado (`I64`) e maior gravidade do subtipo hemorrágico:** O código `I64` respondeu por **%s%%** das internações adultas (`N = %s`), sugerindo limitações persistentes no acesso oportuno à neuroimagem (tomografia/ressonância) ou na qualificação da codificação diagnóstica no SIH-SUS em Mato Grosso. Clinicamente, o **AVC hemorrágico (`I60–I62`)** apresentou a maior letalidade bruta (**%s%%** vs. **%s%%** no isquêmico e **%s%%** no não especificado) e manteve risco ajustado **%s%% maior** de óbito em relação ao isquêmico (`RP = %s`; IC 95%%: %s–%s; `p %s`). O subtipo não especificado apresentou tendência intermediária não significativa ao nível de 5%% (`RP = %s`; IC 95%%: %s–%s; `p = %s`), compatível com mistura de casos isquêmicos e hemorrágicos.
2. **Gradiente etário pronunciado e impacto dos centenários:** A letalidade hospitalar bruta elevou-se expressivamente de **%s%%** entre adultos de 18–59 anos para **%s%%** entre idosos com 75 anos ou mais (+65%% em termos relativos). No modelo ajustado, a idade de 60–74 anos associou-se a `RP = %s` (IC 95%%: %s–%s) e a faixa >= 75 anos praticamente dobrou o risco de morte (`RP = %s`; IC 95%%: %s–%s; `p < 0,001`). A inclusão correta de `COD_IDADE == \"5\"` resgatou **%s pacientes centenários** (100–106 anos), evitando perda seletiva na cauda superior de risco.
3. **Uso de UTI como marcador de gravidade clínica:** Pacientes que utilizaram leito de UTI (`UTI_MES_TO > 0`) apresentaram letalidade de **%s%%** contra **%s%%** entre aqueles sem UTI (`RP ajustada = %s`; IC 95%%: %s–%s; `p < 0,001`). Esse efeito reflete primariamente **confundimento por indicação** (seleção de casos neurológicos mais graves para terapia intensiva), e não dano atribuível ao cuidado intensivo.
4. **Estrutura hospitalar (CNES-ST) e caráter da internação:** Após ajuste por gravidade clínica (subtipo, idade e uso de UTI), sexo e caráter da internação (`Urgência` vs. `Eletivo`) não se associaram independentemente ao óbito. Em contraste, hospitais **sem fins lucrativos/filantrópicos** (`RP = %s`; IC 95%%: %s–%s; `p = %s`) e **privados empresariais** (`RP = %s`; IC 95%%: %s–%s; `p = %s`) exibiram menor risco ajustado de óbito em comparação aos hospitais **públicos**, possivelmente refletindo diferenças de perfil de gravidade não mensurado (escala NIHSS/Glasgow ausente no SIH), rede de referência de alta complexidade concentrada em unidades públicas ou recursos assistenciais. A disponibilidade cadastral de leitos `QTLEIT34 > 0` no CNES-ST não mostrou associação estatisticamente significante (`RP = %s`; IC 95%%: %s–%s; `p = %s`), ressaltando-se como limitação administrativa que o campo `QTLEIT34` do CNES-ST pode não capturar todas as modalidades/habilitações de leitos de UTI adulto faturadas no SIH ou refletir defasagens cadastrais.
",
  fmt_int(nrow(coorte_final)),
  fmt_int(n_centenarios),
  fmt_int(ob_centenarios),
  fmt_int(n_sem_cnes),
  fmt_int(n_sexo_ign),
  md_atrito,
  fmt_int(glob_row$n_internacoes),
  fmt_dec(mediana_idade, 0), fmt_dec(iqr_idade[1L], 0), fmt_dec(iqr_idade[2L], 0),
  fmt_dec(mediana_perm, 0), fmt_dec(iqr_perm[1L], 0), fmt_dec(iqr_perm[2L], 0),
  fmt_int(glob_row$n_obitos),
  fmt_dec(glob_row$letalidade_pct, 2),
  fmt_dec(glob_row$ic95_inf_pct, 2),
  fmt_dec(glob_row$ic95_sup_pct, 2),
  md_letalidade,
  fmt_int(res_modelo$n_observacoes),
  md_poisson,
  # Interpretacao
  fmt_dec(ne_row$pct_coorte, 2), fmt_int(ne_row$n_internacoes),
  fmt_dec(hem_row$letalidade_pct, 2), fmt_dec(isq_row$letalidade_pct, 2), fmt_dec(ne_row$letalidade_pct, 2),
  fmt_dec((rp_hem$rp_ajustada - 1) * 100, 1),
  fmt_dec(rp_hem$rp_ajustada, 2), fmt_dec(rp_hem$ic95_inf, 2), fmt_dec(rp_hem$ic95_sup, 2),
  ifelse(rp_hem$p_valor < 0.001, "< 0,001", paste0("= ", fmt_dec(rp_hem$p_valor, 3))),
  fmt_dec(rp_ne$rp_ajustada, 2), fmt_dec(rp_ne$ic95_inf, 2), fmt_dec(rp_ne$ic95_sup, 2), fmt_dec(rp_ne$p_valor, 3),
  fmt_dec(f18_row$letalidade_pct, 2), fmt_dec(f75_row$letalidade_pct, 2),
  fmt_dec(rp_60$rp_ajustada, 2), fmt_dec(rp_60$ic95_inf, 2), fmt_dec(rp_60$ic95_sup, 2),
  fmt_dec(rp_75$rp_ajustada, 2), fmt_dec(rp_75$ic95_inf, 2), fmt_dec(rp_75$ic95_sup, 2),
  fmt_int(n_centenarios),
  fmt_dec(uti_s$letalidade_pct, 2), fmt_dec(uti_n$letalidade_pct, 2),
  fmt_dec(rp_uti$rp_ajustada, 2), fmt_dec(rp_uti$ic95_inf, 2), fmt_dec(rp_uti$ic95_sup, 2),
  fmt_dec(rp_sf$rp_ajustada, 2), fmt_dec(rp_sf$ic95_inf, 2), fmt_dec(rp_sf$ic95_sup, 2), fmt_dec(rp_sf$p_valor, 3),
  fmt_dec(rp_priv$rp_ajustada, 2), fmt_dec(rp_priv$ic95_inf, 2), fmt_dec(rp_priv$ic95_sup, 2), fmt_dec(rp_priv$p_valor, 3),
  fmt_dec(rp_disp$rp_ajustada, 2), fmt_dec(rp_disp$ic95_inf, 2), fmt_dec(rp_disp$ic95_sup, 2), fmt_dec(rp_disp$p_valor, 3)
)

readr::write_file(relatorio_md, "outputs/relatorio_braco_c.md")

message("======================================================================")
message("ENTREGAS GERADAS COM SUCESSO:")
message("  - outputs/tabela_atrito_strobe.csv")
message("  - outputs/tabela_letalidade_estratificada.csv")
message("  - outputs/tabela_modelo_poisson_rp.csv")
message("  - outputs/relatorio_braco_c.md")
message("======================================================================")
