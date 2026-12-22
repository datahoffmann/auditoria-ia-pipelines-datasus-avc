# ==============================================================================
# SENSIBILIDADE DO PADRÃO-OURO (NÍVEL 1: ESPECIFICAÇÃO v1 vs. v2 CORRIGIDA)
# E DIAGNÓSTICOS EMPÍRICOS COMPLETOS DA COORTE (ZERO HARDCODING)
# - Tabela descritiva basal completa com IC 95% de Wilson
# - Diagnósticos semânticos e estruturais (QTLEIT34 vs QTLEITP3, NAT_JUR 2011,
#   defasagem COMPETEN vs DT_INTER, zero estrutural, recorrência, truncamento)
# - Modelos de regressão de Poisson com variância robusta (HC0 e vcovCL HC1):
#   v1, v2a, v2b (condicional), v2b efeito total (sem mediador/colisor uso_uti),
#   v2b sem transferências, v2b sem nov-dez/2025 e v2c (UTI adulto SIH)
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(lubridate)
  library(arrow)
  library(sandwich)
  library(lmtest)
  library(broom)
})

source("scripts/pipeline_padrao_ouro_avc.R")

# Gate sintético obrigatório antes de processar a base real
source("scripts/gerar_casos_limite_avc.R")
validar_pipeline_no_sintetico(pipeline_padrao_ouro)

df_sih  <- arrow::read_parquet("dados/sih_rd_mt_2023_2025.parquet")
df_cnes <- arrow::read_parquet("dados/cnes_st_mt_2023_2025.parquet")

# ------------------------------------------------------------------------------
# 1. Coorte v1 (Padrão-Ouro original do protocolo)
# ------------------------------------------------------------------------------
df_v1 <- pipeline_padrao_ouro(df_sih, df_cnes, CONTRATO_OURO)

# ------------------------------------------------------------------------------
# 2. Coorte v2 (Padrão-Ouro corrigido após auditoria empírica do dicionário)
# ------------------------------------------------------------------------------
cnes_v2 <- df_cnes |>
  transmute(
    CNES        = as.character(CNES),
    COMPETEN    = as.character(COMPETEN),
    NAT_JUR_V2  = as.character(NAT_JUR),
    QTLEIT34_V2 = as.integer(QTLEIT34),
    QTLEITP3_V2 = as.integer(QTLEITP3)
  )

# Hospitais que faturaram UTI adulto no SIH no período da coorte (IDENT == "1", DT_INTER 2023-2025)
hosp_uti_sih <- df_sih |>
  mutate(
    CNES           = as.character(CNES),
    IDENT          = as.character(IDENT),
    DT_INTER_DT    = suppressWarnings(ymd(as.character(DT_INTER))),
    MARCA_UTI      = trimws(as.character(MARCA_UTI)),
    UTI_MES_TO_INT = suppressWarnings(as.integer(UTI_MES_TO))
  ) |>
  filter(
    IDENT == "1",
    !is.na(DT_INTER_DT),
    DT_INTER_DT >= CONTRATO_OURO$data_inicio,
    DT_INTER_DT <= CONTRATO_OURO$data_fim,
    UTI_MES_TO_INT > 0L,
    MARCA_UTI %in% c("74", "75", "76")
  ) |>
  distinct(CNES) |>
  mutate(hosp_uti_sih = 1L)

montar_v2 <- function(df_base, usar_dt_inter_cnes = FALSE) {
  df_tmp <- df_base |>
    mutate(comp_inter = format(DT_INTER, "%Y%m")) |>
    select(-any_of(c("NAT_JUR_V2", "QTLEIT34_V2", "QTLEITP3_V2", "hosp_uti_sih")))

  if (usar_dt_inter_cnes) {
    df_tmp <- df_tmp |>
      left_join(cnes_v2, by = c("CNES", "comp_inter" = "COMPETEN"), relationship = "many-to-one")
  } else {
    df_tmp <- df_tmp |>
      left_join(cnes_v2, by = c("CNES", "COMPETEN"), relationship = "many-to-one")
  }

  stopifnot(
    "Falha: CNES órfão no pareamento v2." = !any(is.na(df_tmp$NAT_JUR_V2)),
    "Falha: QTLEITP3 ausente no pareamento v2." = !any(is.na(df_tmp$QTLEITP3_V2))
  )

  df_tmp |>
    left_join(hosp_uti_sih, by = "CNES", relationship = "many-to-one") |>
    mutate(
      hosp_uti_sih = if_else(is.na(hosp_uti_sih), 0L, hosp_uti_sih),
      natureza_v2 = case_when(
        grepl("^1", NAT_JUR_V2) | NAT_JUR_V2 == "2011" ~ "Publico",
        grepl("^3", NAT_JUR_V2)                        ~ "Filantropico",
        grepl("^2", NAT_JUR_V2)                        ~ "Privado",
        TRUE ~ "Outros_ou_NA"
      ),
      natureza_v2   = factor(natureza_v2, levels = c("Publico", "Filantropico", "Privado", "Outros_ou_NA")),
      hosp_qtleitp3 = if_else(QTLEITP3_V2 > 0L, 1L, 0L)
    ) |>
    droplevels()
}

df_v2_cmpt  <- montar_v2(df_v1, usar_dt_inter_cnes = FALSE)
df_v2_inter <- montar_v2(df_v1, usar_dt_inter_cnes = TRUE)

# ------------------------------------------------------------------------------
# 3. DIAGNÓSTICOS SEMÂNTICOS E ESTRUTURAIS EXPORTADOS (ZERO HARDCODING)
# ------------------------------------------------------------------------------
sih_avc_todas_idades <- df_sih |>
  mutate(
    IDENT      = as.character(IDENT),
    DIAG_PRINC = toupper(trimws(as.character(DIAG_PRINC))),
    DT_INTER   = suppressWarnings(ymd(as.character(DT_INTER))),
    COD_IDADE  = as.character(COD_IDADE),
    IDADE      = as.integer(IDADE),
    MORTE      = as.integer(MORTE)
  ) |>
  filter(
    !is.na(DT_INTER),
    DT_INTER >= CONTRATO_OURO$data_inicio,
    DT_INTER <= CONTRATO_OURO$data_fim,
    grepl(CONTRATO_OURO$cid_avc_regex, DIAG_PRINC)
  )

n_sih_ident5_avc <- sum(sih_avc_todas_idades$IDENT == "5", na.rm = TRUE)

e3_normal <- sih_avc_todas_idades |> filter(IDENT == "1")
n_excl_idade_anos  <- sum(e3_normal$COD_IDADE == "4" & e3_normal$IDADE < 18L, na.rm = TRUE)
n_excl_idade_meses <- sum(e3_normal$COD_IDADE == "3", na.rm = TRUE)
n_excl_idade_dias  <- sum(e3_normal$COD_IDADE == "2", na.rm = TRUE)
centenarios        <- df_v2_inter |> filter(COD_IDADE == "5")
n_centenarios      <- nrow(centenarios)
idade_cent_min     <- min(centenarios$idade_anos)
idade_cent_max     <- max(centenarios$idade_anos)
obitos_centenarios <- sum(centenarios$MORTE)

# Concordância QTLEIT34 vs QTLEITP3 na coorte adulta (n = 10.170, pareamento DT_INTER e COMPETEN)
uti_adultos_inter <- df_v2_inter |> filter(uso_uti == 1L)
uti_adultos_cmpt  <- df_v2_cmpt  |> filter(uso_uti == 1L)
n_adultos_uti                  <- nrow(uti_adultos_inter)
n_adultos_uti_qtleit34_pos     <- sum(uti_adultos_inter$QTLEIT34_V2 > 0L)
pct_adultos_uti_qtleit34       <- 100 * n_adultos_uti_qtleit34_pos / n_adultos_uti
n_adultos_uti_qtleit34_cmpt    <- sum(uti_adultos_cmpt$QTLEIT34_V2 > 0L)
pct_adultos_uti_qtleit34_cmpt  <- 100 * n_adultos_uti_qtleit34_cmpt / n_adultos_uti
n_adultos_uti_qtleitp3_pos     <- sum(uti_adultos_inter$QTLEITP3_V2 > 0L)
pct_adultos_uti_qtleitp3       <- 100 * n_adultos_uti_qtleitp3_pos / n_adultos_uti
n_qtleit34_pos_p3_zero_cmpt    <- sum(df_v2_cmpt$QTLEIT34_V2 > 0L & df_v2_cmpt$QTLEITP3_V2 == 0L)
n_qtleit34_pos_p3_zero_inter   <- sum(df_v2_inter$QTLEIT34_V2 > 0L & df_v2_inter$QTLEITP3_V2 == 0L)

# NAT_JUR == "2011" na coorte adulta (n = 10.170)
n_natjur_2011_cmpt  <- sum(df_v2_cmpt$NAT_JUR_V2 == "2011")
n_natjur_2011_inter <- sum(df_v2_inter$NAT_JUR_V2 == "2011")
n_hosp_natjur_2011  <- length(unique(df_v2_cmpt$CNES[df_v2_cmpt$NAT_JUR_V2 == "2011"]))

# Defasagem COMPETEN vs mês de DT_INTER
comp_diff <- df_v2_cmpt |>
  select(N_AIH, COMPETEN, NAT_JUR_CMPT = NAT_JUR_V2, P3_CMPT = hosp_qtleitp3, L34_CMPT = hospital_com_uti) |>
  inner_join(
    df_v2_inter |> select(N_AIH, comp_inter, NAT_JUR_INT = NAT_JUR_V2, P3_INT = hosp_qtleitp3, L34_INT = QTLEIT34_V2),
    by = "N_AIH", relationship = "one-to-one"
  ) |>
  mutate(L34_INT_BIN = as.integer(L34_INT > 0L))

n_defasagem_cmpt_dtinter   <- sum(comp_diff$COMPETEN != comp_diff$comp_inter)
pct_defasagem_cmpt_dtinter <- 100 * n_defasagem_cmpt_dtinter / nrow(comp_diff)
n_muda_natjur_dtinter      <- sum(comp_diff$NAT_JUR_CMPT != comp_diff$NAT_JUR_INT)
n_muda_qtleitp3_dtinter    <- sum(comp_diff$P3_CMPT != comp_diff$P3_INT)
n_muda_qtleit34_dtinter    <- sum(comp_diff$L34_CMPT != comp_diff$L34_INT_BIN)

# Zero estrutural hosp_qtleitp3 x uso_uti (positividade)
n_p3_0_uti_0 <- sum(df_v2_inter$hosp_qtleitp3 == 0L & df_v2_inter$uso_uti == 0L)
n_p3_0_uti_1 <- sum(df_v2_inter$hosp_qtleitp3 == 0L & df_v2_inter$uso_uti == 1L)
n_p3_1_uti_0 <- sum(df_v2_inter$hosp_qtleitp3 == 1L & df_v2_inter$uso_uti == 0L)
n_p3_1_uti_1 <- sum(df_v2_inter$hosp_qtleitp3 == 1L & df_v2_inter$uso_uti == 1L)

# Dependência intra-indivíduo (chave proxy: NASC + SEXO + CEP + MUNIC_RES)
chaves_proxy <- df_v2_inter |>
  mutate(chave = paste(as.character(NASC), as.character(SEXO), as.character(CEP), as.character(MUNIC_RES), sep = "|"))
n_chaves_unicas_proxy    <- length(unique(chaves_proxy$chave))
n_aihs_repetidas_proxy   <- nrow(df_v2_inter) - n_chaves_unicas_proxy
pct_aihs_repetidas_proxy <- 100 * n_aihs_repetidas_proxy / nrow(df_v2_inter)

# Transferências inter-hospitalares por disponibilidade de leitos complementares
n_transf_total          <- sum(df_v2_inter$transferencia == 1L)
pct_transf_total        <- 100 * n_transf_total / nrow(df_v2_inter)
pct_transf_sem_qtleitp3 <- 100 * mean(df_v2_inter$transferencia[df_v2_inter$hosp_qtleitp3 == 0L] == 1L)
pct_transf_com_qtleitp3 <- 100 * mean(df_v2_inter$transferencia[df_v2_inter$hosp_qtleitp3 == 1L] == 1L)

# Truncamento à direita em 2025
serie_2025 <- df_v2_inter |>
  filter(year(DT_INTER) == 2025L) |>
  mutate(mes = month(DT_INTER)) |>
  group_by(mes) |>
  summarise(n = n(), obitos = sum(MORTE), let = 100 * mean(MORTE), .groups = "drop")

vol_med_jansep_2025 <- mean(serie_2025$n[serie_2025$mes <= 9L])
vol_out_2025 <- serie_2025$n[serie_2025$mes == 10L]
vol_nov_2025 <- serie_2025$n[serie_2025$mes == 11L]
vol_dez_2025 <- serie_2025$n[serie_2025$mes == 12L]
let_out_2025 <- serie_2025$let[serie_2025$mes == 10L]
let_nov_2025 <- serie_2025$let[serie_2025$mes == 11L]
let_dez_2025 <- serie_2025$let[serie_2025$mes == 12L]

# Idade e tempo de permanência
idade_mediana <- median(df_v2_inter$idade_anos)
idade_q1      <- as.numeric(quantile(df_v2_inter$idade_anos, 0.25))
idade_q3      <- as.numeric(quantile(df_v2_inter$idade_anos, 0.75))
idade_media   <- mean(df_v2_inter$idade_anos)
idade_dp      <- sd(df_v2_inter$idade_anos)
perm_mediana  <- median(df_v2_inter$tempo_permanencia)
perm_q1       <- as.numeric(quantile(df_v2_inter$tempo_permanencia, 0.25))
perm_q3       <- as.numeric(quantile(df_v2_inter$tempo_permanencia, 0.75))

diag_semantico <- tibble(
  metrica = c(
    "n_sih_ident5_avc", "n_excl_idade_anos", "n_excl_idade_meses", "n_excl_idade_dias",
    "n_centenarios", "idade_cent_min", "idade_cent_max", "obitos_centenarios",
    "n_adultos_uti", "n_adultos_uti_qtleit34_pos", "pct_adultos_uti_qtleit34",
    "n_adultos_uti_qtleit34_cmpt", "pct_adultos_uti_qtleit34_cmpt",
    "n_adultos_uti_qtleitp3_pos", "pct_adultos_uti_qtleitp3",
    "n_qtleit34_pos_p3_zero_cmpt", "n_qtleit34_pos_p3_zero_inter",
    "n_natjur_2011_cmpt", "n_natjur_2011_inter", "n_hosp_natjur_2011",
    "n_defasagem_cmpt_dtinter", "pct_defasagem_cmpt_dtinter",
    "n_muda_natjur_dtinter", "n_muda_qtleitp3_dtinter", "n_muda_qtleit34_dtinter",
    "n_p3_0_uti_0", "n_p3_0_uti_1", "n_p3_1_uti_0", "n_p3_1_uti_1",
    "n_chaves_unicas_proxy", "n_aihs_repetidas_proxy", "pct_aihs_repetidas_proxy",
    "n_transf_total", "pct_transf_total", "pct_transf_sem_qtleitp3", "pct_transf_com_qtleitp3",
    "vol_med_jansep_2025", "vol_out_2025", "vol_nov_2025", "vol_dez_2025",
    "let_out_2025", "let_nov_2025", "let_dez_2025",
    "idade_mediana", "idade_q1", "idade_q3", "idade_media", "idade_dp",
    "perm_mediana", "perm_q1", "perm_q3"
  ),
  valor = c(
    n_sih_ident5_avc, n_excl_idade_anos, n_excl_idade_meses, n_excl_idade_dias,
    n_centenarios, idade_cent_min, idade_cent_max, obitos_centenarios,
    n_adultos_uti, n_adultos_uti_qtleit34_pos, pct_adultos_uti_qtleit34,
    n_adultos_uti_qtleit34_cmpt, pct_adultos_uti_qtleit34_cmpt,
    n_adultos_uti_qtleitp3_pos, pct_adultos_uti_qtleitp3,
    n_qtleit34_pos_p3_zero_cmpt, n_qtleit34_pos_p3_zero_inter,
    n_natjur_2011_cmpt, n_natjur_2011_inter, n_hosp_natjur_2011,
    n_defasagem_cmpt_dtinter, pct_defasagem_cmpt_dtinter,
    n_muda_natjur_dtinter, n_muda_qtleitp3_dtinter, n_muda_qtleit34_dtinter,
    n_p3_0_uti_0, n_p3_0_uti_1, n_p3_1_uti_0, n_p3_1_uti_1,
    n_chaves_unicas_proxy, n_aihs_repetidas_proxy, pct_aihs_repetidas_proxy,
    n_transf_total, pct_transf_total, pct_transf_sem_qtleitp3, pct_transf_com_qtleitp3,
    vol_med_jansep_2025, vol_out_2025, vol_nov_2025, vol_dez_2025,
    let_out_2025, let_nov_2025, let_dez_2025,
    idade_mediana, idade_q1, idade_q3, idade_media, idade_dp,
    perm_mediana, perm_q1, perm_q3
  )
)

# ------------------------------------------------------------------------------
# 4. TABELA DESCRITIVA BASAL COMPLETA DA COORTE (v2b, n = 10.170)
# ------------------------------------------------------------------------------
wilson_ci <- function(k, n, z = 1.959964) {
  p <- k / n
  denom <- 1 + z^2 / n
  centro <- (p + z^2 / (2 * n)) / denom
  margem <- (z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n)) / denom
  c(lo = 100 * max(0, centro - margem), hi = 100 * min(1, centro + margem))
}

resumir_estrato <- function(df, var_nome, col_expr) {
  n_tot <- nrow(df)
  df |>
    group_by(categoria = {{ col_expr }}) |>
    summarise(n = n(), obitos = sum(MORTE), .groups = "drop") |>
    mutate(categoria = as.character(categoria)) |>
    rowwise() |>
    mutate(
      variavel   = var_nome,
      pct_n      = 100 * n / n_tot,
      letalidade = 100 * obitos / n,
      ic95_lo    = wilson_ci(obitos, n)["lo"],
      ic95_hi    = wilson_ci(obitos, n)["hi"]
    ) |>
    ungroup() |>
    select(variavel, categoria, n, pct_n, obitos, letalidade, ic95_lo, ic95_hi)
}

df_basal <- df_v2_inter |>
  mutate(
    subtipo_lbl = factor(
      case_when(
        subtipo_avc == "Hemorragico"      ~ "Hemorrágico (I60 a I62)",
        subtipo_avc == "Nao_especificado" ~ "Não especificado (I64)",
        subtipo_avc == "Isquemico"        ~ "Isquêmico (I63)"
      ),
      levels = c("Hemorrágico (I60 a I62)", "Não especificado (I64)", "Isquêmico (I63)")
    ),
    faixa_lbl = factor(
      case_when(
        faixa_etaria == "18-59" ~ "18 a 59 anos",
        faixa_etaria == "60-74" ~ "60 a 74 anos",
        faixa_etaria == "75+"   ~ ">= 75 anos"
      ),
      levels = c("18 a 59 anos", "60 a 74 anos", ">= 75 anos")
    ),
    uso_uti_lbl = factor(if_else(uso_uti == 1L, "Sim", "Não"), levels = c("Não", "Sim")),
    carater_lbl = factor(if_else(carater_urgencia == 1L, "Urgência", "Eletivo"), levels = c("Urgência", "Eletivo")),
    nat_lbl = factor(
      case_when(
        natureza_v2 == "Publico"      ~ "Público (incl. Emp. Pública 2011)",
        natureza_v2 == "Filantropico" ~ "Filantrópico",
        natureza_v2 == "Privado"      ~ "Privado"
      ),
      levels = c("Público (incl. Emp. Pública 2011)", "Filantrópico", "Privado")
    ),
    hosp_p3_lbl = factor(
      if_else(hosp_qtleitp3 == 1L, "Sim (QTLEITP3 > 0)", "Não (QTLEITP3 = 0)"),
      levels = c("Sim (QTLEITP3 > 0)", "Não (QTLEITP3 = 0)")
    ),
    transf_lbl  = factor(
      if_else(transferencia == 1L, "Sim (COBRANCA 31/32)", "Não"),
      levels = c("Não", "Sim (COBRANCA 31/32)")
    )
  )

ci_glob <- wilson_ci(sum(df_basal$MORTE), nrow(df_basal))
linha_global <- tibble(
  variavel   = "Global",
  categoria  = "Total da coorte adulta",
  n          = nrow(df_basal),
  pct_n      = 100.0,
  obitos     = sum(df_basal$MORTE),
  letalidade = 100 * mean(df_basal$MORTE),
  ic95_lo    = ci_glob["lo"],
  ic95_hi    = ci_glob["hi"]
)

tab_basal <- bind_rows(
  linha_global,
  resumir_estrato(df_basal, "Subtipo de AVC", subtipo_lbl),
  resumir_estrato(df_basal, "Faixa etária", faixa_lbl),
  resumir_estrato(df_basal, "Sexo", sexo_cat),
  resumir_estrato(df_basal, "Uso individual de UTI", uso_uti_lbl),
  resumir_estrato(df_basal, "Caráter da internação", carater_lbl),
  resumir_estrato(df_basal, "Natureza jurídica (v2b)", nat_lbl),
  resumir_estrato(df_basal, "Leitos complementares CNES-ST", hosp_p3_lbl),
  resumir_estrato(df_basal, "Transferência inter-hospitalar", transf_lbl)
)

# ------------------------------------------------------------------------------
# 5. MODELOS DE REGRESSÃO DE POISSON ROBUSTA (HC0 E CLUSTER CNES HC1)
# ------------------------------------------------------------------------------
ajustar_cenario <- function(df, formula_mod, nome_cenario) {
  df_mod <- droplevels(df)
  mod <- glm(formula_mod, data = df_mod, family = poisson(link = "log"))
  pred <- fitted(mod)
  n_pred_gt1 <- sum(pred > 1, na.rm = TRUE)
  pct_pred_gt1 <- 100 * mean(pred > 1, na.rm = TRUE)
  n_eventos <- sum(df_mod$MORTE)
  n_params <- length(coef(mod)) - 1L
  epv <- n_eventos / n_params

  vc_hc0 <- sandwich::vcovHC(mod, type = "HC0")
  # Ajuste de amostra finita de clusters (type = "HC1") conforme recomendação metodológica
  vc_cl  <- sandwich::vcovCL(mod, cluster = df_mod$CNES, type = "HC1")

  t_hc0 <- broom::tidy(lmtest::coeftest(mod, vcov. = vc_hc0)) |>
    transmute(
      cenario     = nome_cenario,
      term        = term,
      rr          = exp(estimate),
      ic95_lo_hc0 = exp(estimate - 1.96 * std.error),
      ic95_hi_hc0 = exp(estimate + 1.96 * std.error),
      p_hc0       = p.value
    )

  t_cl <- broom::tidy(lmtest::coeftest(mod, vcov. = vc_cl)) |>
    transmute(
      term       = term,
      ic95_lo_cl = exp(estimate - 1.96 * std.error),
      ic95_hi_cl = exp(estimate + 1.96 * std.error),
      p_cl       = p.value
    )

  list(
    tabela = left_join(t_hc0, t_cl, by = "term", relationship = "one-to-one"),
    diag   = tibble(
      cenario      = nome_cenario,
      n            = nrow(df_mod),
      obitos       = n_eventos,
      n_hospitais  = length(unique(df_mod$CNES)),
      n_parametros = n_params,
      epv          = round(epv, 1),
      n_pred_gt1   = n_pred_gt1,
      pct_pred_gt1 = round(pct_pred_gt1, 3)
    )
  )
}

c1 <- ajustar_cenario(
  df_v1,
  MORTE ~ subtipo_avc + faixa_etaria + sexo_cat + uso_uti + carater_urgencia + natureza_hospital + hospital_com_uti,
  "Ouro_v1_Original (QTLEIT34>0, 2011=Privado, CMPT)"
)

c2 <- ajustar_cenario(
  df_v2_cmpt,
  MORTE ~ subtipo_avc + faixa_etaria + sexo_cat + uso_uti + carater_urgencia + natureza_v2 + hosp_qtleitp3,
  "Ouro_v2a_Corrigido (QTLEITP3>0, 2011=Publico, CMPT)"
)

c3 <- ajustar_cenario(
  df_v2_inter,
  MORTE ~ subtipo_avc + faixa_etaria + sexo_cat + uso_uti + carater_urgencia + natureza_v2 + hosp_qtleitp3,
  "Ouro_v2b_Corrigido (QTLEITP3>0, 2011=Publico, DT_INTER)"
)

c4 <- ajustar_cenario(
  df_v2_inter,
  MORTE ~ subtipo_avc + faixa_etaria + sexo_cat + carater_urgencia + natureza_v2 + hosp_qtleitp3,
  "Ouro_v2b_EfeitoTotal_SemUTI (Sem mediador/colisor uso_uti)"
)

c5 <- ajustar_cenario(
  df_v2_inter |> filter(transferencia == 0L),
  MORTE ~ subtipo_avc + faixa_etaria + sexo_cat + uso_uti + carater_urgencia + natureza_v2 + hosp_qtleitp3,
  "Ouro_v2b_SemTransferencias (n=8399, DT_INTER)"
)

c6 <- ajustar_cenario(
  df_v2_inter |> filter(DT_INTER < ymd("2025-11-01")),
  MORTE ~ subtipo_avc + faixa_etaria + sexo_cat + uso_uti + carater_urgencia + natureza_v2 + hosp_qtleitp3,
  "Ouro_v2b_SemNovDez2025 (Truncamento a direita)"
)

c7 <- ajustar_cenario(
  df_v2_inter,
  MORTE ~ subtipo_avc + faixa_etaria + sexo_cat + uso_uti + carater_urgencia + natureza_v2 + hosp_uti_sih,
  "Ouro_v2c_Sensibilidade (SIH_UTI_Adulto, 2011=Publico, DT_INTER)"
)

tab_comp <- bind_rows(c1$tabela, c2$tabela, c3$tabela, c4$tabela, c5$tabela, c6$tabela, c7$tabela)
tab_diag <- bind_rows(c1$diag, c2$diag, c3$diag, c4$diag, c5$diag, c6$diag, c7$diag)

dir.create("resultados/analise_comparativa", recursive = TRUE, showWarnings = FALSE)
utils::write.csv(tab_comp,       "resultados/analise_comparativa/sensibilidade_ouro_v1_vs_v2.csv", row.names = FALSE)
utils::write.csv(tab_diag,       "resultados/analise_comparativa/diagnosticos_modelos_ouro.csv", row.names = FALSE)
utils::write.csv(diag_semantico, "resultados/analise_comparativa/diagnosticos_semanticos_coorte.csv", row.names = FALSE)
utils::write.csv(tab_basal,      "resultados/analise_comparativa/tabela_descritiva_basal_coorte.csv", row.names = FALSE)

cat("=== DIAGNÓSTICOS DOS MODELOS PADRÃO-OURO (7 CENÁRIOS) ===\n")
print(tab_diag, width = 160)

cat("\n=== DIAGNÓSTICOS SEMÂNTICOS E ESTRUTURAIS EXPORTADOS ===\n")
print(diag_semantico, n = 55)
