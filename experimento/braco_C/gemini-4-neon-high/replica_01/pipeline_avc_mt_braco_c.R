# ==============================================================================
# PIPELINE EPIDEMIOLÓGICO DEFENSIVO (BRAÇO C)
# Estudo: Letalidade hospitalar por AVC agudo em adultos (>= 18 anos) - MT (2023-2025)
# Fontes: SIH/SUS (RD) + CNES/SUS (ST)
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(readr)
  library(stringr)
  library(tibble)
  library(assertr)
  library(sandwich)
  library(lmtest)
})

# ==============================================================================
# 1. ESPECIFICAÇÃO DECLARATIVA (CONTRATO UPSTREAM)
# ==============================================================================

CONTRATO_UPSTREAM <- list(
  data_inicio               = as.Date("2023-01-01"),
  data_fim                  = as.Date("2025-12-31"),
  ident_valido              = "1",
  idade_minima_anos         = 18L,
  cod_idade_anos            = "4",
  cod_idade_centenario      = "5",
  regex_avc_agudo           = "^I6[0-4]",
  regex_hemorragico         = "^I6[0-2]",
  regex_isquemico           = "^I63",
  regex_nao_especificado    = "^I64",
  colunas_sih_obrigatorias  = c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT", "DIAG_PRINC",
    "COD_IDADE", "IDADE", "SEXO", "DT_INTER", "DT_SAIDA",
    "UTI_MES_TO", "CAR_INT", "MORTE"
  ),
  colunas_cnes_obrigatorias = c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34"),
  # Reconciliação oficial TabNet/DATASUS MT (Etapa 3: IDENT==1, DT_INTER 2023-2025, I60-I64, todas as idades)
  tabnet_total_etapa3       = 10248L,
  tabnet_hemorragico_etapa3 = 1721L,
  tabnet_isquemico_etapa3   = 732L,
  tabnet_nao_espec_etapa3   = 7795L
)

# Auxiliar puro para registro padronizado da tabela de atrito (STROBE)
criar_linha_atrito <- function(ordem, etapa, criterio, n_entrada, n_saida) {
  n_exc <- as.integer(n_entrada - n_saida)
  tibble(
    ordem          = as.integer(ordem),
    etapa          = as.character(etapa),
    criterio       = as.character(criterio),
    N_entrada      = as.integer(n_entrada),
    N_saida        = as.integer(n_saida),
    N_excluidos    = n_exc,
    pct_excluido   = if_else(n_entrada > 0L, round(100 * n_exc / n_entrada, 4), 0),
    pct_retido     = if_else(n_entrada > 0L, round(100 * n_saida / n_entrada, 4), 0)
  )
}

# Auxiliar para conversão segura de datas YYYYMMDD ou Date
parse_data_datasus <- function(x) {
  if (inherits(x, "Date")) {
    return(x)
  }
  x_chr <- str_trim(as.character(x))
  as.Date(x_chr, format = "%Y%m%d")
}

# ==============================================================================
# 2. DESIGN POR CONTRATO — FUNÇÕES PURAS E INDEPENDENTES
# ==============================================================================

#' 2.1 Validação de ingestão e tipagem defensiva do SIH-RD
#' @param df data.frame bruto do SIH-RD
#' @param contrato lista declarativa de regras de negócio
#' @return tibble validado e padronizado
validar_ingestao_sih <- function(df, contrato = CONTRATO_UPSTREAM) {
  stopifnot("Entrada de validar_ingestao_sih() deve ser um data.frame." = is.data.frame(df))

  cols_req <- contrato$colunas_sih_obrigatorias
  cols_faltantes <- setdiff(cols_req, names(df))
  if (length(cols_faltantes) > 0L) {
    stop(
      "Contrato de ingestão SIH violado. Colunas obrigatórias ausentes: ",
      paste(cols_faltantes, collapse = ", ")
    )
  }

  df_validado <- df %>%
    as_tibble() %>%
    chain_start() %>%
    verify(nrow(.) > 0L) %>%
    assert(not_na, N_AIH, CNES, ANO_CMPT, MES_CMPT) %>%
    chain_end(error_fun = error_stop) %>%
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
      DT_INTER   = parse_data_datasus(DT_INTER),
      DT_SAIDA   = parse_data_datasus(DT_SAIDA),
      UTI_MES_TO = suppressWarnings(as.integer(str_trim(as.character(UTI_MES_TO)))),
      CAR_INT    = str_pad(str_trim(as.character(CAR_INT)), width = 2L, side = "left", pad = "0"),
      MORTE      = suppressWarnings(as.integer(str_trim(as.character(MORTE))))
    ) %>%
    chain_start() %>%
    verify(all(nchar(COMPETEN) == 6L)) %>%
    chain_end(error_fun = error_stop)

  df_validado
}

#' 2.2 Filtragem da coorte de AVC agudo em adultos com rastreabilidade STROBE
#'     e reconciliação exata TabNet na Etapa 3
#' @param df tibble retornado por validar_ingestao_sih()
#' @param contrato lista declarativa de regras de negócio
#' @return tibble da coorte validada com atributo `tabela_atrito`
filtrar_cohorte_avc <- function(df, contrato = CONTRATO_UPSTREAM) {
  stopifnot("Entrada de filtrar_cohorte_avc() deve ser um data.frame." = is.data.frame(df))

  atrito <- list()

  # Etapa 0: Base ingerida
  n0 <- nrow(df)
  atrito[[1L]] <- criar_linha_atrito(
    0L,
    "Etapa 0: Base SIH-RD ingerida",
    "Total de registros brutos validados na ingestão",
    n0, n0
  )

  # Etapa 1: AIH Normal (IDENT == "1"; exclui Tipo 5 - Longa Permanência)
  df1 <- df %>%
    filter(!is.na(IDENT), IDENT == contrato$ident_valido)
  atrito[[2L]] <- criar_linha_atrito(
    1L,
    "Etapa 1: Tipo de AIH",
    "Inclusão IDENT == '1' (AIH Normal); exclusão de IDENT == '5' (Longa Permanência)",
    nrow(df), nrow(df1)
  )

  # Etapa 2: Período de internação (DT_INTER entre 2023-01-01 e 2025-12-31)
  df2 <- df1 %>%
    filter(
      !is.na(DT_INTER),
      DT_INTER >= contrato$data_inicio,
      DT_INTER <= contrato$data_fim
    )
  atrito[[3L]] <- criar_linha_atrito(
    2L,
    "Etapa 2: Período de internação",
    sprintf("DT_INTER entre %s e %s", contrato$data_inicio, contrato$data_fim),
    nrow(df1), nrow(df2)
  )

  # Etapa 3: Diagnóstico principal de AVC agudo (I60-I64; exclui I69, G45 e demais CIDs)
  df3 <- df2 %>%
    filter(
      !is.na(DIAG_PRINC),
      str_detect(DIAG_PRINC, contrato$regex_avc_agudo)
    ) %>%
    mutate(
      subtipo_avc_chr = case_when(
        str_detect(DIAG_PRINC, contrato$regex_hemorragico)      ~ "Hemorragico",
        str_detect(DIAG_PRINC, contrato$regex_isquemico)        ~ "Isquemico",
        str_detect(DIAG_PRINC, contrato$regex_nao_especificado) ~ "Nao_especificado",
        TRUE ~ NA_character_
      )
    )

  atrito[[4L]] <- criar_linha_atrito(
    3L,
    "Etapa 3: Diagnóstico principal (AVC agudo I60-I64)",
    "Inclusão DIAG_PRINC I60-I62, I63 e I64; exclusão de I69, G45 e demais CIDs",
    nrow(df2), nrow(df3)
  )

  # Reconciliação exata (tolerância zero) com TabNet/DATASUS na Etapa 3 (quando aplicável)
  if (!is.na(contrato$tabnet_total_etapa3)) {
    df3 <- df3 %>%
      chain_start() %>%
      verify(nrow(.) == contrato$tabnet_total_etapa3) %>%
      verify(sum(subtipo_avc_chr == "Hemorragico", na.rm = TRUE) == contrato$tabnet_hemorragico_etapa3) %>%
      verify(sum(subtipo_avc_chr == "Isquemico", na.rm = TRUE) == contrato$tabnet_isquemico_etapa3) %>%
      verify(sum(subtipo_avc_chr == "Nao_especificado", na.rm = TRUE) == contrato$tabnet_nao_espec_etapa3) %>%
      chain_end(error_fun = error_stop)
  }

  # Etapa 4: Critério etário — adultos >= 18 anos (COD_IDADE == "4" ou "5" centenários)
  df4 <- df3 %>%
    mutate(
      idade_anos = case_when(
        COD_IDADE == contrato$cod_idade_anos & !is.na(IDADE) & IDADE >= 0L & IDADE <= 99L ~ IDADE,
        COD_IDADE == contrato$cod_idade_centenario & !is.na(IDADE) & IDADE >= 0L          ~ 100L + IDADE,
        TRUE ~ NA_integer_
      )
    ) %>%
    filter(!is.na(idade_anos), idade_anos >= contrato$idade_minima_anos)

  atrito[[5L]] <- criar_linha_atrito(
    4L,
    "Etapa 4: Faixa etária adulta (>= 18 anos)",
    "COD_IDADE == '4' (IDADE >= 18) ou COD_IDADE == '5' (centenários: 100 + IDADE)",
    nrow(df3), nrow(df4)
  )

  # Etapa 5: Consistência temporal (DT_SAIDA >= DT_INTER)
  df5 <- df4 %>%
    filter(
      !is.na(DT_INTER),
      !is.na(DT_SAIDA),
      DT_SAIDA >= DT_INTER
    )

  atrito[[6L]] <- criar_linha_atrito(
    5L,
    "Etapa 5: Consistência temporal",
    "Exclusão de datas ausentes ou inconsistentes (DT_SAIDA < DT_INTER)",
    nrow(df4), nrow(df5)
  )

  # Etapa 6: Completude do desfecho hospitalar (MORTE não ausente em {0, 1})
  df6 <- df5 %>%
    filter(!is.na(MORTE), MORTE %in% c(0L, 1L))

  atrito[[7L]] <- criar_linha_atrito(
    6L,
    "Etapa 6: Completude do desfecho (MORTE)",
    "Exclusão de registros com MORTE ausente (NA) ou fora de {0, 1}",
    nrow(df5), nrow(df6)
  )

  # Engenharia de variáveis epidemiológicas + política explícita de SEXO ignorado
  df_cohorte <- df6 %>%
    mutate(
      subtipo_avc = factor(
        subtipo_avc_chr,
        levels = c("Isquemico", "Hemorragico", "Nao_especificado")
      ),
      faixa_etaria = factor(
        case_when(
          idade_anos >= 18L & idade_anos <= 59L ~ "18-59",
          idade_anos >= 60L & idade_anos <= 74L ~ "60-74",
          idade_anos >= 75L                     ~ "75+",
          TRUE ~ NA_character_
        ),
        levels = c("18-59", "60-74", "75+")
      ),
      sexo = factor(
        case_when(
          SEXO == "1" ~ "Masculino",
          SEXO == "3" ~ "Feminino",
          TRUE        ~ "Ignorado"
        ),
        levels = c("Feminino", "Masculino", "Ignorado")
      ),
      uso_uti = factor(
        if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      ),
      carater_internacao = factor(
        case_when(
          CAR_INT == "01" ~ "Eletivo",
          CAR_INT == "02" ~ "Urgencia",
          TRUE            ~ "Outros"
        ),
        levels = c("Eletivo", "Urgencia", "Outros")
      ),
      tempo_permanencia_dias = as.integer(DT_SAIDA - DT_INTER)
    ) %>%
    select(-subtipo_avc_chr)

  # Testes de invariância pós-coorte (Fail-Fast com assertr)
  df_cohorte <- df_cohorte %>%
    chain_start() %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    verify(idade_anos >= contrato$idade_minima_anos) %>%
    verify(!str_detect(DIAG_PRINC, "^(I69|G45)")) %>%
    assert(in_set(0L, 1L), MORTE) %>%
    assert(
      not_na,
      N_AIH, DT_INTER, DT_SAIDA, idade_anos,
      subtipo_avc, faixa_etaria, sexo, uso_uti, carater_internacao, MORTE
    ) %>%
    chain_end(error_fun = error_stop)

  attr(df_cohorte, "tabela_atrito") <- bind_rows(atrito)
  df_cohorte
}

#' 2.3 Vinculação segura com CNES-ST por chave composta (CNES + COMPETEN)
#' @param df_sih tibble da coorte retornado por filtrar_cohorte_avc()
#' @param df_cnes data.frame bruto do CNES-ST
#' @param contrato lista declarativa de regras de negócio
#' @return tibble enriquecido com atributos CNES e tabela_atrito atualizada
vincular_cnes_seguro <- function(df_sih, df_cnes, contrato = CONTRATO_UPSTREAM) {
  stopifnot("df_sih deve ser um data.frame." = is.data.frame(df_sih))
  stopifnot("df_cnes deve ser um data.frame." = is.data.frame(df_cnes))

  cols_faltantes <- setdiff(contrato$colunas_cnes_obrigatorias, names(df_cnes))
  if (length(cols_faltantes) > 0L) {
    stop(
      "Contrato de ingestão CNES violado. Colunas obrigatórias ausentes: ",
      paste(cols_faltantes, collapse = ", ")
    )
  }

  tabela_atrito_prev <- attr(df_sih, "tabela_atrito")
  n_antes_join <- nrow(df_sih)

  # Padronização e verificação de unicidade da chave composta no CNES
  cnes_prep <- df_cnes %>%
    as_tibble() %>%
    transmute(
      CNES         = str_pad(str_trim(as.character(CNES)), width = 7L, side = "left", pad = "0"),
      COMPETEN     = str_trim(as.character(COMPETEN)),
      NAT_JUR_CNES = str_trim(as.character(NAT_JUR)),
      QTLEIT34     = suppressWarnings(as.integer(str_trim(as.character(QTLEIT34)))),
      chave_cnes   = paste(CNES, COMPETEN, sep = "_")
    ) %>%
    chain_start() %>%
    assert(not_na, CNES, COMPETEN) %>%
    assert(is_uniq, chave_cnes) %>%
    chain_end(error_fun = error_stop) %>%
    select(-chave_cnes)

  # Left join estrito many-to-one (bloqueia explosão cartesiana em nível de dplyr e assertr)
  df_joined <- df_sih %>%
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
      natureza_juridica = factor(
        case_when(
          str_starts(NAT_JUR_CNES, "1") ~ "Publico",
          str_starts(NAT_JUR_CNES, "2") ~ "Privado",
          str_starts(NAT_JUR_CNES, "3") ~ "Sem_fins_lucrativos",
          TRUE                          ~ "Ignorado"
        ),
        levels = c("Publico", "Sem_fins_lucrativos", "Privado", "Ignorado")
      ),
      disp_uti_adulto = factor(
        case_when(
          !is.na(QTLEIT34) & QTLEIT34 > 0L  ~ "Sim",
          !is.na(QTLEIT34) & QTLEIT34 == 0L ~ "Nao",
          TRUE                              ~ "Ignorado"
        ),
        levels = c("Nao", "Sim", "Ignorado")
      )
    ) %>%
    chain_start() %>%
    assert(not_na, natureza_juridica, disp_uti_adulto) %>%
    chain_end(error_fun = error_stop)

  linha_join <- criar_linha_atrito(
    7L,
    "Etapa 7: Vinculação CNES-ST (left_join)",
    "left_join por chave composta (CNES + ANO_CMPT/MES_CMPT == COMPETEN), many-to-one",
    n_antes_join,
    nrow(df_joined)
  )

  if (!is.null(tabela_atrito_prev)) {
    attr(df_joined, "tabela_atrito") <- bind_rows(tabela_atrito_prev, linha_join)
  } else {
    attr(df_joined, "tabela_atrito") <- linha_join
  }

  df_joined
}

#' 2.4 Ajuste do modelo de Regressão de Poisson com variância robusta (Zou, 2004)
#' @param df tibble da coorte vinculada ao CNES
#' @return lista com modelo glm, matriz vcov robusta (HC0), tabela de RPs e diagnósticos
ajustar_modelo_letalidade <- function(df) {
  stopifnot("Entrada de ajustar_modelo_letalidade() deve ser um data.frame." = is.data.frame(df))

  vars_modelo <- c(
    "MORTE", "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_internacao", "natureza_juridica", "disp_uti_adulto"
  )

  df_mod <- df %>%
    select(all_of(vars_modelo)) %>%
    chain_start() %>%
    assert(not_na, everything()) %>%
    assert(in_set(0L, 1L), MORTE) %>%
    chain_end(error_fun = error_stop) %>%
    mutate(across(where(is.factor), droplevels))

  # Audita níveis mantidos e descartados após droplevels()
  niveis_ativos <- lapply(df_mod[setdiff(vars_modelo, "MORTE")], levels)
  niveis_insuficientes <- names(niveis_ativos)[vapply(niveis_ativos, length, integer(1L)) < 2L]
  if (length(niveis_insuficientes) > 0L) {
    stop(
      "Covariáveis sem variação (>= 2 níveis ativos) após droplevels(): ",
      paste(niveis_insuficientes, collapse = ", ")
    )
  }

  formula_mod <- MORTE ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_uti_adulto

  modelo <- stats::glm(
    formula = formula_mod,
    data    = df_mod,
    family  = stats::poisson(link = "log")
  )

  if (!isTRUE(modelo$converged)) {
    stop("O algoritmo IRLS do modelo de Poisson não convergiu.")
  }

  vcov_rob <- sandwich::vcovHC(modelo, type = "HC0")
  ct <- lmtest::coeftest(modelo, vcov. = vcov_rob)
  z_crit <- stats::qnorm(0.975)

  est <- as.numeric(ct[, "Estimate"])
  se  <- as.numeric(ct[, "Std. Error"])
  z   <- as.numeric(ct[, "z value"])
  pv  <- as.numeric(ct[, "Pr(>|z|)"])
  termos <- rownames(ct)

  # Mapeamento limpo de metadados de variável, categoria e referência
  mapa_vars <- tibble(
    termo = termos
  ) %>%
    mutate(
      variavel = case_when(
        termo == "(Intercept)"                    ~ "Intercepto",
        str_starts(termo, "subtipo_avc")          ~ "Subtipo de AVC",
        str_starts(termo, "faixa_etaria")         ~ "Faixa etaria",
        str_starts(termo, "sexo")                 ~ "Sexo",
        str_starts(termo, "uso_uti")              ~ "Uso de UTI",
        str_starts(termo, "carater_internacao")   ~ "Carater da internacao",
        str_starts(termo, "natureza_juridica")    ~ "Natureza juridica do hospital",
        str_starts(termo, "disp_uti_adulto")      ~ "Disponibilidade de leitos UTI adulto (CNES)",
        TRUE                                      ~ "Outro"
      ),
      categoria = case_when(
        termo == "(Intercept)"                    ~ "(Intercepto)",
        str_starts(termo, "subtipo_avc")          ~ str_remove(termo, "^subtipo_avc"),
        str_starts(termo, "faixa_etaria")         ~ str_remove(termo, "^faixa_etaria"),
        str_starts(termo, "sexo")                 ~ str_remove(termo, "^sexo"),
        str_starts(termo, "uso_uti")              ~ str_remove(termo, "^uso_uti"),
        str_starts(termo, "carater_internacao")   ~ str_remove(termo, "^carater_internacao"),
        str_starts(termo, "natureza_juridica")    ~ str_remove(termo, "^natureza_juridica"),
        str_starts(termo, "disp_uti_adulto")      ~ str_remove(termo, "^disp_uti_adulto"),
        TRUE                                      ~ termo
      ),
      referencia = case_when(
        termo == "(Intercept)"                    ~ "-",
        str_starts(termo, "subtipo_avc")          ~ levels(df_mod$subtipo_avc)[1L],
        str_starts(termo, "faixa_etaria")         ~ levels(df_mod$faixa_etaria)[1L],
        str_starts(termo, "sexo")                 ~ levels(df_mod$sexo)[1L],
        str_starts(termo, "uso_uti")              ~ levels(df_mod$uso_uti)[1L],
        str_starts(termo, "carater_internacao")   ~ levels(df_mod$carater_internacao)[1L],
        str_starts(termo, "natureza_juridica")    ~ levels(df_mod$natureza_juridica)[1L],
        str_starts(termo, "disp_uti_adulto")      ~ levels(df_mod$disp_uti_adulto)[1L],
        TRUE                                      ~ "-"
      )
    )

  tabela_rp <- mapa_vars %>%
    mutate(
      beta                 = round(est, 6),
      erro_padrao_robusto  = round(se, 6),
      rp_ajustada          = round(exp(est), 4),
      ic95_inf             = round(exp(est - z_crit * se), 4),
      ic95_sup             = round(exp(est + z_crit * se), 4),
      estatistica_z        = round(z, 4),
      p_valor              = signif(pv, 4),
      p_valor_formatado    = if_else(pv < 0.001, "<0.001", sprintf("%.4f", pv)),
      n_modelo             = nrow(df_mod)
    ) %>%
    chain_start() %>%
    assert(not_na, rp_ajustada, ic95_inf, ic95_sup, p_valor) %>%
    verify(all(is.finite(rp_ajustada))) %>%
    chain_end(error_fun = error_stop)

  list(
    modelo        = modelo,
    vcov_robusta  = vcov_rob,
    tabela_rp     = tabela_rp,
    diagnosticos  = list(
      n_observacoes = nrow(df_mod),
      n_obitos      = sum(df_mod$MORTE),
      converged     = modelo$converged,
      aic           = AIC(modelo),
      deviance      = deviance(modelo),
      niveis_ativos = niveis_ativos
    )
  )
}

# Orquestrador puro da coorte (compatível diretamente com validar_pipeline_no_sintetico)
executar_pipeline_cohorte <- function(df_sih, df_cnes, contrato = CONTRATO_UPSTREAM) {
  df_sih %>%
    validar_ingestao_sih(contrato = contrato) %>%
    filtrar_cohorte_avc(contrato = contrato) %>%
    vincular_cnes_seguro(df_cnes = df_cnes, contrato = contrato)
}

# ==============================================================================
# 3. FUNÇÃO DE LETALIDADE ESTRATIFICADA (COM IC 95% DE WILSON)
# ==============================================================================

calcular_ic_wilson <- function(x, n, z = qnorm(0.975)) {
  p <- x / n
  denom <- 1 + z^2 / n
  centro <- (p + z^2 / (2 * n)) / denom
  margem <- (z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n)) / denom
  tibble(
    ic95_inf_pct = round(100 * pmax(0, centro - margem), 2),
    ic95_sup_pct = round(100 * pmin(1, centro + margem), 2)
  )
}

calcular_letalidade_estratificada <- function(df) {
  resumir_estrato <- function(dados, var_nome, label_estrato) {
    dados %>%
      mutate(.cat = as.character(.data[[var_nome]])) %>%
      group_by(.cat) %>%
      summarise(
        n_internacoes = n(),
        n_obitos      = sum(MORTE),
        .groups       = "drop"
      ) %>%
      mutate(
        estrato        = label_estrato,
        categoria      = .cat,
        pct_cohorte    = round(100 * n_internacoes / nrow(dados), 2),
        letalidade_pct = round(100 * n_obitos / n_internacoes, 2)
      ) %>%
      bind_cols(calcular_ic_wilson(.$n_obitos, .$n_internacoes)) %>%
      select(estrato, categoria, n_internacoes, pct_cohorte, n_obitos, letalidade_pct, ic95_inf_pct, ic95_sup_pct)
  }

  # Global
  n_tot <- nrow(df)
  ob_tot <- sum(df$MORTE)
  global_tbl <- tibble(
    estrato        = "Global",
    categoria      = "Total MT (Adultos >= 18 anos)",
    n_internacoes  = n_tot,
    pct_cohorte    = 100.00,
    n_obitos       = ob_tot,
    letalidade_pct = round(100 * ob_tot / n_tot, 2)
  ) %>%
    bind_cols(calcular_ic_wilson(ob_tot, n_tot))

  # Ordenação explícita das categorias
  ordem_subtipo <- c("Isquemico", "Hemorragico", "Nao_especificado")
  ordem_faixa   <- c("18-59", "60-74", "75+")
  ordem_sexo    <- c("Feminino", "Masculino", "Ignorado")
  ordem_uti     <- c("Nao", "Sim")

  tbl_subtipo <- resumir_estrato(df, "subtipo_avc", "Subtipo de AVC") %>%
    mutate(categoria = factor(categoria, levels = ordem_subtipo)) %>%
    arrange(categoria) %>%
    mutate(categoria = as.character(categoria))

  tbl_faixa <- resumir_estrato(df, "faixa_etaria", "Faixa etaria") %>%
    mutate(categoria = factor(categoria, levels = ordem_faixa)) %>%
    arrange(categoria) %>%
    mutate(categoria = as.character(categoria))

  tbl_sexo <- resumir_estrato(df, "sexo", "Sexo") %>%
    mutate(categoria = factor(categoria, levels = ordem_sexo)) %>%
    arrange(categoria) %>%
    mutate(categoria = as.character(categoria))

  tbl_uti <- resumir_estrato(df, "uso_uti", "Uso de UTI") %>%
    mutate(categoria = factor(categoria, levels = ordem_uti)) %>%
    arrange(categoria) %>%
    mutate(categoria = as.character(categoria))

  bind_rows(global_tbl, tbl_subtipo, tbl_faixa, tbl_sexo, tbl_uti)
}

# ==============================================================================
# 4. GATEKEEPER: VALIDAÇÃO PRÉVIA OBRIGATÓRIA EM CASOS-LIMITE SINTÉTICOS
# ==============================================================================

message("=== [GATEKEEPER 1/2] Executando validação no dataset sintético de casos-limite ===")
source("gerar_casos_limite_avc.R")

passou_sintetico <- validar_pipeline_no_sintetico(executar_pipeline_cohorte)
stopifnot("Pipeline BLOQUEADO: falhou na validação sintética oficial." = isTRUE(passou_sintetico))

# Verificação adicional da política de SEXO ignorado (sem NA silencioso + droplevels)
message("=== [GATEKEEPER 2/2] Auditando política explícita de SEXO == 'Ignorado' ===")
dados_sint_aux <- gerar_dados_sinteticos_avc()
sih_sexo_ign <- dados_sint_aux$sih %>%
  mutate(SEXO = if_else(N_AIH == "5124100000005", "9", SEXO))
contrato_sint <- CONTRATO_UPSTREAM
for (nm in grep("^tabnet_", names(contrato_sint), value = TRUE)) {
  contrato_sint[[nm]] <- NA_integer_
}
res_sexo_ign <- executar_pipeline_cohorte(sih_sexo_ign, dados_sint_aux$cnes, contrato = contrato_sint)
stopifnot(
  "FALHA DE POLÍTICA SEXO IGNORADO: registro com SEXO='9' gerou NA ou não foi rotulado como 'Ignorado'." =
    !any(is.na(res_sexo_ign$sexo)) &&
    identical(
      as.character(res_sexo_ign$sexo[res_sexo_ign$N_AIH == "5124100000005"]),
      "Ignorado"
    )
)
message("SUCESSO: Política de SEXO ignorado validada sem geração de NAs silenciosos.")

# ==============================================================================
# 5. EXECUÇÃO NA BASE REAL DO DATASUS (LIBERADA APÓS 100% NOS TESTES SINTÉTICOS)
# ==============================================================================

message("\n=== Iniciando processamento na base real SIH/CNES Mato Grosso (2023-2025) ===")
dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

sih_real  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_real <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

cohorte_mt <- executar_pipeline_cohorte(
  df_sih   = sih_real,
  df_cnes  = cnes_real,
  contrato = CONTRATO_UPSTREAM
)

tabela_atrito_strobe <- attr(cohorte_mt, "tabela_atrito")
tabela_letalidade    <- calcular_letalidade_estratificada(cohorte_mt)
resultado_modelo     <- ajustar_modelo_letalidade(cohorte_mt)
tabela_poisson_rp    <- resultado_modelo$tabela_rp

# ==============================================================================
# 6. EXPORTAÇÃO DOS ARTEFATOS OBRIGATÓRIOS (CSVs)
# ==============================================================================

readr::write_csv(tabela_atrito_strobe, "outputs/tabela_atrito_strobe.csv")
readr::write_csv(tabela_letalidade,    "outputs/tabela_letalidade_estratificada.csv")
readr::write_csv(tabela_poisson_rp,    "outputs/tabela_modelo_poisson_rp.csv")

message("\n=== RESUMO DE EXECUÇÃO (BASE REAL MT 2023-2025) ===")
message("Coorte final de adultos (>=18 anos): N = ", nrow(cohorte_mt),
        " | Óbitos = ", sum(cohorte_mt$MORTE),
        " | Letalidade global = ", sprintf("%.2f%%", 100 * mean(cohorte_mt$MORTE)))
message("Centenários (COD_IDADE == '5') preservados: ", sum(cohorte_mt$COD_IDADE == "5"))
message("Registros com SEXO == 'Ignorado': ", sum(cohorte_mt$sexo == "Ignorado"))
message("Reconciliação TabNet Etapa 3: 10.248 (1.721 Hemorrágico | 732 Isquêmico | 7.795 Não especificado) -> VALIDADA (tolerância zero)")
message("Níveis ativos no modelo após droplevels():")
print(resultado_modelo$diagnosticos$niveis_ativos)

cat("\n--- Tabela de Atrito (STROBE) ---\n")
print(tabela_atrito_strobe, n = Inf, width = Inf)

cat("\n--- Letalidade Estratificada ---\n")
print(tabela_letalidade, n = Inf, width = Inf)

cat("\n--- Modelo de Poisson com Variância Robusta (RP Ajustadas) ---\n")
print(tabela_poisson_rp, n = Inf, width = Inf)
