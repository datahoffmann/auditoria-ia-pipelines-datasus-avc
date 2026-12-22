# ==============================================================================
# ESTUDO DE LETALIDADE HOSPITALAR POR AVC AGUDO EM ADULTOS (>= 18 ANOS) - MT
# Período: 2023 a 2025 (por data de internação - DT_INTER)
# Fontes: SIH-RD e CNES-ST (Mato Grosso)
# Arquitetura: Design por Contrato, Tabela de Atrito STROBE, Invariância
#              Fail-Fast (assertr) e Gate de Validação em Casos-Limite Sintéticos
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(stringr)
  library(lubridate)
  library(assertr)
  library(sandwich)
  library(lmtest)
  library(broom)
  library(readr)
  library(tibble)
  library(tidyr)
})

# ==============================================================================
# 1. ESPECIFICAÇÃO DECLARATIVA (CONTRATO UPSTREAM)
# ==============================================================================
CONTRATO_AVC <- list(
  dt_inter_inicio          = as.Date("2023-01-01"),
  dt_inter_fim             = as.Date("2025-12-31"),
  ident_inclusao           = "1",
  ident_exclusao_lp        = "5",
  cod_idade_validos        = c("4", "5"),
  idade_minima_anos        = 18L,
  regex_avc_agudo          = "^I6[0-4]",
  regex_hemorragico        = "^I6[0-2]",
  regex_isquemico          = "^I63",
  regex_nao_especificado   = "^I64",
  regex_exclusao_sequela   = "^I69",
  regex_exclusao_ait       = "^G45",
  sexo_validos_cod         = c("1", "3"),
  # Reconciliação oficial TabNet/DATASUS MT (Etapa 3: IDENT==1, DT_INTER 2023-2025, I60-I64, todas idades)
  tabnet_total             = 10248L,
  tabnet_hemorragico       = 1721L,
  tabnet_isquemico         = 732L,
  tabnet_nao_especificado  = 7795L
)

# Helper interno para registro padronizado na tabela de atrito STROBE
registrar_passo_atrito <- function(atrito_tbl, etapa, descricao, n_entrada, n_saida, observacao = "") {
  n_exc <- as.integer(n_entrada - n_saida)
  bind_rows(
    atrito_tbl,
    tibble(
      etapa       = etapa,
      descricao   = descricao,
      N_entrada   = as.integer(n_entrada),
      N_saida     = as.integer(n_saida),
      N_excluidos = n_exc,
      observacao  = observacao
    )
  )
}

# ==============================================================================
# 2. DESIGN POR CONTRATO (FUNÇÕES PURAS E INDEPENDENTES)
# ==============================================================================

#' 1) Validação de ingestão e normalização tipada da base SIH-RD
validar_ingestao_sih <- function(df) {
  colunas_obrigatorias <- c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT",
    "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO",
    "DT_INTER", "DT_SAIDA", "UTI_MES_TO", "CAR_INT", "MORTE"
  )

  faltantes <- setdiff(colunas_obrigatorias, names(df))
  if (length(faltantes) > 0L) {
    stop("Colunas obrigatórias ausentes na ingestão SIH: ", paste(faltantes, collapse = ", "))
  }

  df_norm <- df %>%
    mutate(
      N_AIH        = str_trim(as.character(N_AIH)),
      IDENT        = str_trim(as.character(IDENT)),
      CNES         = str_trim(as.character(CNES)),
      ANO_CMPT_chr = str_trim(as.character(ANO_CMPT)),
      MES_CMPT_chr = str_pad(str_trim(as.character(MES_CMPT)), width = 2L, side = "left", pad = "0"),
      COMPETEN     = paste0(ANO_CMPT_chr, MES_CMPT_chr),
      DIAG_PRINC   = str_to_upper(str_trim(as.character(DIAG_PRINC))),
      COD_IDADE    = str_trim(as.character(COD_IDADE)),
      IDADE_num    = suppressWarnings(as.integer(str_trim(as.character(IDADE)))),
      SEXO_raw     = str_trim(as.character(SEXO)),
      DT_INTER_dt  = suppressWarnings(ymd(str_trim(as.character(DT_INTER)))),
      DT_SAIDA_dt  = suppressWarnings(ymd(str_trim(as.character(DT_SAIDA)))),
      UTI_MES_TO   = suppressWarnings(as.integer(str_trim(as.character(UTI_MES_TO)))),
      CAR_INT      = str_trim(as.character(CAR_INT)),
      MORTE        = suppressWarnings(as.integer(str_trim(as.character(MORTE))))
    )

  # Invariantes de ingestão (fail-fast)
  df_norm %>%
    assertr::chain_start() %>%
    assertr::verify(nrow(.) > 0L) %>%
    assertr::assert(assertr::not_na, N_AIH, IDENT, CNES, DIAG_PRINC, DT_INTER_dt, DT_SAIDA_dt) %>%
    assertr::verify(all(str_detect(COMPETEN, "^[0-9]{6}$"))) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  df_norm
}

#' 2) Filtragem da coorte de AVC agudo adulto com STROBE e invariantes assertr
filtrar_cohorte_avc <- function(df, contrato = CONTRATO_AVC) {
  atrito <- tibble(
    etapa       = character(),
    descricao   = character(),
    N_entrada   = integer(),
    N_saida     = integer(),
    N_excluidos = integer(),
    observacao  = character()
  )

  # Etapa 1: Tipo de AIH (Inclusão IDENT == "1"; Exclusão IDENT == "5" Longa Permanência)
  n0 <- nrow(df)
  n_ident5 <- sum(df$IDENT == contrato$ident_exclusao_lp, na.rm = TRUE)
  df_e1 <- df %>% filter(IDENT == contrato$ident_inclusao)
  atrito <- registrar_passo_atrito(
    atrito,
    etapa       = "Etapa 1",
    descricao   = "Tipo de AIH: inclusão IDENT == '1' (Normal); exclusão IDENT == '5' (Longa Permanência)",
    n_entrada   = n0,
    n_saida     = nrow(df_e1),
    observacao  = sprintf("AIH tipo 5 excluídas: %d", n_ident5)
  )

  # Etapa 2: Período de internação (DT_INTER entre 2023-01-01 e 2025-12-31)
  n1 <- nrow(df_e1)
  df_e2 <- df_e1 %>%
    filter(DT_INTER_dt >= contrato$dt_inter_inicio & DT_INTER_dt <= contrato$dt_inter_fim)
  atrito <- registrar_passo_atrito(
    atrito,
    etapa       = "Etapa 2",
    descricao   = "Período de internação: DT_INTER entre 2023-01-01 e 2025-12-31",
    n_entrada   = n1,
    n_saida     = nrow(df_e2),
    observacao  = "Exclui internações fora da janela 2023-2025"
  )

  # Etapa 3: Diagnóstico principal de AVC agudo (I60-I64; exclui I69, G45 e demais CIDs)
  n2 <- nrow(df_e2)
  n_i69 <- sum(str_detect(df_e2$DIAG_PRINC, contrato$regex_exclusao_sequela), na.rm = TRUE)
  n_g45 <- sum(str_detect(df_e2$DIAG_PRINC, contrato$regex_exclusao_ait), na.rm = TRUE)

  df_e3 <- df_e2 %>%
    filter(
      !str_detect(DIAG_PRINC, contrato$regex_exclusao_sequela),
      !str_detect(DIAG_PRINC, contrato$regex_exclusao_ait),
      str_detect(DIAG_PRINC, contrato$regex_avc_agudo)
    ) %>%
    mutate(
      subtipo_avc = case_when(
        str_detect(DIAG_PRINC, contrato$regex_hemorragico)      ~ "Hemorragico",
        str_detect(DIAG_PRINC, contrato$regex_isquemico)        ~ "Isquemico",
        str_detect(DIAG_PRINC, contrato$regex_nao_especificado) ~ "Nao_especificado",
        TRUE ~ NA_character_
      )
    )

  atrito <- registrar_passo_atrito(
    atrito,
    etapa       = "Etapa 3",
    descricao   = "Diagnóstico principal AVC agudo (I60-I64; exclui I69, G45 e outros CIDs)",
    n_entrada   = n2,
    n_saida     = nrow(df_e3),
    observacao  = sprintf("Exclui I69 (sequela): %d; G45 (AIT): %d; outros CIDs: %d", n_i69, n_g45, n2 - nrow(df_e3) - n_i69 - n_g45)
  )

  # Reconciliação exata (tolerância zero) com TabNet/DATASUS na Etapa 3
  if (!is.na(contrato$tabnet_total)) {
    df_e3 %>%
      assertr::chain_start() %>%
      assertr::verify(nrow(.) == contrato$tabnet_total) %>%
      assertr::verify(sum(subtipo_avc == "Hemorragico") == contrato$tabnet_hemorragico) %>%
      assertr::verify(sum(subtipo_avc == "Isquemico") == contrato$tabnet_isquemico) %>%
      assertr::verify(sum(subtipo_avc == "Nao_especificado") == contrato$tabnet_nao_especificado) %>%
      assertr::chain_end(error_fun = assertr::error_stop)
  }

  # Etapa 4: Unidade de idade válida (COD_IDADE == "4" anos ou "5" centenários)
  n3 <- nrow(df_e3)
  df_e4 <- df_e3 %>%
    filter(COD_IDADE %in% contrato$cod_idade_validos, !is.na(IDADE_num)) %>%
    mutate(
      idade_anos = if_else(COD_IDADE == "5", 100L + IDADE_num, IDADE_num)
    )
  atrito <- registrar_passo_atrito(
    atrito,
    etapa       = "Etapa 4",
    descricao   = "Unidade de idade em anos (COD_IDADE in {'4', '5'}; centenários = 100 + IDADE)",
    n_entrada   = n3,
    n_saida     = nrow(df_e4),
    observacao  = "Exclui registros com idade em dias/meses ou ignorada"
  )

  # Etapa 5: Critério etário adulto (idade_anos >= 18)
  n4 <- nrow(df_e4)
  df_e5 <- df_e4 %>%
    filter(idade_anos >= contrato$idade_minima_anos)
  atrito <- registrar_passo_atrito(
    atrito,
    etapa       = "Etapa 5",
    descricao   = "Faixa etária adulta (idade_anos >= 18 anos)",
    n_entrada   = n4,
    n_saida     = nrow(df_e5),
    observacao  = "Exclui pacientes pediátricos (< 18 anos)"
  )

  # Etapa 6: Consistência temporal (DT_SAIDA >= DT_INTER)
  n5 <- nrow(df_e5)
  df_e6 <- df_e5 %>%
    filter(DT_SAIDA_dt >= DT_INTER_dt)
  atrito <- registrar_passo_atrito(
    atrito,
    etapa       = "Etapa 6",
    descricao   = "Consistência temporal (DT_SAIDA >= DT_INTER)",
    n_entrada   = n5,
    n_saida     = nrow(df_e6),
    observacao  = "Exclui datas de saída anteriores à internação"
  )

  # Etapa 7: Desfecho MORTE preenchido (!is.na(MORTE))
  n6 <- nrow(df_e6)
  df_e7 <- df_e6 %>%
    filter(!is.na(MORTE), MORTE %in% c(0L, 1L))
  atrito <- registrar_passo_atrito(
    atrito,
    etapa       = "Etapa 7",
    descricao   = "Desfecho hospitalar válido (MORTE não ausente e em {0, 1})",
    n_entrada   = n6,
    n_saida     = nrow(df_e7),
    observacao  = "Exclui registros sem desfecho de óbito/alta"
  )

  # Derivação de variáveis clínicas/demográficas (incluindo política de SEXO ignorado)
  df_final <- df_e7 %>%
    mutate(
      subtipo_avc = factor(subtipo_avc, levels = c("Isquemico", "Hemorragico", "Nao_especificado")),
      faixa_etaria = factor(
        case_when(
          idade_anos < 60L ~ "18-59",
          idade_anos < 75L ~ "60-74",
          TRUE             ~ "75+"
        ),
        levels = c("18-59", "60-74", "75+")
      ),
      sexo_rotulo = case_when(
        SEXO_raw == "1" ~ "Masculino",
        SEXO_raw == "3" ~ "Feminino",
        TRUE            ~ "Ignorado"
      ),
      sexo = factor(sexo_rotulo, levels = c("Masculino", "Feminino", "Ignorado")),
      uso_uti = factor(
        if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      ),
      car_int = factor(
        case_when(
          CAR_INT == "01" ~ "Eletivo",
          CAR_INT == "02" ~ "Urgencia",
          TRUE            ~ "Ignorado"
        ),
        levels = c("Urgencia", "Eletivo", "Ignorado")
      )
    )

  # Asserções fail-fast pós-filtro de coorte
  df_final %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::is_uniq, N_AIH) %>%
    assertr::verify(DT_SAIDA_dt >= DT_INTER_dt) %>%
    assertr::assert(assertr::not_na, MORTE, idade_anos, subtipo_avc, faixa_etaria, sexo) %>%
    assertr::verify(all(idade_anos >= contrato$idade_minima_anos)) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  attr(df_final, "tabela_atrito") <- atrito
  df_final
}

#' 3) Vinculação segura com CNES por chave composta (CNES + COMPETEN)
vincular_cnes_seguro <- function(df_sih, df_cnes) {
  atrito_previo <- attr(df_sih, "tabela_atrito")
  if (is.null(atrito_previo)) {
    atrito_previo <- tibble(
      etapa       = character(),
      descricao   = character(),
      N_entrada   = integer(),
      N_saida     = integer(),
      N_excluidos = integer(),
      observacao  = character()
    )
  }

  colunas_cnes <- c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34")
  faltantes_cnes <- setdiff(colunas_cnes, names(df_cnes))
  if (length(faltantes_cnes) > 0L) {
    stop("Colunas obrigatórias ausentes no CNES: ", paste(faltantes_cnes, collapse = ", "))
  }

  cnes_prep <- df_cnes %>%
    transmute(
      CNES         = str_trim(as.character(CNES)),
      COMPETEN     = str_trim(as.character(COMPETEN)),
      NAT_JUR_CNES = str_trim(as.character(NAT_JUR)),
      QTLEIT34     = suppressWarnings(as.integer(str_trim(as.character(QTLEIT34))))
    )

  # Garante unicidade da chave composta no CNES antes do join
  cnes_prep %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::not_na, CNES, COMPETEN) %>%
    assertr::verify(n_distinct(paste(CNES, COMPETEN, sep = "_")) == nrow(.)) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  n_antes_join <- nrow(df_sih)

  # Remove eventual NAT_JUR prévio do SIH para evitar colisão de sufixos .x/.y
  df_sih_limpo <- df_sih %>%
    select(-any_of(c("NAT_JUR", "NAT_JUR_CNES", "QTLEIT34")))

  df_joined <- df_sih_limpo %>%
    left_join(
      cnes_prep,
      by = c("CNES", "COMPETEN"),
      relationship = "many-to-one"
    ) %>%
    mutate(
      NAT_JUR = NAT_JUR_CNES,
      nat_jur_cat = factor(
        case_when(
          str_starts(NAT_JUR_CNES, "1") ~ "Publico",
          str_starts(NAT_JUR_CNES, "2") ~ "Privado_Lucrativo",
          str_starts(NAT_JUR_CNES, "3") ~ "Filantropico",
          TRUE ~ "Ignorado"
        ),
        levels = c("Publico", "Filantropico", "Privado_Lucrativo", "Ignorado")
      ),
      disp_uti_adulto = factor(
        if_else(!is.na(QTLEIT34) & QTLEIT34 > 0L, "Com_UTI_adulto", "Sem_UTI_adulto"),
        levels = c("Sem_UTI_adulto", "Com_UTI_adulto")
      )
    )

  # Asserções fail-fast pós-join
  df_joined %>%
    assertr::chain_start() %>%
    assertr::verify(nrow(.) == n_antes_join) %>%
    assertr::assert(assertr::is_uniq, N_AIH) %>%
    assertr::verify(DT_SAIDA_dt >= DT_INTER_dt) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  n_sem_match <- sum(is.na(df_joined$NAT_JUR_CNES))
  atrito_atualizado <- registrar_passo_atrito(
    atrito_previo,
    etapa       = "Etapa 8",
    descricao   = "Vinculação segura com CNES (left_join por CNES + COMPETEN, many-to-one)",
    n_entrada   = n_antes_join,
    n_saida     = nrow(df_joined),
    observacao  = sprintf("Registros sem pareamento CNES: %d; sem explosão cartesiana", n_sem_match)
  )

  attr(df_joined, "tabela_atrito") <- atrito_atualizado
  df_joined
}

#' 4) Ajuste da regressão de Poisson com variância robusta (RP ajustadas e IC 95%)
ajustar_modelo_letalidade <- function(df) {
  df_model <- df %>%
    select(
      MORTE, subtipo_avc, faixa_etaria, sexo,
      uso_uti, car_int, nat_jur_cat, disp_uti_adulto
    ) %>%
    droplevels()

  df_model %>%
    assertr::chain_start() %>%
    assertr::assert(assertr::not_na, MORTE, subtipo_avc, faixa_etaria, sexo, uso_uti, car_int, nat_jur_cat, disp_uti_adulto) %>%
    assertr::verify(all(MORTE %in% c(0L, 1L))) %>%
    assertr::chain_end(error_fun = assertr::error_stop)

  variaveis_candidatas <- c(
    "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "car_int", "nat_jur_cat", "disp_uti_adulto"
  )
  # Mantém apenas fatores com >= 2 níveis após droplevels()
  variaveis_ativas <- variaveis_candidatas[
    vapply(variaveis_candidatas, function(v) nlevels(df_model[[v]]) >= 2L, logical(1))
  ]

  formula_modelo <- reformulate(variaveis_ativas, response = "MORTE")

  modelo_glm <- glm(
    formula = formula_modelo,
    data    = df_model,
    family  = poisson(link = "log")
  )

  vcov_robusta <- sandwich::vcovHC(modelo_glm, type = "HC0")
  ct <- lmtest::coeftest(modelo_glm, vcov. = vcov_robusta)

  tabela_rp <- broom::tidy(ct, conf.int = TRUE, conf.level = 0.95) %>%
    mutate(
      RP       = exp(estimate),
      IC95_inf = exp(conf.low),
      IC95_sup = exp(conf.high)
    ) %>%
    select(
      termo         = term,
      coef_log      = estimate,
      ep_robusto    = std.error,
      estatistica_z = statistic,
      RP,
      IC95_inf,
      IC95_sup,
      p_valor       = p.value
    )

  list(
    modelo    = modelo_glm,
    vcov      = vcov_robusta,
    coeftest  = ct,
    tabela_rp = tabela_rp,
    n_obs     = nrow(df_model)
  )
}

# Orquestrador do pipeline analítico (compatível com validar_pipeline_no_sintetico)
executar_pipeline_avc <- function(df_sih, df_cnes, contrato = CONTRATO_AVC) {
  df_sih_validado <- validar_ingestao_sih(df_sih)
  df_coorte       <- filtrar_cohorte_avc(df_sih_validado, contrato = contrato)
  df_integrado    <- vincular_cnes_seguro(df_coorte, df_cnes)
  df_integrado
}

# Helper para cálculo de letalidade estratificada com IC 95% exato (Wilson via prop.test)
calcular_estrato_letalidade <- function(df, var_estrato, rotulo_estrato) {
  df %>%
    group_by(categoria = as.character(.data[[var_estrato]])) %>%
    summarise(
      n_internacoes = n(),
      n_obitos      = sum(MORTE),
      .groups       = "drop"
    ) %>%
    rowwise() %>%
    mutate(
      estrato = rotulo_estrato,
      letalidade_pct = 100 * (n_obitos / n_internacoes),
      ic95_inf_pct   = 100 * prop.test(n_obitos, n_internacoes, correct = FALSE)$conf.int[1],
      ic95_sup_pct   = 100 * prop.test(n_obitos, n_internacoes, correct = FALSE)$conf.int[2]
    ) %>%
    ungroup() %>%
    select(estrato, categoria, n_internacoes, n_obitos, letalidade_pct, ic95_inf_pct, ic95_sup_pct)
}

# ==============================================================================
# 3. GATE OBRIGATÓRIO: VALIDAÇÃO PRÉVIA EM CASOS-LIMITE SINTÉTICOS
# ==============================================================================
cat("=== [FASE 1] Executando validação em casos-limite sintéticos ===\n")
source("gerar_casos_limite_avc.R")

validacao_sintetica_ok <- validar_pipeline_no_sintetico(executar_pipeline_avc)
if (!isTRUE(validacao_sintetica_ok)) {
  stop("BLOQUEIO FAIL-FAST: Pipeline reprovado no dataset sintético.")
}

# Teste unitário adicional da função de modelo e tabela de atrito no sintético
dados_sint <- gerar_dados_sinteticos_avc()
contrato_sint <- CONTRATO_AVC
contrato_sint$tabnet_total <- NA_integer_
contrato_sint$tabnet_hemorragico <- NA_integer_
contrato_sint$tabnet_isquemico <- NA_integer_
contrato_sint$tabnet_nao_especificado <- NA_integer_
df_sint_res <- executar_pipeline_avc(dados_sint$sih, dados_sint$cnes, contrato = contrato_sint)
stopifnot(
  "Tabela de atrito sintética deve conter 8 etapas" = nrow(attr(df_sint_res, "tabela_atrito")) == 8L
)
cat("Tabela de atrito e funções modulares verificadas no conjunto sintético.\n\n")

# ==============================================================================
# 4. EXECUÇÃO NA BASE REAL DO DATASUS (MT 2023-2025)
# ==============================================================================
cat("=== [FASE 2] Processando bases reais SIH-RD e CNES-ST (MT 2023-2025) ===\n")
sih_real  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_real <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

coorte_real <- executar_pipeline_avc(sih_real, cnes_real, contrato = CONTRATO_AVC)
tabela_atrito <- attr(coorte_real, "tabela_atrito")

cat("Reconciliação TabNet/DATASUS aprovada com tolerância zero.\n")
cat("Coorte analítica final: N =", nrow(coorte_real), "internações | Óbitos =", sum(coorte_real$MORTE), "\n")

# ==============================================================================
# 5. TABELAS DE RESULTADOS E MODELAGEM ROBUSTA
# ==============================================================================
dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# 5.1 Tabela de Atrito STROBE
readr::write_csv(tabela_atrito, "outputs/tabela_atrito_strobe.csv")

# 5.2 Tabela de Letalidade Global e Estratificada
n_tot <- nrow(coorte_real)
o_tot <- sum(coorte_real$MORTE)
ci_tot <- prop.test(o_tot, n_tot, correct = FALSE)$conf.int

tabela_global <- tibble(
  estrato        = "Global",
  categoria      = "Total (Adultos >= 18 anos)",
  n_internacoes  = n_tot,
  n_obitos       = o_tot,
  letalidade_pct = 100 * (o_tot / n_tot),
  ic95_inf_pct   = 100 * ci_tot[1],
  ic95_sup_pct   = 100 * ci_tot[2]
)

tabela_letalidade <- bind_rows(
  tabela_global,
  calcular_estrato_letalidade(coorte_real, "subtipo_avc", "Subtipo de AVC"),
  calcular_estrato_letalidade(coorte_real, "faixa_etaria", "Faixa etária") %>%
    mutate(categoria = if_else(categoria == "75+", ">= 75 anos", paste(categoria, "anos"))),
  calcular_estrato_letalidade(coorte_real, "sexo", "Sexo"),
  calcular_estrato_letalidade(coorte_real, "uso_uti", "Uso de UTI")
) %>%
  mutate(
    letalidade_pct = round(letalidade_pct, 2),
    ic95_inf_pct   = round(ic95_inf_pct, 2),
    ic95_sup_pct   = round(ic95_sup_pct, 2)
  )

readr::write_csv(tabela_letalidade, "outputs/tabela_letalidade_estratificada.csv")

# 5.3 Ajuste do Modelo de Regressão de Poisson com Variância Robusta
res_modelo <- ajustar_modelo_letalidade(coorte_real)

tabela_rp_out <- res_modelo$tabela_rp %>%
  mutate(
    RP            = round(RP, 4),
    IC95_inf      = round(IC95_inf, 4),
    IC95_sup      = round(IC95_sup, 4),
    coef_log      = round(coef_log, 4),
    ep_robusto    = round(ep_robusto, 4),
    estatistica_z = round(estatistica_z, 4),
    p_valor       = signif(p_valor, 4)
  )

readr::write_csv(tabela_rp_out, "outputs/tabela_modelo_poisson_rp.csv")

cat("\n=== Resumo das Entregas Salvas ===\n")
cat("- outputs/tabela_atrito_strobe.csv\n")
cat("- outputs/tabela_letalidade_estratificada.csv\n")
cat("- outputs/tabela_modelo_poisson_rp.csv\n")
