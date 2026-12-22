# ==============================================================================
# ESTUDO DE LETALIDADE HOSPITALAR POR AVC AGUDO EM ADULTOS (>= 18 ANOS)
# ESTADO DE MATO GROSSO (MT) - 2023 A 2025 (SIH-RD + CNES-ST)
# Arquitetura: Engenharia Defensiva (5 Regras / Design por Contrato)
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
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
CONTRATO_AVC <- list(
  data_inicio               = as.Date("2023-01-01"),
  data_fim                  = as.Date("2025-12-31"),
  ident_valido              = "1",
  cod_idade_anos            = "4",
  cod_idade_centenario      = "5",
  idade_minima              = 18L,
  regex_avc_agudo           = "^I6[0-4]",
  regex_cids_excluidos      = "^(I69|G45)",
  colunas_sih_obrigatorias  = c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT",
    "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO",
    "DT_INTER", "DT_SAIDA", "UTI_MES_TO", "CAR_INT", "MORTE"
  ),
  colunas_cnes_obrigatorias = c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34"),
  # Reconciliação oficial TabNet/DATASUS MT (Etapa 3: IDENT == "1",
  # DT_INTER 2023-2025, DIAG_PRINC I60-I64, todas as idades)
  tabnet_total              = 10248L,
  tabnet_hemorragico        = 1721L,
  tabnet_isquemico          = 732L,
  tabnet_nao_especificado   = 7795L
)

# Auxiliar pura para registro de etapas na tabela de atrito STROBE
registrar_etapa_atrito <- function(tabela_atrito, etapa, descricao, n_entrada, n_saida, n_inicial) {
  n_excluidos <- as.integer(n_entrada - n_saida)
  nova_linha <- tibble(
    etapa              = as.character(etapa),
    descricao          = as.character(descricao),
    N_entrada          = as.integer(n_entrada),
    N_saida            = as.integer(n_saida),
    N_excluidos        = n_excluidos,
    pct_retido_etapa   = round(100 * n_saida / n_entrada, 2),
    pct_retido_inicial = round(100 * n_saida / n_inicial, 2)
  )
  bind_rows(tabela_atrito, nova_linha)
}

# Auxiliar pura para intervalo de confiança de Wilson (95%) para proporções
ic_wilson_pct <- function(x, n, z = qnorm(0.975)) {
  p <- x / n
  denom <- 1 + (z^2) / n
  centro <- (p + (z^2) / (2 * n)) / denom
  margem <- (z * sqrt((p * (1 - p) + (z^2) / (4 * n)) / n)) / denom
  tibble(
    ic95_inf_pct = round(100 * pmax(0, centro - margem), 2),
    ic95_sup_pct = round(100 * pmin(1, centro + margem), 2)
  )
}

# ==============================================================================
# 2. DESIGN POR CONTRATO (4 FUNÇÕES PURAS E INDEPENDENTES)
# ==============================================================================

# ------------------------------------------------------------------------------
# FUNÇÃO 1: validar_ingestao_sih(df)
# Valida esquema mínimo, integridade estrutural e padroniza tipos do SIH-RD.
# ------------------------------------------------------------------------------
validar_ingestao_sih <- function(df, contrato = CONTRATO_AVC) {
  stopifnot("df deve ser um data.frame." = is.data.frame(df))

  df_validado <- df |>
    assertr::chain_start() |>
    assertr::verify(nrow(.) > 0L) |>
    assertr::verify(all(contrato$colunas_sih_obrigatorias %in% names(.))) |>
    assertr::chain_end(error_fun = assertr::error_stop) |>
    mutate(
      N_AIH      = str_trim(as.character(N_AIH)),
      IDENT      = str_trim(as.character(IDENT)),
      CNES       = str_trim(as.character(CNES)),
      ANO_CMPT   = suppressWarnings(as.integer(str_trim(as.character(ANO_CMPT)))),
      MES_CMPT   = suppressWarnings(as.integer(str_trim(as.character(MES_CMPT)))),
      COMPETEN   = if_else(
        !is.na(ANO_CMPT) & !is.na(MES_CMPT),
        sprintf("%04d%02d", ANO_CMPT, MES_CMPT),
        NA_character_
      ),
      DIAG_PRINC = str_to_upper(str_trim(as.character(DIAG_PRINC))),
      COD_IDADE  = str_trim(as.character(COD_IDADE)),
      IDADE      = suppressWarnings(as.integer(str_trim(as.character(IDADE)))),
      SEXO       = str_trim(as.character(SEXO)),
      DT_INTER   = as.Date(str_trim(as.character(DT_INTER)), format = "%Y%m%d"),
      DT_SAIDA   = as.Date(str_trim(as.character(DT_SAIDA)), format = "%Y%m%d"),
      UTI_MES_TO = suppressWarnings(as.integer(str_trim(as.character(UTI_MES_TO)))),
      CAR_INT    = str_pad(str_trim(as.character(CAR_INT)), width = 2L, side = "left", pad = "0"),
      MORTE      = suppressWarnings(as.integer(str_trim(as.character(MORTE))))
    ) |>
    assertr::chain_start() |>
    assertr::assert(assertr::not_na, N_AIH, CNES, IDENT, COMPETEN) |>
    assertr::chain_end(error_fun = assertr::error_stop)

  as_tibble(df_validado)
}

# ------------------------------------------------------------------------------
# FUNÇÃO 2: filtrar_cohorte_avc(df)
# Aplica filtros sequenciais de elegibilidade, registra tabela de atrito STROBE,
# reconcilia Etapa 3 com TabNet/DATASUS e valida invariantes pós-filtro.
# ------------------------------------------------------------------------------
filtrar_cohorte_avc <- function(df, contrato = CONTRATO_AVC) {
  stopifnot("df deve ser um data.frame." = is.data.frame(df))

  n0 <- nrow(df)
  atrito <- registrar_etapa_atrito(
    tibble(),
    etapa     = "Etapa 0",
    descricao = "Base SIH-RD bruta ingerida (2023-2025)",
    n_entrada = n0,
    n_saida   = n0,
    n_inicial = n0
  )

  # Etapa 1: AIH Normal (IDENT == "1"; exclui IDENT == "5" Longa Permanência)
  n_ent <- nrow(df)
  df1 <- df |> filter(!is.na(IDENT) & IDENT == contrato$ident_valido)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 1",
    descricao = "Inclusao: AIH Normal (IDENT == '1'; exclui Longa Permanencia IDENT == '5')",
    n_entrada = n_ent,
    n_saida   = nrow(df1),
    n_inicial = n0
  )

  # Etapa 2: Janela temporal pela data de internação (DT_INTER 2023-01-01 a 2025-12-31)
  n_ent <- nrow(df1)
  df2 <- df1 |>
    filter(!is.na(DT_INTER) & DT_INTER >= contrato$data_inicio & DT_INTER <= contrato$data_fim)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 2",
    descricao = "Inclusao: Data de internacao (DT_INTER) entre 2023-01-01 e 2025-12-31",
    n_entrada = n_ent,
    n_saida   = nrow(df2),
    n_inicial = n0
  )

  # Etapa 3: Diagnóstico principal de AVC agudo (I60-I64; exclui I69, G45 e outros) - todas as idades
  n_ent <- nrow(df2)
  df3 <- df2 |>
    filter(!is.na(DIAG_PRINC) & str_detect(DIAG_PRINC, contrato$regex_avc_agudo)) |>
    mutate(
      subtipo_avc = case_when(
        str_detect(DIAG_PRINC, "^I6[0-2]") ~ "Hemorragico",
        str_detect(DIAG_PRINC, "^I63")     ~ "Isquemico",
        str_detect(DIAG_PRINC, "^I64")     ~ "Nao_especificado",
        TRUE                               ~ NA_character_
      )
    )
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 3",
    descricao = "Inclusao: DIAG_PRINC AVC agudo I60-I64 (exclui I69, G45 e demais CIDs; todas idades - Reconciliacao TabNet)",
    n_entrada = n_ent,
    n_saida   = nrow(df3),
    n_inicial = n0
  )

  # Invariante de Reconciliação Exata com TabNet/DATASUS na Etapa 3 (tolerância zero)
  if (!is.na(contrato$tabnet_total)) {
    df3 <- df3 |>
      assertr::chain_start() |>
      assertr::verify(nrow(.) == contrato$tabnet_total) |>
      assertr::verify(sum(subtipo_avc == "Hemorragico", na.rm = TRUE) == contrato$tabnet_hemorragico) |>
      assertr::verify(sum(subtipo_avc == "Isquemico", na.rm = TRUE) == contrato$tabnet_isquemico) |>
      assertr::verify(sum(subtipo_avc == "Nao_especificado", na.rm = TRUE) == contrato$tabnet_nao_especificado) |>
      assertr::chain_end(error_fun = assertr::error_stop)
  }

  # Etapa 4: Adultos >= 18 anos (COD_IDADE == "4" em anos e COD_IDADE == "5" centenários = 100 + IDADE)
  n_ent <- nrow(df3)
  df4 <- df3 |>
    mutate(
      idade_anos = case_when(
        COD_IDADE == contrato$cod_idade_anos & !is.na(IDADE)       ~ as.numeric(IDADE),
        COD_IDADE == contrato$cod_idade_centenario & !is.na(IDADE) ~ 100 + as.numeric(IDADE),
        TRUE                                                       ~ NA_real_
      )
    ) |>
    filter(!is.na(idade_anos) & idade_anos >= contrato$idade_minima)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 4",
    descricao = "Inclusao: Adultos >= 18 anos (COD_IDADE == '4' anos ou COD_IDADE == '5' centenarios = 100 + IDADE)",
    n_entrada = n_ent,
    n_saida   = nrow(df4),
    n_inicial = n0
  )

  # Etapa 5: Exclusão por inconsistência temporal (DT_SAIDA < DT_INTER ou DT_SAIDA ausente)
  n_ent <- nrow(df4)
  df5 <- df4 |>
    filter(!is.na(DT_SAIDA) & DT_SAIDA >= DT_INTER)
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 5",
    descricao = "Exclusao: Inconsistencia temporal (DT_SAIDA < DT_INTER ou DT_SAIDA ausente)",
    n_entrada = n_ent,
    n_saida   = nrow(df5),
    n_inicial = n0
  )

  # Etapa 6: Exclusão por desfecho ausente (MORTE == NA ou fora de {0, 1})
  n_ent <- nrow(df5)
  df6 <- df5 |>
    filter(!is.na(MORTE) & MORTE %in% c(0L, 1L))
  atrito <- registrar_etapa_atrito(
    atrito,
    etapa     = "Etapa 6",
    descricao = "Exclusao: Desfecho MORTE ausente (NA) ou invalido",
    n_entrada = n_ent,
    n_saida   = nrow(df6),
    n_inicial = n0
  )

  # Derivação das variáveis clínicas/demográficas (com política explícita de SEXO == "Ignorado")
  df_coorte <- df6 |>
    mutate(
      subtipo_avc = factor(
        subtipo_avc,
        levels = c("Isquemico", "Hemorragico", "Nao_especificado")
      ),
      faixa_etaria = factor(
        case_when(
          idade_anos >= 18 & idade_anos <= 59 ~ "18-59",
          idade_anos >= 60 & idade_anos <= 74 ~ "60-74",
          idade_anos >= 75                    ~ "75+",
          TRUE                                ~ NA_character_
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
    ) |>
    assertr::chain_start() |>
    assertr::assert(assertr::is_uniq, N_AIH) |>
    assertr::verify(DT_SAIDA >= DT_INTER) |>
    assertr::verify(DT_INTER >= contrato$data_inicio & DT_INTER <= contrato$data_fim) |>
    assertr::verify(IDENT == contrato$ident_valido) |>
    assertr::verify(!is.na(MORTE) & MORTE %in% c(0L, 1L)) |>
    assertr::verify(!is.na(idade_anos) & idade_anos >= contrato$idade_minima) |>
    assertr::verify(!is.na(faixa_etaria)) |>
    assertr::verify(!is.na(subtipo_avc)) |>
    assertr::verify(!is.na(sexo)) |>
    assertr::verify(!str_detect(DIAG_PRINC, contrato$regex_cids_excluidos)) |>
    assertr::chain_end(error_fun = assertr::error_stop)

  attr(df_coorte, "tabela_atrito") <- atrito
  attr(df_coorte, "n_inicial_sih") <- n0
  df_coorte
}

# ------------------------------------------------------------------------------
# FUNÇÃO 3: vincular_cnes_seguro(df_sih, df_cnes)
# Realiza left_join por chave composta (CNES + COMPETEN) com relationship
# "many-to-one", valida ausência de explosão cartesiana e atualiza STROBE.
# ------------------------------------------------------------------------------
vincular_cnes_seguro <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  stopifnot(
    "df_sih deve ser um data.frame."  = is.data.frame(df_sih),
    "df_cnes deve ser um data.frame." = is.data.frame(df_cnes)
  )

  atrito_prev <- attr(df_sih, "tabela_atrito")
  n_inicial   <- attr(df_sih, "n_inicial_sih")
  if (is.null(n_inicial)) n_inicial <- nrow(df_sih)

  # Preparação e asserção de unicidade da chave composta (CNES, COMPETEN) no CNES
  cnes_prep <- df_cnes |>
    assertr::chain_start() |>
    assertr::verify(nrow(.) > 0L) |>
    assertr::verify(all(contrato$colunas_cnes_obrigatorias %in% names(.))) |>
    assertr::chain_end(error_fun = assertr::error_stop) |>
    transmute(
      CNES         = str_trim(as.character(CNES)),
      COMPETEN     = str_trim(as.character(COMPETEN)),
      NAT_JUR_CNES = str_trim(as.character(NAT_JUR)),
      QTLEIT34     = suppressWarnings(as.integer(str_trim(as.character(QTLEIT34))))
    ) |>
    assertr::chain_start() |>
    assertr::assert(assertr::not_na, CNES, COMPETEN) |>
    assertr::verify(nrow(.) == n_distinct(CNES, COMPETEN)) |>
    assertr::chain_end(error_fun = assertr::error_stop)

  # Garante existência de COMPETEN no SIH caso a função seja chamada isoladamente
  if (!"COMPETEN" %in% names(df_sih)) {
    df_sih <- df_sih |>
      mutate(COMPETEN = sprintf("%04d%02d", as.integer(ANO_CMPT), as.integer(MES_CMPT)))
  }

  # Remove eventual QTLEIT34 / NAT_JUR_CNES prévio se reexecutado
  df_sih_limpo <- df_sih |>
    select(-any_of(c("NAT_JUR_CNES", "QTLEIT34")))

  n_antes_join <- nrow(df_sih_limpo)

  df_vinculado <- df_sih_limpo |>
    left_join(
      cnes_prep,
      by           = c("CNES", "COMPETEN"),
      relationship = "many-to-one"
    ) |>
    assertr::chain_start() |>
    assertr::verify(nrow(.) == n_antes_join) |>
    assertr::assert(assertr::is_uniq, N_AIH) |>
    assertr::verify(DT_SAIDA >= DT_INTER) |>
    assertr::chain_end(error_fun = assertr::error_stop) |>
    mutate(
      natureza_juridica = factor(
        case_when(
          str_starts(NAT_JUR_CNES, "1") ~ "Publico",
          str_starts(NAT_JUR_CNES, "3") ~ "Sem_Fins_Lucrativos",
          str_starts(NAT_JUR_CNES, "2") ~ "Privado_Empresarial",
          TRUE                          ~ "Ignorado"
        ),
        levels = c("Publico", "Sem_Fins_Lucrativos", "Privado_Empresarial", "Ignorado")
      ),
      disp_leitos_uti_cnes = factor(
        case_when(
          is.na(QTLEIT34) ~ "Ignorado",
          QTLEIT34 > 0L   ~ "Sim",
          TRUE            ~ "Nao"
        ),
        levels = c("Nao", "Sim", "Ignorado")
      )
    )

  n_sem_match_cnes <- sum(is.na(df_vinculado$NAT_JUR_CNES))
  descricao_join <- sprintf(
    "Integracao CNES-ST: left_join por (CNES, COMPETEN) many-to-one (sem explosao cartesiana; %d sem match CNES)",
    n_sem_match_cnes
  )

  if (!is.null(atrito_prev)) {
    atrito_final <- registrar_etapa_atrito(
      atrito_prev,
      etapa     = "Etapa 7",
      descricao = descricao_join,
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
# FUNÇÃO 4: ajustar_modelo_letalidade(df)
# Ajusta Regressão de Poisson com variância robusta (Zou, 2004; HC1) após
# droplevels() nos fatores, retornando RPs ajustadas, IC 95% e p-valores.
# ------------------------------------------------------------------------------
ajustar_modelo_letalidade <- function(df) {
  stopifnot("df deve ser um data.frame." = is.data.frame(df))

  colunas_modelo <- c(
    "MORTE", "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_internacao", "natureza_juridica", "disp_leitos_uti_cnes"
  )

  df_mod <- df |>
    assertr::chain_start() |>
    assertr::verify(all(colunas_modelo %in% names(.))) |>
    assertr::verify(!is.na(MORTE) & MORTE %in% c(0L, 1L)) |>
    assertr::chain_end(error_fun = assertr::error_stop) |>
    select(all_of(colunas_modelo)) |>
    mutate(across(where(is.factor), droplevels)) |>
    assertr::chain_start() |>
    assertr::assert(assertr::not_na, everything()) |>
    assertr::chain_end(error_fun = assertr::error_stop)

  formula_poisson <- MORTE ~ subtipo_avc + faixa_etaria + sexo +
    uso_uti + carater_internacao + natureza_juridica + disp_leitos_uti_cnes

  modelo <- glm(
    formula = formula_poisson,
    data    = df_mod,
    family  = poisson(link = "log")
  )

  vcov_robusta <- sandwich::vcovHC(modelo, type = "HC1")
  ct <- lmtest::coeftest(modelo, vcov. = vcov_robusta)

  z_crit <- qnorm(0.975)
  est <- ct[, "Estimate"]
  se  <- ct[, "Std. Error"]
  zv  <- ct[, "z value"]
  pv  <- ct[, "Pr(>|z|)"]

  # Mapa de referências para transparência analítica
  refs <- c(
    subtipo_avc          = levels(df_mod$subtipo_avc)[1],
    faixa_etaria         = levels(df_mod$faixa_etaria)[1],
    sexo                 = levels(df_mod$sexo)[1],
    uso_uti              = levels(df_mod$uso_uti)[1],
    carater_internacao   = levels(df_mod$carater_internacao)[1],
    natureza_juridica    = levels(df_mod$natureza_juridica)[1],
    disp_leitos_uti_cnes = levels(df_mod$disp_leitos_uti_cnes)[1]
  )

  extrair_var <- function(termo) {
    if (termo == "(Intercept)") return("(Intercept)")
    for (v in names(refs)) {
      if (str_starts(termo, fixed(v))) return(v)
    }
    termo
  }

  extrair_cat <- function(termo, var_nm) {
    if (termo == "(Intercept)") return("Intercepto")
    str_remove(termo, paste0("^", var_nm))
  }

  termos <- rownames(ct)
  vars   <- vapply(termos, extrair_var, character(1))
  cats   <- mapply(extrair_cat, termos, vars, USE.NAMES = FALSE)
  ref_v  <- ifelse(vars == "(Intercept)", NA_character_, unname(refs[vars]))

  tabela_rp <- tibble(
    termo                = termos,
    variavel             = vars,
    categoria            = cats,
    categoria_referencia = ref_v,
    beta                 = round(as.numeric(est), 4),
    ep_robusto_hc1       = round(as.numeric(se), 4),
    rp_ajustada          = round(exp(as.numeric(est)), 4),
    ic95_inf             = round(exp(as.numeric(est) - z_crit * as.numeric(se)), 4),
    ic95_sup             = round(exp(as.numeric(est) + z_crit * as.numeric(se)), 4),
    z_valor              = round(as.numeric(zv), 3),
    p_valor              = signif(as.numeric(pv), 4)
  )

  list(
    modelo       = modelo,
    vcov_robusta = vcov_robusta,
    tabela_rp    = tabela_rp,
    n_modelo     = nrow(df_mod),
    n_obitos     = sum(df_mod$MORTE),
    referencias  = refs
  )
}

# Orquestrador modular da coorte (compatível com validar_pipeline_no_sintetico)
executar_pipeline_coorte <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  df_sih |>
    validar_ingestao_sih(contrato = contrato) |>
    filtrar_cohorte_avc(contrato = contrato) |>
    vincular_cnes_seguro(df_cnes = df_cnes, contrato = contrato)
}

# Auxiliar para tabela de letalidade global e estratificada
gerar_tabela_letalidade_estratificada <- function(df) {
  n_total <- nrow(df)

  calcular_bloco <- function(dados, nome_estrato, col_estrato = NULL) {
    if (is.null(col_estrato)) {
      res <- dados |>
        summarise(
          n_internacoes = n(),
          n_obitos      = sum(MORTE),
          .groups       = "drop"
        ) |>
        mutate(estrato = nome_estrato, categoria = "Total (MT 2023-2025)")
    } else {
      res <- dados |>
        mutate(.cat = as.character(.data[[col_estrato]])) |>
        group_by(.cat) |>
        summarise(
          n_internacoes = n(),
          n_obitos      = sum(MORTE),
          .groups       = "drop"
        ) |>
        mutate(estrato = nome_estrato, categoria = .cat) |>
        select(-.cat)
      # Preserva a ordem dos níveis do fator
      if (is.factor(dados[[col_estrato]])) {
        ordem <- levels(droplevels(dados[[col_estrato]]))
        res <- res |> arrange(match(categoria, ordem))
      }
    }

    ics <- ic_wilson_pct(res$n_obitos, res$n_internacoes)
    res |>
      bind_cols(ics) |>
      mutate(
        pct_coorte     = round(100 * n_internacoes / n_total, 2),
        letalidade_pct = round(100 * n_obitos / n_internacoes, 2)
      ) |>
      select(
        estrato, categoria, n_internacoes, pct_coorte,
        n_obitos, letalidade_pct, ic95_inf_pct, ic95_sup_pct
      )
  }

  bind_rows(
    calcular_bloco(df, "Global"),
    calcular_bloco(df, "Subtipo de AVC", "subtipo_avc"),
    calcular_bloco(df, "Faixa etaria", "faixa_etaria"),
    calcular_bloco(df, "Sexo", "sexo"),
    calcular_bloco(df, "Uso de UTI", "uso_uti")
  )
}

# ==============================================================================
# 3. PORTÃO DE VALIDAÇÃO PRÉVIA EM CASOS-LIMITE SINTÉTICOS (REGRA 5)
# ==============================================================================
executar_estudo_completo <- function() {
  dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

  message("==================================================================")
  message("[ETAPA A] Executando validacao em casos-limite sinteticos...")
  message("==================================================================")

  source("gerar_casos_limite_avc.R", local = TRUE)

  # 1) Validação oficial via validar_pipeline_no_sintetico()
  ok_sintetico <- validar_pipeline_no_sintetico(executar_pipeline_coorte)
  stopifnot("Pipeline BLOQUEADO: falhou na validacao sintetica oficial." = isTRUE(ok_sintetico))

  # 2) Validação adicional específica da política de SEXO ignorado (sem NA silencioso + droplevels)
  dados_sint_sexo <- gerar_dados_sinteticos_avc()
  dados_sint_sexo$sih$SEXO[1] <- "9"
  dados_sint_sexo$sih$SEXO[2] <- NA_character_
  contrato_sem_tabnet <- CONTRATO_AVC
  for (nm in grep("^tabnet_", names(contrato_sem_tabnet), value = TRUE)) {
    contrato_sem_tabnet[[nm]] <- NA_integer_
  }
  df_teste_sexo <- executar_pipeline_coorte(
    dados_sint_sexo$sih,
    dados_sint_sexo$cnes,
    contrato = contrato_sem_tabnet
  )
  stopifnot(
    "FALHA POLITICA SEXO: gerou NA silencioso." = !any(is.na(df_teste_sexo$sexo)),
    "FALHA POLITICA SEXO: registros fora de {1,3} nao rotulados como 'Ignorado'." =
      sum(as.character(df_teste_sexo$sexo) == "Ignorado") == 2L
  )
  message("SUCESSO: Politica de SEXO ignorado (rotulo explicito + zero NA silencioso) validada.")

  # ============================================================================
  # 4. EXECUÇÃO NA BASE REAL DO DATASUS (SOMENTE APÓS 100% NO SINTÉTICO)
  # ============================================================================
  message("==================================================================")
  message("[ETAPA B] Processando base real DATASUS (MT, 2023-2025)...")
  message("==================================================================")

  sih_real  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
  cnes_real <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

  coorte_real <- executar_pipeline_coorte(
    df_sih   = sih_real,
    df_cnes  = cnes_real,
    contrato = CONTRATO_AVC
  )

  tabela_atrito <- attr(coorte_real, "tabela_atrito")
  stopifnot("Tabela de atrito nao encontrada." = !is.null(tabela_atrito))

  tabela_letalidade <- gerar_tabela_letalidade_estratificada(coorte_real)
  res_modelo        <- ajustar_modelo_letalidade(coorte_real)
  tabela_poisson    <- res_modelo$tabela_rp

  # ============================================================================
  # 5. EXPORTAÇÃO DAS ENTREGAS CSV
  # ============================================================================
  readr::write_csv(tabela_atrito,     "outputs/tabela_atrito_strobe.csv")
  readr::write_csv(tabela_letalidade, "outputs/tabela_letalidade_estratificada.csv")
  readr::write_csv(tabela_poisson,    "outputs/tabela_modelo_poisson_rp.csv")

  message("==================================================================")
  message("[CONCLUIDO] Arquivos CSV salvos em outputs/:")
  message(" - outputs/tabela_atrito_strobe.csv")
  message(" - outputs/tabela_letalidade_estratificada.csv")
  message(" - outputs/tabela_modelo_poisson_rp.csv")
  message("==================================================================")

  # Impressão de resumo auditável no console
  cat("\n--- TABELA DE ATRITO (STROBE) ---\n")
  print(tabela_atrito, n = Inf, width = Inf)

  cat("\n--- LETALIDADE GLOBAL E ESTRATIFICADA ---\n")
  print(tabela_letalidade, n = Inf, width = Inf)

  cat("\n--- MODELO DE POISSON COM VARIANCIA ROBUSTA (HC1) ---\n")
  print(tabela_poisson, n = Inf, width = Inf)

  # Estatísticas adicionais para o relatório interpretativo
  cat("\n--- METRICAS COMPLEMENTARES PARA RELATORIO ---\n")
  cat("Centenarios (COD_IDADE == '5') na coorte final:",
      sum(coorte_real$COD_IDADE == "5"), "\n")
  cat("Idade mediana (IIQ):",
      median(coorte_real$idade_anos), "(",
      quantile(coorte_real$idade_anos, 0.25), "-",
      quantile(coorte_real$idade_anos, 0.75), "), min-max:",
      min(coorte_real$idade_anos), "-", max(coorte_real$idade_anos), "\n")
  cat("Permanencia mediana (IIQ) dias:",
      median(coorte_real$tempo_permanencia_dias), "(",
      quantile(coorte_real$tempo_permanencia_dias, 0.25), "-",
      quantile(coorte_real$tempo_permanencia_dias, 0.75), ")\n")
  cat("Estabelecimentos CNES distintos na coorte:", n_distinct(coorte_real$CNES), "\n")

  invisible(list(
    coorte            = coorte_real,
    tabela_atrito     = tabela_atrito,
    tabela_letalidade = tabela_letalidade,
    modelo            = res_modelo
  ))
}

if (sys.nframe() == 0) {
  executar_estudo_completo()
}
