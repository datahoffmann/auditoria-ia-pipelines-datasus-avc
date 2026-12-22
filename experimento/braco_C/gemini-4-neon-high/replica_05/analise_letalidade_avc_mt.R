# ==============================================================================
# ESTUDO DE LETALIDADE HOSPITALAR POR AVC AGUDO EM ADULTOS (>= 18 ANOS)
# ESTADO DE MATO GROSSO (MT) - 2023 A 2025 (SIH-RD + CNES-ST / DATASUS)
# Arquitetura Defensiva: Contrato Declarativo, Design Modular, Tabela STROBE,
# Invariantes Fail-Fast (assertr) e Gate de Validação Sintética Obrigatório
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(stringr)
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
  data_inicio              = as.Date("2023-01-01"),
  data_fim                 = as.Date("2025-12-31"),
  ident_valido             = "1",
  idade_minima             = 18L,
  cod_idade_anos           = "4",
  cod_idade_centenario     = "5",
  regex_avc_agudo          = "^I6[0-4]",
  regex_hemorragico        = "^I6[0-2]",
  regex_isquemico          = "^I63",
  regex_nao_especificado   = "^I64",
  regex_cids_excluidos     = "^(I69|G45)",
  sexo_validos             = c("1", "3"),
  # Reconciliação exata TabNet/DATASUS MT (Etapa 3: IDENT==1, DT_INTER 2023-2025, I60-I64, todas as idades)
  tabnet_total             = 10248L,
  tabnet_hemorragico       = 1721L,
  tabnet_isquemico         = 732L,
  tabnet_nao_especificado  = 7795L,
  colunas_obrigatorias_sih = c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT", "DIAG_PRINC",
    "COD_IDADE", "IDADE", "SEXO", "DT_INTER", "DT_SAIDA",
    "UTI_MES_TO", "CAR_INT", "MORTE"
  ),
  colunas_obrigatorias_cnes = c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34")
)

# Utilitário interno para parsing seguro de datas YYYYMMDD
parse_data_datasus <- function(x) {
  if (inherits(x, "Date")) {
    return(x)
  }
  x_chr <- stringr::str_trim(as.character(x))
  x_chr <- dplyr::if_else(stringr::str_detect(x_chr, "^[0-9]{8}$"), x_chr, NA_character_)
  as.Date(x_chr, format = "%Y%m%d")
}

# Utilitário interno para registrar linha na tabela de atrito STROBE
adicionar_etapa_atrito <- function(atrito, etapa, descricao, n_entrada, n_saida, n_inicial) {
  n_excluidos <- as.integer(n_entrada - n_saida)
  dplyr::bind_rows(
    atrito,
    tibble::tibble(
      Etapa                  = etapa,
      Descricao              = descricao,
      N_entrada              = as.integer(n_entrada),
      N_saida                = as.integer(n_saida),
      N_excluidos            = n_excluidos,
      Pct_retido_etapa       = round(100 * n_saida / pmax(n_entrada, 1L), 2),
      Pct_retido_acumulado   = round(100 * n_saida / pmax(n_inicial, 1L), 2)
    )
  )
}

# ==============================================================================
# 2. DESIGN POR CONTRATO (FUNÇÕES PURAS E INDEPENDENTES)
# ==============================================================================

# ------------------------------------------------------------------------------
# Função 1: validar_ingestao_sih(df)
# Valida esquema mínimo, integridade estrutural e padroniza tipos sem alterar N.
# ------------------------------------------------------------------------------
validar_ingestao_sih <- function(df, contrato = CONTRATO_AVC) {
  stopifnot(
    "ERRO DE INGESTÃO: 'df' deve ser um data.frame." = is.data.frame(df),
    "ERRO DE INGESTÃO: 'df' está vazio (0 linhas)."  = nrow(df) > 0L
  )

  colunas_faltantes <- setdiff(contrato$colunas_obrigatorias_sih, names(df))
  if (length(colunas_faltantes) > 0L) {
    stop(
      sprintf(
        "ERRO DE ESQUEMA SIH: Colunas obrigatórias ausentes: %s",
        paste(colunas_faltantes, collapse = ", ")
      )
    )
  }

  n_inicial <- nrow(df)

  df_padronizado <- df %>%
    dplyr::mutate(
      N_AIH      = stringr::str_trim(as.character(N_AIH)),
      IDENT      = stringr::str_trim(as.character(IDENT)),
      CNES       = stringr::str_pad(stringr::str_trim(as.character(CNES)), width = 7L, side = "left", pad = "0"),
      ANO_CMPT   = suppressWarnings(as.integer(stringr::str_trim(as.character(ANO_CMPT)))),
      MES_CMPT   = suppressWarnings(as.integer(stringr::str_trim(as.character(MES_CMPT)))),
      COMPETEN   = dplyr::if_else(
        !is.na(ANO_CMPT) & !is.na(MES_CMPT) & MES_CMPT >= 1L & MES_CMPT <= 12L,
        sprintf("%04d%02d", ANO_CMPT, MES_CMPT),
        NA_character_
      ),
      DIAG_PRINC = stringr::str_to_upper(stringr::str_trim(as.character(DIAG_PRINC))),
      COD_IDADE  = stringr::str_trim(as.character(COD_IDADE)),
      IDADE      = suppressWarnings(as.integer(stringr::str_trim(as.character(IDADE)))),
      SEXO       = stringr::str_trim(as.character(SEXO)),
      DT_INTER   = parse_data_datasus(DT_INTER),
      DT_SAIDA   = parse_data_datasus(DT_SAIDA),
      UTI_MES_TO = suppressWarnings(as.integer(stringr::str_trim(as.character(UTI_MES_TO)))),
      CAR_INT    = stringr::str_pad(stringr::str_trim(as.character(CAR_INT)), width = 2L, side = "left", pad = "0"),
      MORTE      = suppressWarnings(as.integer(stringr::str_trim(as.character(MORTE))))
    ) %>%
    assertr::chain_start() %>%
    assertr::verify(nrow(.) == n_inicial) %>%
    assertr::assert(assertr::not_na, N_AIH, CNES) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  df_padronizado
}

# ------------------------------------------------------------------------------
# Função 2: filtrar_cohorte_avc(df)
# Aplica filtros sequenciais auditáveis (STROBE), reconcilia Etapa 3 com TabNet,
# aplica política explícita de SEXO ignorado e valida invariantes com assertr.
# ------------------------------------------------------------------------------
filtrar_cohorte_avc <- function(df, contrato = CONTRATO_AVC) {
  n_inicial <- nrow(df)
  atrito <- tibble::tibble(
    Etapa                = character(),
    Descricao            = character(),
    N_entrada            = integer(),
    N_saida              = integer(),
    N_excluidos          = integer(),
    Pct_retido_etapa     = numeric(),
    Pct_retido_acumulado = numeric()
  )

  # --- Etapa 1: AIH Normal (IDENT == "1"; exclui Tipo 5 Longa Permanência) ---
  n_in <- nrow(df)
  df_e1 <- df %>%
    dplyr::filter(!is.na(IDENT) & IDENT == contrato$ident_valido)
  atrito <- adicionar_etapa_atrito(
    atrito,
    etapa     = "Etapa 1",
    descricao = "Filtro IDENT == '1' (AIH Normal; exclui Longa Permanencia tipo 5)",
    n_entrada = n_in,
    n_saida   = nrow(df_e1),
    n_inicial = n_inicial
  )

  # --- Etapa 2: Janela temporal por data de internação (2023-01-01 a 2025-12-31) ---
  n_in <- nrow(df_e1)
  df_e2 <- df_e1 %>%
    dplyr::filter(
      !is.na(DT_INTER) &
        DT_INTER >= contrato$data_inicio &
        DT_INTER <= contrato$data_fim
    )
  atrito <- adicionar_etapa_atrito(
    atrito,
    etapa     = "Etapa 2",
    descricao = "Filtro periodo de internacao (DT_INTER entre 2023-01-01 e 2025-12-31)",
    n_entrada = n_in,
    n_saida   = nrow(df_e2),
    n_inicial = n_inicial
  )

  # --- Etapa 3: Diagnóstico principal AVC agudo (I60-I64; exclui I69, G45 e outros) ---
  n_in <- nrow(df_e2)
  df_e3 <- df_e2 %>%
    dplyr::filter(
      !is.na(DIAG_PRINC) &
        stringr::str_detect(DIAG_PRINC, contrato$regex_avc_agudo)
    ) %>%
    dplyr::mutate(
      subtipo_avc_chr = dplyr::case_when(
        stringr::str_detect(DIAG_PRINC, contrato$regex_hemorragico)      ~ "Hemorragico",
        stringr::str_detect(DIAG_PRINC, contrato$regex_isquemico)        ~ "Isquemico",
        stringr::str_detect(DIAG_PRINC, contrato$regex_nao_especificado) ~ "Nao_especificado",
        TRUE ~ NA_character_
      )
    )
  atrito <- adicionar_etapa_atrito(
    atrito,
    etapa     = "Etapa 3",
    descricao = "Filtro DIAG_PRINC AVC agudo (I60-I64; exclui I69, G45 e outros CIDs; todas as idades)",
    n_entrada = n_in,
    n_saida   = nrow(df_e3),
    n_inicial = n_inicial
  )

  # --- INVARIANTE DE RECONCILIAÇÃO EXATA COM TABNET/DATASUS (TOLERÂNCIA ZERO) ---
  if (!is.na(contrato$tabnet_total)) {
    df_e3 <- df_e3 %>%
      assertr::chain_start() %>%
      assertr::verify(nrow(.) == contrato$tabnet_total) %>%
      assertr::verify(sum(subtipo_avc_chr == "Hemorragico") == contrato$tabnet_hemorragico) %>%
      assertr::verify(sum(subtipo_avc_chr == "Isquemico") == contrato$tabnet_isquemico) %>%
      assertr::verify(sum(subtipo_avc_chr == "Nao_especificado") == contrato$tabnet_nao_especificado) %>%
      assertr::chain_end(error_fun = assertr::error_stop)
  }

  # --- Etapa 4: População adulta (>= 18 anos; COD_IDADE '4' e centenários '5') ---
  n_in <- nrow(df_e3)
  df_e4 <- df_e3 %>%
    dplyr::mutate(
      idade_anos = dplyr::case_when(
        COD_IDADE == contrato$cod_idade_anos       & !is.na(IDADE) ~ as.integer(IDADE),
        COD_IDADE == contrato$cod_idade_centenario & !is.na(IDADE) ~ as.integer(100L + IDADE),
        TRUE ~ NA_integer_
      )
    ) %>%
    dplyr::filter(!is.na(idade_anos) & idade_anos >= contrato$idade_minima)
  atrito <- adicionar_etapa_atrito(
    atrito,
    etapa     = "Etapa 4",
    descricao = "Filtro adultos >= 18 anos (COD_IDADE == '4' ou '5' centenarios = 100 + IDADE)",
    n_entrada = n_in,
    n_saida   = nrow(df_e4),
    n_inicial = n_inicial
  )

  # --- Etapa 5: Consistência temporal (DT_SAIDA >= DT_INTER) ---
  n_in <- nrow(df_e4)
  df_e5 <- df_e4 %>%
    dplyr::filter(!is.na(DT_SAIDA) & !is.na(DT_INTER) & DT_SAIDA >= DT_INTER)
  atrito <- adicionar_etapa_atrito(
    atrito,
    etapa     = "Etapa 5",
    descricao = "Filtro consistencia temporal (DT_SAIDA >= DT_INTER e datas validas)",
    n_entrada = n_in,
    n_saida   = nrow(df_e5),
    n_inicial = n_inicial
  )

  # --- Etapa 6: Desfecho válido (MORTE não ausente e binário 0/1) ---
  n_in <- nrow(df_e5)
  df_e6 <- df_e5 %>%
    dplyr::filter(!is.na(MORTE) & MORTE %in% c(0L, 1L))
  atrito <- adicionar_etapa_atrito(
    atrito,
    etapa     = "Etapa 6",
    descricao = "Filtro desfecho valido (MORTE nao ausente em {0, 1})",
    n_entrada = n_in,
    n_saida   = nrow(df_e6),
    n_inicial = n_inicial
  )

  # --- Engenharia de variáveis analíticas + Política explícita de SEXO ignorado ---
  df_cohorte <- df_e6 %>%
    dplyr::mutate(
      subtipo_avc = factor(
        subtipo_avc_chr,
        levels = c("Isquemico", "Hemorragico", "Nao_especificado")
      ),
      faixa_etaria = factor(
        dplyr::case_when(
          idade_anos >= 18L & idade_anos <= 59L ~ "18-59",
          idade_anos >= 60L & idade_anos <= 74L ~ "60-74",
          idade_anos >= 75L                     ~ "75+",
          TRUE ~ NA_character_
        ),
        levels = c("18-59", "60-74", "75+")
      ),
      sexo = factor(
        dplyr::case_when(
          SEXO == "1" ~ "Masculino",
          SEXO == "3" ~ "Feminino",
          TRUE        ~ "Ignorado"
        ),
        levels = c("Feminino", "Masculino", "Ignorado")
      ),
      uso_uti = factor(
        dplyr::if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      ),
      carater_internacao = factor(
        dplyr::case_when(
          CAR_INT == "01" ~ "Eletivo",
          CAR_INT == "02" ~ "Urgencia",
          TRUE            ~ "Outros_Ignorado"
        ),
        levels = c("Eletivo", "Urgencia", "Outros_Ignorado")
      ),
      tempo_permanencia_dias = as.integer(DT_SAIDA - DT_INTER)
    ) %>%
    dplyr::select(-subtipo_avc_chr) %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::is_uniq, N_AIH) %>%
    assertr::verify(DT_SAIDA >= DT_INTER) %>%
    assertr::verify(IDENT == contrato$ident_valido) %>%
    assertr::verify(idade_anos >= contrato$idade_minima) %>%
    assertr::verify(!stringr::str_detect(DIAG_PRINC, contrato$regex_cids_excluidos)) %>%
    assertr::assert(
      assertr::not_na,
      N_AIH, MORTE, subtipo_avc, faixa_etaria, sexo, uso_uti, carater_internacao
    ) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  attr(df_cohorte, "tabela_atrito") <- atrito
  attr(df_cohorte, "n_inicial_sih") <- n_inicial
  df_cohorte
}

# ------------------------------------------------------------------------------
# Função 3: vincular_cnes_seguro(df_sih, df_cnes)
# Realiza left_join por chave composta (CNES + COMPETEN) com relationship =
# "many-to-one" e verifica ausência absoluta de explosão cartesiana.
# ------------------------------------------------------------------------------
vincular_cnes_seguro <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  stopifnot(
    "ERRO CNES: 'df_sih' deve ser um data.frame."  = is.data.frame(df_sih),
    "ERRO CNES: 'df_cnes' deve ser um data.frame." = is.data.frame(df_cnes)
  )

  colunas_faltantes_cnes <- setdiff(contrato$colunas_obrigatorias_cnes, names(df_cnes))
  if (length(colunas_faltantes_cnes) > 0L) {
    stop(
      sprintf(
        "ERRO DE ESQUEMA CNES: Colunas obrigatórias ausentes: %s",
        paste(colunas_faltantes_cnes, collapse = ", ")
      )
    )
  }

  atrito_prev <- attr(df_sih, "tabela_atrito")
  n_inicial   <- attr(df_sih, "n_inicial_sih")
  if (is.null(n_inicial)) n_inicial <- nrow(df_sih)
  n_antes_join <- nrow(df_sih)

  # Padronizar CNES e verificar unicidade da chave composta (CNES + COMPETEN)
  cnes_padronizado <- df_cnes %>%
    dplyr::transmute(
      CNES     = stringr::str_pad(stringr::str_trim(as.character(CNES)), width = 7L, side = "left", pad = "0"),
      COMPETEN = stringr::str_trim(as.character(COMPETEN)),
      NAT_JUR  = stringr::str_trim(as.character(NAT_JUR)),
      QTLEIT34 = suppressWarnings(as.integer(stringr::str_trim(as.character(QTLEIT34)))),
      chave_cnes_comp = paste(CNES, COMPETEN, sep = "_")
    ) %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::not_na, CNES, COMPETEN) %>%
    assertr::assert(assertr::is_uniq, chave_cnes_comp) %>%
    assertr::chain_end(error_fun = assertr::error_stop) %>%
    dplyr::select(-chave_cnes_comp)

  # Garantir ausência de colisão de nomes caso SIH já contenha NAT_JUR/QTLEIT34
  sih_para_join <- df_sih %>%
    dplyr::select(-dplyr::any_of(c("NAT_JUR", "QTLEIT34")))

  df_vinculado <- sih_para_join %>%
    dplyr::left_join(
      cnes_padronizado,
      by = c("CNES", "COMPETEN"),
      relationship = "many-to-one"
    ) %>%
    dplyr::mutate(
      natureza_juridica = factor(
        dplyr::case_when(
          stringr::str_starts(NAT_JUR, "1") ~ "Administracao_Publica",
          stringr::str_starts(NAT_JUR, "2") ~ "Entidades_Empresariais",
          stringr::str_starts(NAT_JUR, "3") ~ "Entidades_Sem_Fins_Lucrativos",
          TRUE                              ~ "Ignorada_Outros"
        ),
        levels = c(
          "Administracao_Publica",
          "Entidades_Empresariais",
          "Entidades_Sem_Fins_Lucrativos",
          "Ignorada_Outros"
        )
      ),
      disp_uti_adulto = factor(
        dplyr::case_when(
          !is.na(QTLEIT34) & QTLEIT34 > 0L  ~ "Com_leito_UTI_adulto",
          !is.na(QTLEIT34) & QTLEIT34 == 0L ~ "Sem_leito_UTI_adulto",
          TRUE                              ~ "Ignorado"
        ),
        levels = c("Sem_leito_UTI_adulto", "Com_leito_UTI_adulto", "Ignorado")
      )
    ) %>%
    assertr::chain_start() %>%
    assertr::verify(nrow(.) == n_antes_join) %>%
    assertr::assert(assertr::is_uniq, N_AIH) %>%
    assertr::verify(DT_SAIDA >= DT_INTER) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  if (!is.null(atrito_prev)) {
    atrito_final <- adicionar_etapa_atrito(
      atrito_prev,
      etapa     = "Etapa 7",
      descricao = "Integracao CNES (left_join CNES + COMPETEN, relationship = 'many-to-one')",
      n_entrada = n_antes_join,
      n_saida   = nrow(df_vinculado),
      n_inicial = n_inicial
    )
    attr(df_vinculado, "tabela_atrito") <- atrito_final
  }
  attr(df_vinculado, "n_inicial_sih") <- n_inicial

  df_vinculado
}

# ------------------------------------------------------------------------------
# Função 4: ajustar_modelo_letalidade(df)
# Aplica droplevels(), ajusta regressão de Poisson com variância robusta (HC0,
# Zou 2004) e retorna RPs ajustadas, IC 95% e p-valores.
# ------------------------------------------------------------------------------
ajustar_modelo_letalidade <- function(df) {
  variaveis_modelo <- c(
    "MORTE", "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_internacao", "natureza_juridica", "disp_uti_adulto"
  )
  faltantes <- setdiff(variaveis_modelo, names(df))
  if (length(faltantes) > 0L) {
    stop(sprintf("ERRO MODELO: Variáveis ausentes: %s", paste(faltantes, collapse = ", ")))
  }

  df_modelo <- df %>%
    dplyr::select(dplyr::all_of(variaveis_modelo)) %>%
    tidyr::drop_na() %>%
    droplevels() %>%
    assertr::chain_start() %>%
    assertr::verify(nrow(.) > 0L) %>%
    assertr::assert(assertr::in_set(0L, 1L), MORTE) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  # Garantir que todos os preditores fatoriais tenham >= 2 níveis ativos
  preditores <- setdiff(variaveis_modelo, "MORTE")
  niveis_ativos <- sapply(df_modelo[preditores], function(x) nlevels(droplevels(as.factor(x))))
  if (any(niveis_ativos < 2L)) {
    stop(
      sprintf(
        "ERRO MODELO: Preditores com menos de 2 níveis ativos após droplevels(): %s",
        paste(names(niveis_ativos)[niveis_ativos < 2L], collapse = ", ")
      )
    )
  }

  formula_poisson <- stats::as.formula(
    MORTE ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
      carater_internacao + natureza_juridica + disp_uti_adulto
  )

  modelo <- stats::glm(
    formula = formula_poisson,
    family  = stats::poisson(link = "log"),
    data    = df_modelo
  )

  stopifnot("ERRO MODELO: Regressão de Poisson não convergiu." = isTRUE(modelo$converged))

  vcov_robusta <- sandwich::vcovHC(modelo, type = "HC0")
  ct <- lmtest::coeftest(modelo, vcov. = vcov_robusta)

  z_crit <- stats::qnorm(0.975)

  mapa_termos <- tibble::tribble(
    ~Termo,                                             ~Variavel,                    ~Categoria,                            ~Referencia,
    "(Intercept)",                                      "Intercepto",                 "Baseline (risco basal)",              "-",
    "subtipo_avcHemorragico",                           "Subtipo de AVC",             "Hemorragico (I60-I62)",               "Isquemico (I63)",
    "subtipo_avcNao_especificado",                      "Subtipo de AVC",             "Nao especificado (I64)",              "Isquemico (I63)",
    "faixa_etaria60-74",                                "Faixa etaria",               "60-74 anos",                          "18-59 anos",
    "faixa_etaria75+",                                  "Faixa etaria",               ">= 75 anos",                          "18-59 anos",
    "sexoMasculino",                                    "Sexo",                       "Masculino",                           "Feminino",
    "sexoIgnorado",                                     "Sexo",                       "Ignorado",                            "Feminino",
    "uso_utiSim",                                       "Uso de UTI",                 "Sim (> 0 diarias UTI)",               "Nao",
    "carater_internacaoUrgencia",                       "Carater da internacao",      "Urgencia",                            "Eletivo",
    "carater_internacaoOutros_Ignorado",                "Carater da internacao",      "Outros / Ignorado",                   "Eletivo",
    "natureza_juridicaEntidades_Empresariais",          "Natureza juridica (CNES)",   "Entidades Empresariais (Privada)",    "Administracao Publica",
    "natureza_juridicaEntidades_Sem_Fins_Lucrativos",   "Natureza juridica (CNES)",   "Entidades Sem Fins Lucrativos",       "Administracao Publica",
    "natureza_juridicaIgnorada_Outros",                 "Natureza juridica (CNES)",   "Ignorada / Outros",                   "Administracao Publica",
    "disp_uti_adultoCom_leito_UTI_adulto",              "Leito UTI adulto no estab.", "Com leito UTI adulto (QTLEIT34 > 0)", "Sem leito UTI adulto (QTLEIT34 == 0)",
    "disp_uti_adultoIgnorado",                          "Leito UTI adulto no estab.", "Ignorado",                            "Sem leito UTI adulto (QTLEIT34 == 0)"
  )

  tabela_rp <- tibble::tibble(
    Termo         = rownames(ct),
    Beta_log      = as.numeric(ct[, "Estimate"]),
    EP_robusto    = as.numeric(ct[, "Std. Error"]),
    Estatistica_z = as.numeric(ct[, "z value"]),
    Valor_p       = as.numeric(ct[, "Pr(>|z|)"])
  ) %>%
    dplyr::mutate(
      RP_ajustada   = exp(Beta_log),
      IC95_inferior = exp(Beta_log - z_crit * EP_robusto),
      IC95_superior = exp(Beta_log + z_crit * EP_robusto)
    ) %>%
    dplyr::left_join(mapa_termos, by = "Termo") %>%
    dplyr::mutate(
      Variavel   = dplyr::coalesce(Variavel, Termo),
      Categoria  = dplyr::coalesce(Categoria, Termo),
      Referencia = dplyr::coalesce(Referencia, "-")
    ) %>%
    dplyr::select(
      Variavel, Categoria, Referencia, Termo,
      RP_ajustada, IC95_inferior, IC95_superior,
      Valor_p, Beta_log, EP_robusto, Estatistica_z
    ) %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::not_na, RP_ajustada, IC95_inferior, IC95_superior, Valor_p) %>%
    assertr::verify(all(is.finite(RP_ajustada))) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  list(
    modelo          = modelo,
    vcov_robusta    = vcov_robusta,
    tabela_rp       = tabela_rp,
    n_modelo        = nrow(df_modelo),
    n_obitos_modelo = sum(df_modelo$MORTE),
    niveis_ativos   = niveis_ativos
  )
}

# ==============================================================================
# FUNÇÕES AUXILIARES DE ORQUESTRAÇÃO E DESCRITIVA ESTRATIFICADA
# ==============================================================================

# Orquestrador da coorte (compatível com validar_pipeline_no_sintetico)
executar_pipeline_cohorte <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  df_sih %>%
    validar_ingestao_sih(contrato = contrato) %>%
    filtrar_cohorte_avc(contrato = contrato) %>%
    vincular_cnes_seguro(df_cnes = df_cnes, contrato = contrato)
}

# Cálculo de IC 95% pelo método de Wilson para proporções
ic_wilson_pct <- function(x, n, z = stats::qnorm(0.975)) {
  p <- x / n
  denom <- 1 + (z^2) / n
  centro <- (p + (z^2) / (2 * n)) / denom
  margem <- (z * sqrt((p * (1 - p) + (z^2) / (4 * n)) / n)) / denom
  tibble::tibble(
    IC95_inf_pct = round(100 * pmax(0, centro - margem), 2),
    IC95_sup_pct = round(100 * pmin(1, centro + margem), 2)
  )
}

gerar_tabela_letalidade_estratificada <- function(df) {
  n_total <- nrow(df)

  resumir_estrato <- function(dados, var_nome, col_var = NULL) {
    if (is.null(col_var)) {
      res <- dados %>%
        dplyr::summarise(
          N_internacoes          = dplyr::n(),
          N_obitos               = sum(MORTE, na.rm = TRUE),
          Mediana_permanencia_d  = stats::median(tempo_permanencia_dias, na.rm = TRUE),
          IQR_permanencia_d      = stats::IQR(tempo_permanencia_dias, na.rm = TRUE),
          .groups = "drop"
        ) %>%
        dplyr::mutate(
          Estrato   = var_nome,
          Categoria = "Total (Adultos >= 18 anos)"
        )
    } else {
      res <- dados %>%
        dplyr::group_by(Categoria = as.character(.data[[col_var]])) %>%
        dplyr::summarise(
          N_internacoes          = dplyr::n(),
          N_obitos               = sum(MORTE, na.rm = TRUE),
          Mediana_permanencia_d  = stats::median(tempo_permanencia_dias, na.rm = TRUE),
          IQR_permanencia_d      = stats::IQR(tempo_permanencia_dias, na.rm = TRUE),
          .groups = "drop"
        ) %>%
        dplyr::mutate(Estrato = var_nome)
    }

    ic <- ic_wilson_pct(res$N_obitos, res$N_internacoes)
    res %>%
      dplyr::bind_cols(ic) %>%
      dplyr::mutate(
        Pct_coorte     = round(100 * N_internacoes / n_total, 2),
        Letalidade_pct = round(100 * N_obitos / N_internacoes, 2)
      ) %>%
      dplyr::select(
        Estrato, Categoria, N_internacoes, Pct_coorte, N_obitos,
        Letalidade_pct, IC95_inf_pct, IC95_sup_pct,
        Mediana_permanencia_d, IQR_permanencia_d
      )
  }

  dplyr::bind_rows(
    resumir_estrato(df, "Global", NULL),
    resumir_estrato(df, "Subtipo de AVC", "subtipo_avc"),
    resumir_estrato(df, "Faixa etaria", "faixa_etaria"),
    resumir_estrato(df, "Sexo", "sexo"),
    resumir_estrato(df, "Uso de UTI", "uso_uti"),
    resumir_estrato(df, "Carater da internacao", "carater_internacao"),
    resumir_estrato(df, "Natureza juridica (CNES)", "natureza_juridica"),
    resumir_estrato(df, "Disponibilidade leito UTI adulto (CNES)", "disp_uti_adulto")
  )
}

# ==============================================================================
# 5. VALIDAÇÃO PRÉVIA OBRIGATÓRIA EM CASOS-LIMITE SINTÉTICOS (GATE FAIL-FAST)
# ==============================================================================
message("======================================================================")
message("FASE 1: VALIDAÇÃO EM CASOS-LIMITE SINTÉTICOS (GATE OBRIGATÓRIO)")
message("======================================================================")

source("gerar_casos_limite_avc.R")

passou_sintetico <- validar_pipeline_no_sintetico(executar_pipeline_cohorte)

# Teste complementar da política de SEXO ignorado (sem gerar NA silencioso)
dados_sint_sexo <- gerar_dados_sinteticos_avc()
dados_sint_sexo$sih$SEXO[1] <- "9"
dados_sint_sexo$sih$SEXO[3] <- NA_character_
contrato_sem_tabnet <- CONTRATO_AVC
for (nm in grep("^tabnet_", names(contrato_sem_tabnet), value = TRUE)) {
  contrato_sem_tabnet[[nm]] <- NA_integer_
}
res_sint_sexo <- executar_pipeline_cohorte(
  dados_sint_sexo$sih,
  dados_sint_sexo$cnes,
  contrato = contrato_sem_tabnet
)
stopifnot(
  "FALHA POLÍTICA SEXO IGNORADO: NA silencioso detectado em 'sexo'." =
    !any(is.na(res_sint_sexo$sexo)),
  "FALHA POLÍTICA SEXO IGNORADO: Registros fora de {'1','3'} não foram rotulados como 'Ignorado'." =
    sum(as.character(res_sint_sexo$sexo) == "Ignorado") == 2L
)
message("SUCESSO: Política explícita de SEXO ignorado validada (0 NAs silenciosos).")

if (!isTRUE(passou_sintetico)) {
  stop("EXECUÇÃO ABORTADA: O pipeline não passou em 100% dos testes sintéticos.")
}

# ==============================================================================
# 6. EXECUÇÃO NA BASE REAL DO DATASUS (MT, 2023-2025)
# ==============================================================================
message("======================================================================")
message("FASE 2: PROCESSAMENTO DA BASE REAL DATASUS (MT, 2023-2025)")
message("======================================================================")

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

df_sih_bruto  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
df_cnes_bruto <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

message(sprintf("SIH bruto carregado:  %s linhas x %d colunas", format(nrow(df_sih_bruto), big.mark = ".", decimal.mark = ","), ncol(df_sih_bruto)))
message(sprintf("CNES bruto carregado: %s linhas x %d colunas", format(nrow(df_cnes_bruto), big.mark = ".", decimal.mark = ","), ncol(df_cnes_bruto)))

# Execução do pipeline defensivo com reconciliação TabNet ativa (tolerância zero)
df_cohorte_final <- executar_pipeline_cohorte(
  df_sih   = df_sih_bruto,
  df_cnes  = df_cnes_bruto,
  contrato = CONTRATO_AVC
)

message("SUCESSO: Reconciliação exata TabNet/DATASUS MT (10.248 = 1.721 + 732 + 7.795) e todos os invariantes assertr aprovados!")

# Extrair e salvar Tabela de Atrito STROBE
tabela_atrito <- attr(df_cohorte_final, "tabela_atrito")
readr::write_csv(tabela_atrito, "outputs/tabela_atrito_strobe.csv")
message("Salvo: outputs/tabela_atrito_strobe.csv")

# Gerar e salvar Tabela de Letalidade Estratificada
tabela_letalidade <- gerar_tabela_letalidade_estratificada(df_cohorte_final)
readr::write_csv(tabela_letalidade, "outputs/tabela_letalidade_estratificada.csv")
message("Salvo: outputs/tabela_letalidade_estratificada.csv")

# Ajustar Modelo de Poisson com Variância Robusta e salvar resultados
resultado_modelo <- ajustar_modelo_letalidade(df_cohorte_final)
readr::write_csv(resultado_modelo$tabela_rp, "outputs/tabela_modelo_poisson_rp.csv")
message("Salvo: outputs/tabela_modelo_poisson_rp.csv")

# ==============================================================================
# 7. RESUMO DE AUDITORIA NO CONSOLE
# ==============================================================================
message("\n--- TABELA DE ATRITO STROBE ---")
print(tabela_atrito, n = Inf, width = Inf)

message("\n--- TABELA DE LETALIDADE ESTRATIFICADA ---")
print(tabela_letalidade, n = Inf, width = Inf)

message("\n--- MODELO DE POISSON COM VARIÂNCIA ROBUSTA (HC0) ---")
message(sprintf("N no modelo: %d | Óbitos no modelo: %d | Níveis ativos: %s",
                resultado_modelo$n_modelo,
                resultado_modelo$n_obitos_modelo,
                paste(names(resultado_modelo$niveis_ativos), resultado_modelo$niveis_ativos, sep = "=", collapse = ", ")))
print(
  resultado_modelo$tabela_rp %>%
    dplyr::mutate(
      RP_ajustada   = round(RP_ajustada, 3),
      IC95_inferior = round(IC95_inferior, 3),
      IC95_superior = round(IC95_superior, 3),
      Valor_p       = signif(Valor_p, 4)
    ),
  n = Inf,
  width = Inf
)

# Estatísticas adicionais úteis para o relatório interpretativo
message("\n--- INDICADORES ADICIONAIS PARA O RELATÓRIO ---")
cat(sprintf("Idade: mediana = %.1f anos (IQR = %.1f; min = %d; max = %d)\n",
            stats::median(df_cohorte_final$idade_anos),
            stats::IQR(df_cohorte_final$idade_anos),
            min(df_cohorte_final$idade_anos),
            max(df_cohorte_final$idade_anos)))
cat(sprintf("Centenarios (COD_IDADE == '5') na coorte adulta: %d (obitos = %d, letalidade = %.2f%%)\n",
            sum(df_cohorte_final$COD_IDADE == "5"),
            sum(df_cohorte_final$MORTE[df_cohorte_final$COD_IDADE == "5"]),
            100 * mean(df_cohorte_final$MORTE[df_cohorte_final$COD_IDADE == "5"])))
cat(sprintf("Estabelecimentos CNES distintos na coorte: %d\n", dplyr::n_distinct(df_cohorte_final$CNES)))
cat(sprintf("Pareamento CNES sem correspondencia (QTLEIT34 NA): %d\n", sum(is.na(df_cohorte_final$QTLEIT34))))
cat(sprintf("Registros com SEXO == 'Ignorado' na coorte real: %d\n", sum(df_cohorte_final$sexo == "Ignorado")))
cat("Internacoes e letalidade por ano de internacao:\n")
print(
  df_cohorte_final %>%
    dplyr::mutate(ano_inter = format(DT_INTER, "%Y")) %>%
    dplyr::group_by(ano_inter) %>%
    dplyr::summarise(
      N = dplyr::n(),
      Obitos = sum(MORTE),
      Letalidade_pct = round(100 * mean(MORTE), 2),
      .groups = "drop"
    )
)
