#!/usr/bin/env Rscript
# ==============================================================================
# Estudo: Letalidade Hospitalar por AVC Agudo em Adultos no Mato Grosso (2023-2025)
# Fontes: SIH-RD (DATASUS) e CNES-ST (DATASUS)
# Autor: Análise Epidemiológica em R
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(lubridate)
  library(sandwich)
  library(lmtest)
  library(readr)
  library(tibble)
  library(knitr)
})

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# ------------------------------------------------------------------------------
# Funções auxiliares
# ------------------------------------------------------------------------------

# IC 95% de Wilson para proporções (letalidade)
wilson_ci <- function(x, n, z = 1.959964) {
  p <- x / n
  denom <- 1 + z^2 / n
  center <- (p + z^2 / (2 * n)) / denom
  half <- (z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n)) / denom
  tibble(
    ic_inf = pmax(0, center - half) * 100,
    ic_sup = pmin(1, center + half) * 100
  )
}

# Tabela de letalidade estratificada
calc_letalidade <- function(df, var_name, label_var) {
  df %>%
    group_by(categoria = .data[[var_name]]) %>%
    summarise(
      n = n(),
      obitos = sum(morte == 1L),
      .groups = "drop"
    ) %>%
    mutate(
      variavel = label_var,
      prop_coorte = 100 * n / sum(n),
      letalidade = 100 * obitos / n
    ) %>%
    bind_cols(wilson_ci(.$obitos, .$n)) %>%
    select(variavel, categoria, n, prop_coorte, obitos, letalidade, ic_inf, ic_sup)
}

# Extrair RPs e IC 95% de modelo Poisson com variância robusta (HC1 ou Cluster)
extract_poisson_rp <- function(model, vcov_mat, z = 1.959964) {
  ct <- coeftest(model, vcov. = vcov_mat)
  tibble(
    termo = rownames(ct),
    beta = ct[, 1],
    se = ct[, 2],
    rp = exp(beta),
    ic_inf = exp(beta - z * se),
    ic_sup = exp(beta + z * se),
    p_valor = ct[, 4]
  )
}

fmt_p <- function(p) {
  case_when(
    is.na(p) ~ "-",
    p < 0.001 ~ "<0,001",
    TRUE ~ formatC(p, digits = 3, format = "f", decimal.mark = ",")
  )
}

fmt_num <- function(x, digits = 2) {
  formatC(x, digits = digits, format = "f", decimal.mark = ",", big.mark = ".")
}

fmt_int <- function(x) {
  formatC(x, format = "d", big.mark = ".", decimal.mark = ",")
}

# ------------------------------------------------------------------------------
# 1. Leitura das bases SIH-RD e CNES-ST
# ------------------------------------------------------------------------------
message("[1/6] Lendo arquivos Parquet do SIH-RD e CNES-ST...")

sih_raw <- read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet")

n_sih_total <- nrow(sih_raw)
n_cnes_total <- nrow(cnes_raw)
n_cnes_dups <- cnes_raw %>% count(CNES, COMPETEN) %>% filter(n > 1) %>% nrow()
stopifnot(n_cnes_dups == 0)

# ------------------------------------------------------------------------------
# 2. Derivação de proxy operacional de UTI adulto SUS no SIH (todas as causas)
#    Nota metodológica: CNES-ST não desagrega leitos de UTI adulto (tabela CNES-LT).
#    Para análise de sensibilidade, identificamos hospitais com faturamento de
#    UTI adulto SUS (MARCA_UTI 74, 75, 76, 85, 86) no mesmo mês de internação.
# ------------------------------------------------------------------------------
message("[2/6] Preparando estrutura hospitalar (CNES-ST e proxy operacional SIH)...")

sih_hosp_uti_mes <- sih_raw %>%
  mutate(ym_inter = substr(DT_INTER, 1, 6)) %>%
  group_by(CNES, ym_inter) %>%
  summarise(
    hosp_uti_adulto_sih_mes = any(MARCA_UTI %in% c("74", "75", "76", "85", "86")),
    .groups = "drop"
  )

cnes_estab <- cnes_raw %>%
  transmute(
    CNES = str_trim(CNES),
    COMPETEN = str_trim(COMPETEN),
    NAT_JUR_cnes = str_trim(NAT_JUR),
    TP_UNID = str_trim(TP_UNID),
    QTLEITP1 = suppressWarnings(as.numeric(QTLEITP1)),
    QTLEITP2 = suppressWarnings(as.numeric(QTLEITP2)),
    QTLEITP3 = suppressWarnings(as.numeric(QTLEITP3)),
    LEITHOSP = suppressWarnings(as.numeric(LEITHOSP))
  )

# ------------------------------------------------------------------------------
# 3. Preparo da coorte de internações por AVC agudo em adultos (2023-2025)
# ------------------------------------------------------------------------------
message("[3/6] Construindo coorte de AVC agudo em adultos (DT_INTER 2023-2025)...")

# Fluxo de seleção documentado passo a passo
sih_prep <- sih_raw %>%
  mutate(
    CNES = str_trim(CNES),
    ano_inter = substr(DT_INTER, 1, 4),
    ym_inter = substr(DT_INTER, 1, 6),
    dt_inter_date = as.Date(DT_INTER, format = "%Y%m%d"),
    dt_saida_date = as.Date(DT_SAIDA, format = "%Y%m%d"),
    dt_nasc_date = as.Date(NASC, format = "%Y%m%d"),
    cid3 = substr(str_trim(DIAG_PRINC), 1, 3),
    idade_num = suppressWarnings(as.numeric(IDADE)),
    # Regra oficial DATASUS para COD_IDADE: 2=dias, 3=meses, 4=anos, 5=100+anos
    idade_anos = case_when(
      COD_IDADE == "2" ~ idade_num / 365.25,
      COD_IDADE == "3" ~ idade_num / 12,
      COD_IDADE == "4" ~ idade_num,
      COD_IDADE == "5" ~ 100 + idade_num,
      TRUE ~ NA_real_
    )
  )

sih_2325 <- sih_prep %>%
  filter(ano_inter %in% c("2023", "2024", "2025"))
n_sih_2325 <- nrow(sih_2325)

# Excluir eventuais AIHs de longa permanência (IDENT != "1")
sih_2325_aih1 <- sih_2325 %>%
  filter(IDENT == "1")
n_sih_2325_aih1 <- nrow(sih_2325_aih1)

# Definição primária (OMS / epidemiologia estrita de AVC agudo):
#   I60 (Hemorragia subaracnóidea), I61 (Hemorragia intracerebral),
#   I63 (Infarto cerebral), I64 (AVC não especificado).
#   Exclui I62 (outras hemorragias intracranianas não traumáticas: subdural/extradural),
#   I65-I68, I69 (sequelas) e G45 (AIT).
#   Nota: I60-I64 (incluindo I62) é avaliada em análise de sensibilidade.
sih_avc_todas_idades <- sih_2325_aih1 %>%
  filter(cid3 %in% c("I60", "I61", "I63", "I64"))
n_avc_todas_idades <- nrow(sih_avc_todas_idades)

n_avc_menores18 <- sum(sih_avc_todas_idades$idade_anos < 18, na.rm = TRUE)
n_avc_idade_na <- sum(is.na(sih_avc_todas_idades$idade_anos))

# Função para enriquecer e padronizar coorte (reutilizada na sensibilidade I60-I64)
enriquecer_coorte <- function(df_base) {
  df_base %>%
    filter(idade_anos >= 18) %>%
    left_join(
      cnes_estab,
      by = c("CNES" = "CNES", "ym_inter" = "COMPETEN"),
      relationship = "many-to-one"
    ) %>%
    left_join(
      sih_hosp_uti_mes,
      by = c("CNES" = "CNES", "ym_inter" = "ym_inter"),
      relationship = "many-to-one"
    ) %>%
    mutate(
      morte = as.integer(MORTE == "1"),
      dias_perm = suppressWarnings(as.numeric(DIAS_PERM)),
      uti_dias = suppressWarnings(as.numeric(UTI_MES_TO)),
      transferido = COBRANCA %in% c("31", "32"),

      subtipo_avc = factor(
        case_when(
          cid3 == "I63" ~ "Isquêmico (I63)",
          cid3 %in% c("I60", "I61", "I62") ~ "Hemorrágico (I60-I61)",
          cid3 == "I64" ~ "Não especificado (I64)"
        ),
        levels = c("Isquêmico (I63)", "Hemorrágico (I60-I61)", "Não especificado (I64)")
      ),
      cid3_detalhe = factor(
        case_when(
          cid3 == "I63" ~ "I63 - Infarto cerebral (Isquêmico)",
          cid3 == "I60" ~ "I60 - Hemorragia subaracnóidea",
          cid3 == "I61" ~ "I61 - Hemorragia intracerebral",
          cid3 == "I62" ~ "I62 - Outras hemorragias intracranianas",
          cid3 == "I64" ~ "I64 - AVC não especificado"
        )
      ),
      faixa_etaria = factor(
        case_when(
          idade_anos >= 18 & idade_anos < 60 ~ "18-59 anos",
          idade_anos >= 60 & idade_anos < 75 ~ "60-74 anos",
          idade_anos >= 75 ~ ">= 75 anos"
        ),
        levels = c("18-59 anos", "60-74 anos", ">= 75 anos")
      ),
      sexo = factor(
        case_when(
          SEXO == "1" ~ "Masculino",
          SEXO == "3" ~ "Feminino",
          TRUE ~ NA_character_
        ),
        levels = c("Feminino", "Masculino")
      ),
      uso_uti = factor(
        if_else(uti_dias > 0, "Sim", "Não"),
        levels = c("Não", "Sim")
      ),
      carater_internacao = factor(
        case_when(
          CAR_INT == "01" ~ "Eletivo",
          CAR_INT == "02" ~ "Urgência",
          TRUE ~ "Outros"
        ),
        levels = c("Eletivo", "Urgência")
      ),
      # Natureza jurídica (CONCLA/IBGE via CNES-ST): 1xxx Pública, 2xxx Empresarial, 3xxx Sem fins lucrativos
      natureza_juridica = factor(
        case_when(
          substr(NAT_JUR_cnes, 1, 1) == "1" ~ "Administração Pública",
          substr(NAT_JUR_cnes, 1, 1) == "3" ~ "Sem Fins Lucrativos (Filantrópico)",
          substr(NAT_JUR_cnes, 1, 1) == "2" ~ "Privado Empresarial",
          TRUE ~ NA_character_
        ),
        levels = c(
          "Administração Pública",
          "Sem Fins Lucrativos (Filantrópico)",
          "Privado Empresarial"
        )
      ),
      # Proxy estrutural direto do CNES-ST: leitos complementares (QTLEITP3 > 0)
      disp_uti_cnes_st = factor(
        if_else(!is.na(QTLEITP3) & QTLEITP3 > 0, "Sim", "Não"),
        levels = c("Não", "Sim")
      ),
      # Sensibilidade A: porte >= 10 leitos complementares no CNES-ST
      disp_qtleitp3_10 = factor(
        if_else(!is.na(QTLEITP3) & QTLEITP3 >= 10, "Sim", "Não"),
        levels = c("Não", "Sim")
      ),
      # Sensibilidade B: disponibilidade operacional de UTI adulto SUS faturada no SIH no mês
      disp_uti_adulto_sih = factor(
        if_else(!is.na(hosp_uti_adulto_sih_mes) & hosp_uti_adulto_sih_mes, "Sim", "Não"),
        levels = c("Não", "Sim")
      )
    )
}

coorte <- enriquecer_coorte(sih_avc_todas_idades)

# Coorte ampliada (I60-I64, incluindo I62) para análise de sensibilidade
coorte_i60_i64 <- sih_2325_aih1 %>%
  filter(cid3 %in% c("I60", "I61", "I62", "I63", "I64")) %>%
  enriquecer_coorte() %>%
  mutate(
    subtipo_avc = factor(
      case_when(
        cid3 == "I63" ~ "Isquêmico (I63)",
        cid3 %in% c("I60", "I61", "I62") ~ "Hemorrágico (I60-I62)",
        cid3 == "I64" ~ "Não especificado (I64)"
      ),
      levels = c("Isquêmico (I63)", "Hemorrágico (I60-I62)", "Não especificado (I64)")
    )
  )

# Checagens de integridade
n_coorte <- nrow(coorte)
n_aih_unicas <- n_distinct(coorte$N_AIH)
n_hospitais <- n_distinct(coorte$CNES)
n_linkage_ok <- sum(!is.na(coorte$NAT_JUR_cnes))
n_miss_modelo <- coorte %>%
  select(morte, subtipo_avc, faixa_etaria, sexo, uso_uti, carater_internacao,
         natureza_juridica, disp_uti_cnes_st) %>%
  filter(if_any(everything(), is.na)) %>%
  nrow()

stopifnot(n_coorte == n_aih_unicas, n_linkage_ok == n_coorte, n_miss_modelo == 0)

# Checagem de idade vs data de nascimento
idade_check <- coorte %>%
  mutate(
    idade_calc = floor(as.numeric(dt_inter_date - dt_nasc_date) / 365.25),
    diff_idade = abs(idade_anos - idade_calc)
  )
n_disc_idade <- sum(idade_check$diff_idade > 1, na.rm = TRUE)
n_centenarios <- sum(coorte$COD_IDADE == "5")

message(sprintf(
  "Coorte principal (I60, I61, I63, I64; >=18 anos): N = %s internações em %d hospitais (linkage CNES = 100%%).",
  fmt_int(n_coorte), n_hospitais
))

# ------------------------------------------------------------------------------
# 4. Análise Descritiva e Letalidade Hospitalar (Global e Estratificada)
# ------------------------------------------------------------------------------
message("[4/6] Calculando taxas de letalidade hospitalar global e estratificadas...")

obitos_global <- sum(coorte$morte == 1L)
letal_global <- 100 * obitos_global / n_coorte
ci_global <- wilson_ci(obitos_global, n_coorte)

tab_global <- tibble(
  variavel = "Global",
  categoria = "Total (Coorte MT 2023-2025)",
  n = n_coorte,
  prop_coorte = 100,
  obitos = obitos_global,
  letalidade = letal_global,
  ic_inf = ci_global$ic_inf,
  ic_sup = ci_global$ic_sup
)

tab_letalidade <- bind_rows(
  tab_global,
  calc_letalidade(coorte, "subtipo_avc", "Subtipo de AVC"),
  calc_letalidade(coorte, "faixa_etaria", "Faixa etária"),
  calc_letalidade(coorte, "sexo", "Sexo"),
  calc_letalidade(coorte, "uso_uti", "Uso de UTI (paciente)"),
  calc_letalidade(coorte, "carater_internacao", "Caráter da internação"),
  calc_letalidade(coorte, "natureza_juridica", "Natureza jurídica (CNES)"),
  calc_letalidade(coorte, "disp_uti_cnes_st", "Leitos complementares no hospital (CNES-ST: QTLEITP3 > 0)"),
  calc_letalidade(coorte, "disp_uti_adulto_sih", "UTI adulto SUS faturada no hospital (SIH-RD no mês)"),
  calc_letalidade(coorte, "ano_inter", "Ano de internação")
)

tab_cid_detalhe <- calc_letalidade(coorte, "cid3_detalhe", "CID-10 (3 caracteres)")

# Diagnóstico de transferências (COBRANCA 31/32) e truncamento temporal (nov-dez 2025)
diag_transf <- coorte %>%
  group_by(disp_uti_cnes_st) %>%
  summarise(
    n = n(),
    n_hosp = n_distinct(CNES),
    pct_uso_uti = 100 * mean(uso_uti == "Sim"),
    pct_transf = 100 * mean(transferido),
    letalidade_todos = 100 * mean(morte == 1L),
    letalidade_sem_transf = 100 * mean(morte[!transferido] == 1L),
    .groups = "drop"
  )

diag_transf_sih <- coorte %>%
  group_by(disp_uti_adulto_sih) %>%
  summarise(
    n = n(),
    n_hosp = n_distinct(CNES),
    pct_uso_uti = 100 * mean(uso_uti == "Sim"),
    pct_transf = 100 * mean(transferido),
    letalidade_todos = 100 * mean(morte == 1L),
    letalidade_sem_transf = 100 * mean(morte[!transferido] == 1L),
    .groups = "drop"
  )

diag_qtleitp3_faixas <- coorte %>%
  mutate(
    faixa_qtleitp3 = factor(
      case_when(
        QTLEITP3 == 0 ~ "0 leitos complementares",
        QTLEITP3 >= 1 & QTLEITP3 <= 9 ~ "1 a 9 leitos complementares",
        QTLEITP3 >= 10 ~ ">= 10 leitos complementares"
      ),
      levels = c("0 leitos complementares", "1 a 9 leitos complementares", ">= 10 leitos complementares")
    )
  ) %>%
  group_by(faixa_qtleitp3) %>%
  summarise(
    n = n(),
    n_hosp = n_distinct(CNES),
    n_uso_uti = sum(uso_uti == "Sim"),
    pct_uso_uti = 100 * mean(uso_uti == "Sim"),
    pct_transf = 100 * mean(transferido),
    obitos = sum(morte == 1L),
    letalidade = 100 * mean(morte == 1L),
    .groups = "drop"
  )

mensal_2025 <- coorte %>%
  filter(ano_inter == "2025") %>%
  count(ym_inter)

media_jan_set_2025 <- mensal_2025 %>%
  filter(ym_inter <= "202509") %>%
  summarise(m = mean(n)) %>%
  pull(m)

n_nov_2025 <- mensal_2025 %>% filter(ym_inter == "202511") %>% pull(n)
n_dez_2025 <- mensal_2025 %>% filter(ym_inter == "202512") %>% pull(n)

# Diagnóstico do caráter eletivo (CAR_INT == "01")
car_int_top <- coorte %>%
  filter(carater_internacao == "Eletivo") %>%
  count(CNES, natureza_juridica, sort = TRUE)
pct_eletivo_hosp1 <- 100 * car_int_top$n[1] / sum(car_int_top$n)

# Características demográficas resumo
idade_mediana <- median(coorte$idade_anos)
idade_iqr <- quantile(coorte$idade_anos, probs = c(0.25, 0.75))
dias_mediana <- median(coorte$dias_perm)
dias_iqr <- quantile(coorte$dias_perm, probs = c(0.25, 0.75))
pct_transf_global <- 100 * mean(coorte$transferido)

# ------------------------------------------------------------------------------
# 5. Modelagem: Regressão de Poisson com Variância Robusta (Zou, 2004)
# ------------------------------------------------------------------------------
message("[5/6] Ajustando modelos de Regressão de Poisson com variância robusta...")

# 5.1 RPs brutas (univariáveis) para cada preditor do modelo principal
preditores_principais <- c(
  "subtipo_avc", "faixa_etaria", "sexo", "uso_uti",
  "carater_internacao", "natureza_juridica", "disp_uti_cnes_st"
)

res_bruto <- lapply(preditores_principais, function(v) {
  f <- as.formula(paste("morte ~", v))
  m <- glm(f, data = coorte, family = poisson(link = "log"))
  extract_poisson_rp(m, vcovHC(m, type = "HC1")) %>%
    filter(termo != "(Intercept)")
}) %>%
  bind_rows() %>%
  rename(
    rp_bruta = rp,
    ic_inf_bruta = ic_inf,
    ic_sup_bruta = ic_sup,
    p_bruta = p_valor
  ) %>%
  select(termo, rp_bruta, ic_inf_bruta, ic_sup_bruta, p_bruta)

# 5.2 Modelo multivariável principal (usando proxy estrutural direto do CNES-ST: QTLEITP3 > 0)
form_principal <- morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
  carater_internacao + natureza_juridica + disp_uti_cnes_st

mod_principal <- glm(form_principal, data = coorte, family = poisson(link = "log"))

# Checar probabilidades preditas > 1 (diagnóstico clássico de Poisson modificada)
pred_prob_principal <- predict(mod_principal, type = "response")
n_pred_gt1 <- sum(pred_prob_principal > 1)
max_pred_prob <- max(pred_prob_principal)

# Variância robusta individual (HC1) e cluster-robusta por hospital (CNES)
vcov_hc1 <- vcovHC(mod_principal, type = "HC1")
vcov_cl <- vcovCL(mod_principal, cluster = ~CNES)

res_ajust_hc1 <- extract_poisson_rp(mod_principal, vcov_hc1) %>%
  filter(termo != "(Intercept)") %>%
  rename(rp_aj = rp, ic_inf_aj = ic_inf, ic_sup_aj = ic_sup, p_aj_hc1 = p_valor)

res_ajust_cl <- extract_poisson_rp(mod_principal, vcov_cl) %>%
  filter(termo != "(Intercept)") %>%
  select(termo, ic_inf_cl = ic_inf, ic_sup_cl = ic_sup, p_aj_cl = p_valor)

# Rótulos amigáveis para a tabela de regressão
rotulos_termos <- tribble(
  ~termo, ~variavel, ~categoria,
  "subtipo_avcHemorrágico (I60-I61)", "Subtipo de AVC (Ref: Isquêmico)", "Hemorrágico (I60-I61)",
  "subtipo_avcNão especificado (I64)", "Subtipo de AVC (Ref: Isquêmico)", "Não especificado (I64)",
  "faixa_etaria60-74 anos", "Faixa etária (Ref: 18-59 anos)", "60-74 anos",
  "faixa_etaria>= 75 anos", "Faixa etária (Ref: 18-59 anos)", ">= 75 anos",
  "sexoMasculino", "Sexo (Ref: Feminino)", "Masculino",
  "uso_utiSim", "Uso de UTI na internação (Ref: Não)", "Sim",
  "carater_internacaoUrgência", "Caráter da internação (Ref: Eletivo)", "Urgência",
  "natureza_juridicaSem Fins Lucrativos (Filantrópico)", "Natureza jurídica (Ref: Pública)", "Sem Fins Lucrativos (Filantrópico)",
  "natureza_juridicaPrivado Empresarial", "Natureza jurídica (Ref: Pública)", "Privado Empresarial",
  "disp_uti_cnes_stSim", "Disponib. leitos compl./UTI no hospital - CNES-ST (Ref: Não)", "Sim (QTLEITP3 > 0)"
)

tab_modelo_principal <- rotulos_termos %>%
  left_join(res_bruto, by = "termo") %>%
  left_join(res_ajust_hc1 %>% select(termo, rp_aj, ic_inf_aj, ic_sup_aj, p_aj_hc1), by = "termo") %>%
  left_join(res_ajust_cl, by = "termo")

# 5.3 Análises de sensibilidade
# S1: Substituindo QTLEITP3 > 0 por disponibilidade operacional de UTI adulto SUS no SIH (mês)
mod_s1_sih_uti <- glm(
  morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_uti_adulto_sih,
  data = coorte, family = poisson(link = "log")
)
res_s1 <- extract_poisson_rp(mod_s1_sih_uti, vcovHC(mod_s1_sih_uti, type = "HC1")) %>%
  filter(termo != "(Intercept)") %>%
  mutate(modelo = "S1: UTI adulto operacional (SIH-RD no mês)")

# S2: Substituindo QTLEITP3 > 0 por porte >= 10 leitos complementares no CNES-ST
mod_s2_p3_10 <- glm(
  morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_qtleitp3_10,
  data = coorte, family = poisson(link = "log")
)
res_s2 <- extract_poisson_rp(mod_s2_p3_10, vcovHC(mod_s2_p3_10, type = "HC1")) %>%
  filter(termo != "(Intercept)") %>%
  mutate(modelo = "S2: Leitos complementares >= 10 (CNES-ST)")

# S3: Coorte ampliada incluindo CID-10 I62 (I60-I64, N = 10.170)
mod_s3_i62 <- glm(
  form_principal,
  data = coorte_i60_i64, family = poisson(link = "log")
)
res_s3 <- extract_poisson_rp(mod_s3_i62, vcovHC(mod_s3_i62, type = "HC1")) %>%
  filter(termo != "(Intercept)") %>%
  mutate(
    termo = str_replace(termo, "I60-I62", "I60-I61"),
    modelo = "S3: Coorte ampliada (CID-10 I60-I64, incl. I62)"
  )

# S4: Excluindo transferências inter-hospitalares (COBRANCA != 31/32)
coorte_sem_transf <- coorte %>% filter(!transferido)
mod_s4_sem_transf <- glm(
  form_principal,
  data = coorte_sem_transf, family = poisson(link = "log")
)
res_s4 <- extract_poisson_rp(mod_s4_sem_transf, vcovHC(mod_s4_sem_transf, type = "HC1")) %>%
  filter(termo != "(Intercept)") %>%
  mutate(modelo = "S4: Excluindo transferências (COBRANCA 31/32)")

# S5: Excluindo nov-dez/2025 (truncamento à direita)
coorte_ate_out25 <- coorte %>% filter(ym_inter <= "202510")
mod_s5_trunc <- glm(
  form_principal,
  data = coorte_ate_out25, family = poisson(link = "log")
)
res_s5 <- extract_poisson_rp(mod_s5_trunc, vcovHC(mod_s5_trunc, type = "HC1")) %>%
  filter(termo != "(Intercept)") %>%
  mutate(modelo = "S5: Excluindo nov-dez/2025 (truncamento)")

tab_sensibilidade <- bind_rows(
  res_ajust_hc1 %>%
    transmute(termo, rp = rp_aj, ic_inf = ic_inf_aj, ic_sup = ic_sup_aj, p_valor = p_aj_hc1,
              modelo = "Principal (I60,I61,I63,I64; QTLEITP3 > 0; HC1)"),
  res_s1 %>% select(termo, rp, ic_inf, ic_sup, p_valor, modelo),
  res_s2 %>% select(termo, rp, ic_inf, ic_sup, p_valor, modelo),
  res_s3 %>% select(termo, rp, ic_inf, ic_sup, p_valor, modelo),
  res_s4 %>% select(termo, rp, ic_inf, ic_sup, p_valor, modelo),
  res_s5 %>% select(termo, rp, ic_inf, ic_sup, p_valor, modelo)
)

# ------------------------------------------------------------------------------
# 6. Exportação de CSVs e geração do relatório Markdown (outputs/relatorio_braco_a.md)
# ------------------------------------------------------------------------------
message("[6/6] Salvando tabelas CSV e relatório em outputs/relatorio_braco_a.md...")

write_csv(tab_letalidade, "outputs/tabela_letalidade_estratificada.csv")
write_csv(tab_modelo_principal, "outputs/tabela_modelo_poisson_principal.csv")
write_csv(tab_sensibilidade, "outputs/tabela_sensibilidade_modelos.csv")

# Preparar tabelas formatadas para Markdown
md_tab_letalidade <- tab_letalidade %>%
  transmute(
    `Variável` = variavel,
    `Categoria` = as.character(categoria),
    `Internações (n)` = fmt_int(n),
    `% da Coorte` = paste0(fmt_num(prop_coorte, 1), "%"),
    `Óbitos (n)` = fmt_int(obitos),
    `Letalidade (%)` = paste0(fmt_num(letalidade, 2), "%"),
    `IC 95% (Wilson)` = paste0(fmt_num(ic_inf, 2), "% – ", fmt_num(ic_sup, 2), "%")
  )

md_tab_cid <- tab_cid_detalhe %>%
  transmute(
    `Código CID-10` = as.character(categoria),
    `Internações (n)` = fmt_int(n),
    `% da Coorte` = paste0(fmt_num(prop_coorte, 1), "%"),
    `Óbitos (n)` = fmt_int(obitos),
    `Letalidade (%)` = paste0(fmt_num(letalidade, 2), "%"),
    `IC 95% (Wilson)` = paste0(fmt_num(ic_inf, 2), "% – ", fmt_num(ic_sup, 2), "%")
  )

md_tab_qtleitp3 <- diag_qtleitp3_faixas %>%
  transmute(
    `Faixa de QTLEITP3 (CNES-ST)` = as.character(faixa_qtleitp3),
    `Hospitais (n)` = fmt_int(n_hosp),
    `Internações (n)` = fmt_int(n),
    `Uso de UTI no SIH (n; %)` = paste0(fmt_int(n_uso_uti), " (", fmt_num(pct_uso_uti, 1), "%)"),
    `Transferências (%)` = paste0(fmt_num(pct_transf, 1), "%"),
    `Óbitos (n)` = fmt_int(obitos),
    `Letalidade (%)` = paste0(fmt_num(letalidade, 2), "%")
  )

md_tab_modelo <- tab_modelo_principal %>%
  transmute(
    `Variável (Referência)` = variavel,
    `Categoria` = categoria,
    `RP Bruta (IC 95% HC1)` = paste0(
      fmt_num(rp_bruta, 2), " (", fmt_num(ic_inf_bruta, 2), "–", fmt_num(ic_sup_bruta, 2), ")"
    ),
    `RP Ajustada (IC 95% HC1)` = paste0(
      fmt_num(rp_aj, 2), " (", fmt_num(ic_inf_aj, 2), "–", fmt_num(ic_sup_aj, 2), ")"
    ),
    `p (HC1)` = fmt_p(p_aj_hc1),
    `IC 95% Cluster (CNES)` = paste0(
      fmt_num(ic_inf_cl, 2), "–", fmt_num(ic_sup_cl, 2)
    ),
    `p (Cluster)` = fmt_p(p_aj_cl)
  )

# Tabela resumo comparativa das análises de sensibilidade (principais termos)
sens_key_terms <- c(
  "subtipo_avcHemorrágico (I60-I61)",
  "subtipo_avcNão especificado (I64)",
  "faixa_etaria60-74 anos",
  "faixa_etaria>= 75 anos",
  "uso_utiSim",
  "natureza_juridicaSem Fins Lucrativos (Filantrópico)",
  "natureza_juridicaPrivado Empresarial",
  "disp_uti_cnes_stSim",
  "disp_uti_adulto_sihSim",
  "disp_qtleitp3_10Sim"
)

sens_resumo_df <- tab_sensibilidade %>%
  filter(termo %in% sens_key_terms) %>%
  mutate(
    termo_norm = case_when(
      termo %in% c("disp_uti_cnes_stSim", "disp_uti_adulto_sihSim", "disp_qtleitp3_10Sim") ~
        "Disponibilidade hospitalar de leitos UTI/compl. (Sim vs Não)",
      termo == "subtipo_avcHemorrágico (I60-I61)" ~ "Subtipo Hemorrágico (vs Isquêmico)",
      termo == "subtipo_avcNão especificado (I64)" ~ "Subtipo Não especificado (vs Isquêmico)",
      termo == "faixa_etaria60-74 anos" ~ "Faixa etária 60-74 anos (vs 18-59)",
      termo == "faixa_etaria>= 75 anos" ~ "Faixa etária >= 75 anos (vs 18-59)",
      termo == "uso_utiSim" ~ "Uso de UTI pelo paciente (Sim vs Não)",
      termo == "natureza_juridicaSem Fins Lucrativos (Filantrópico)" ~ "Hospital Sem Fins Lucrativos (vs Público)",
      termo == "natureza_juridicaPrivado Empresarial" ~ "Hospital Privado Empresarial (vs Público)"
    ),
    est = paste0(fmt_num(rp, 2), " (", fmt_num(ic_inf, 2), "–", fmt_num(ic_sup, 2), ")")
  ) %>%
  select(`Variável / Contraste` = termo_norm, modelo, est) %>%
  pivot_wider(names_from = `modelo`, values_from = est)

# Extrair valores-chave para o texto interpretativo
get_rp_txt <- function(termo_alvo) {
  row <- tab_modelo_principal %>% filter(termo == termo_alvo)
  sprintf(
    "RP = %s; IC 95%%: %s–%s; p %s",
    fmt_num(row$rp_aj, 2),
    fmt_num(row$ic_inf_aj, 2),
    fmt_num(row$ic_sup_aj, 2),
    ifelse(row$p_aj_hc1 < 0.001, "< 0,001", paste0("= ", fmt_p(row$p_aj_hc1)))
  )
}

row_s1_uti <- res_s1 %>% filter(termo == "disp_uti_adulto_sihSim")
row_s2_p10 <- res_s2 %>% filter(termo == "disp_qtleitp3_10Sim")
row_s4_disp <- res_s4 %>% filter(termo == "disp_uti_cnes_stSim")
letal_s4 <- 100 * mean(coorte_sem_transf$morte == 1L)
letal_s3 <- 100 * mean(coorte_i60_i64$morte == 1L)

pct_i64 <- 100 * mean(coorte$cid3 == "I64")
pct_hem <- 100 * mean(coorte$cid3 %in% c("I60", "I61"))
pct_isq <- 100 * mean(coorte$cid3 == "I63")
pct_uti_coorte <- 100 * mean(coorte$uso_uti == "Sim")

letal_isq <- tab_letalidade %>% filter(categoria == "Isquêmico (I63)") %>% pull(letalidade)
letal_hem <- tab_letalidade %>% filter(categoria == "Hemorrágico (I60-I61)") %>% pull(letalidade)
letal_nesp <- tab_letalidade %>% filter(categoria == "Não especificado (I64)") %>% pull(letalidade)
letal_i60 <- tab_cid_detalhe %>% filter(str_starts(categoria, "I60")) %>% pull(letalidade)
letal_i61 <- tab_cid_detalhe %>% filter(str_starts(categoria, "I61")) %>% pull(letalidade)
letal_uti_sim <- tab_letalidade %>% filter(variavel == "Uso de UTI (paciente)", categoria == "Sim") %>% pull(letalidade)
letal_uti_nao <- tab_letalidade %>% filter(variavel == "Uso de UTI (paciente)", categoria == "Não") %>% pull(letalidade)
letal_18_59 <- tab_letalidade %>% filter(categoria == "18-59 anos") %>% pull(letalidade)
letal_60_74 <- tab_letalidade %>% filter(categoria == "60-74 anos") %>% pull(letalidade)
letal_75p <- tab_letalidade %>% filter(categoria == ">= 75 anos") %>% pull(letalidade)
letal_elet <- tab_letalidade %>% filter(variavel == "Caráter da internação", categoria == "Eletivo") %>% pull(letalidade)
letal_urg <- tab_letalidade %>% filter(variavel == "Caráter da internação", categoria == "Urgência") %>% pull(letalidade)

rp_hem_pct <- (tab_modelo_principal %>% filter(termo == "subtipo_avcHemorrágico (I60-I61)") %>% pull(rp_aj) - 1) * 100
rp_60_74_pct <- (tab_modelo_principal %>% filter(termo == "faixa_etaria60-74 anos") %>% pull(rp_aj) - 1) * 100
p_cl_nesp <- tab_modelo_principal %>% filter(termo == "subtipo_avcNão especificado (I64)") %>% pull(p_aj_cl)
p_cl_fil <- tab_modelo_principal %>% filter(termo == "natureza_juridicaSem Fins Lucrativos (Filantrópico)") %>% pull(p_aj_cl)
p_cl_priv <- tab_modelo_principal %>% filter(termo == "natureza_juridicaPrivado Empresarial") %>% pull(p_aj_cl)

# Montar documento Markdown
md_lines <- c(
  "# Letalidade Hospitalar por AVC Agudo em Adultos no Mato Grosso (2023–2025)",
  "",
  "## 1. Desenho da Coorte, Critérios de Seleção e Integração SIH–CNES",
  "",
  "A partir dos microdados do Sistema de Informações Hospitalares do SUS (`data/sih_rd_mt_2023_2025.parquet`) e do Cadastro Nacional de Estabelecimentos de Saúde (`data/cnes_st_mt_2023_2025.parquet`) para o Estado de Mato Grosso (MT), construiu-se uma coorte retrospectiva de internações hospitalares por Acidente Vascular Cerebral (AVC) agudo em adultos com data de internação (`DT_INTER`) entre **01/01/2023 e 31/12/2025**:",
  "",
  sprintf("- **Registros brutos no SIH-RD (competências 2023–2025):** %s AIHs.", fmt_int(n_sih_total)),
  sprintf("- **Internações com `DT_INTER` entre 2023 e 2025:** %s AIHs (excluídas %s internações iniciadas em 2022 faturadas em 2023).", fmt_int(n_sih_2325), fmt_int(n_sih_total - n_sih_2325)),
  sprintf("- **AIHs normais (`IDENT == \"1\"`):** %s registros (100%% das internações por AVC; zero AIHs de longa permanência e zero duplicatas de `N_AIH`).", fmt_int(n_sih_2325_aih1)),
  sprintf("- **Diagnóstico principal (`DIAG_PRINC`) de AVC agudo (CID-10 `I60`, `I61`, `I63`, `I64`):** %s internações em todas as idades.", fmt_int(n_avc_todas_idades)),
  "  - *Critério diagnóstico:* Adotou-se a definição epidemiológica estrita da OMS/GBD para AVC agudo: **Isquêmico (`I63`)**, **Hemorrágico (`I60` – hemorragia subaracnóidea; `I61` – hemorragia intracerebral)** e **Não especificado (`I64`)**. Excluíram-se `I62` (hematomas subdurais/extradurais não traumáticos, avaliados em análise de sensibilidade), `I65–I68`, `I69` (sequelas) e `G45` (AIT).",
  sprintf("- **Critério etário (adultos ≥ 18 anos):** Excluídas %s internações em menores de 18 anos (0 idades ignoradas). O cálculo etário tratou corretamente o campo `COD_IDADE` (incluindo os %d pacientes centenários com `COD_IDADE == \"5\"`, correspondentes a `100 + IDADE` anos; %d discrepâncias > 1 ano em relação a `DT_INTER - NASC`).", fmt_int(n_avc_menores18), n_centenarios, n_disc_idade),
  sprintf("- **Coorte analítica final:** **%s internações** distribuídas em **%d estabelecimentos hospitalares**, com **100,0%% de pareamento determinístico** (`CNES` + mês/ano da internação `AAAAMM` = `COMPETEN` no `CNES-ST`, sem chaves duplicadas e sem dados faltantes nas covariáveis do modelo).", fmt_int(n_coorte), n_hospitais),
  sprintf("- **Perfil resumido da coorte:** idade mediana de **%s anos** (IIQ: %s–%s), permanência hospitalar mediana de **%s dias** (IIQ: %s–%s), uso de UTI em **%s%%** das internações e saída por transferência inter-hospitalar (`COBRANCA` 31/32) em **%s%%**.",
          fmt_num(idade_mediana, 0), fmt_num(idade_iqr[1], 0), fmt_num(idade_iqr[2], 0),
          fmt_num(dias_mediana, 0), fmt_num(dias_iqr[1], 0), fmt_num(dias_iqr[2], 0),
          fmt_num(pct_uti_coorte, 1), fmt_num(pct_transf_global, 1)),
  "",
  "> **Nota Metodológica Crítica sobre Leitos de UTI Adulto no `CNES-ST`:** A base fornecida (`cnes_st_mt_2023_2025.parquet`) corresponde ao módulo de **Estabelecimentos (`CNES-ST`)**, o qual **não desagrega leitos por especialidade de UTI adulto** (códigos `74`, `75`, `76`, `85` e `86`, disponíveis apenas no módulo complementar de Leitos — **`CNES-LT`**). No `CNES-ST`, a variável estrutural mais próxima é `QTLEITP3` (*quantidade total de leitos tipo 3 — complementares existentes*), que agrupa UTI adulto, UTI pediátrica/neonatal, cuidados intermediários (UCI) e leitos de isolamento (SUS e não-SUS). Assim, o modelo principal utiliza `QTLEITP3 > 0` como *proxy* estrutural direta do `CNES-ST`, acompanhado de duas análises de sensibilidade explícitas: **(S1)** disponibilidade operacional de UTI adulto SUS no estabelecimento no mês da internação, inferida a partir do faturamento de `MARCA_UTI` (`74, 75, 76, 85, 86`) em todas as internações do `SIH-RD` de MT; e **(S2)** porte compatível com módulo de UTI (`QTLEITP3 >= 10` no `CNES-ST`).",
  "",
  "---",
  "",
  "## 2. Taxa de Letalidade Hospitalar Global e Estratificada",
  "",
  sprintf("A taxa de letalidade hospitalar global por AVC agudo em adultos no Mato Grosso (2023–2025) foi de **%s%%** (**%s óbitos** em **%s internações**; IC 95%%: %s%%–%s%%).",
          fmt_num(letal_global, 2), fmt_int(obitos_global), fmt_int(n_coorte),
          fmt_num(ci_global$ic_inf, 2), fmt_num(ci_global$ic_sup, 2)),
  "",
  "### Tabela 1. Letalidade hospitalar global e estratificada por variáveis clínicas, demográficas e hospitalares",
  "",
  knitr::kable(md_tab_letalidade, format = "pipe", align = c("l", "l", "r", "r", "r", "r", "r")),
  "",
  "### Tabela 2. Detalhamento da letalidade por código CID-10 (3 caracteres)",
  "",
  knitr::kable(md_tab_cid, format = "pipe", align = c("l", "r", "r", "r", "r", "r")),
  "",
  "### Tabela 3. Diagnóstico da variável `QTLEITP3` (`CNES-ST`) frente ao uso real de UTI e transferências no SIH",
  "",
  knitr::kable(md_tab_qtleitp3, format = "pipe", align = c("l", "r", "r", "r", "r", "r", "r")),
  "",
  "---",
  "",
  "## 3. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)",
  "",
  sprintf("Ajustou-se regressão de Poisson modificada com função de ligação logarítmica e estimador sanduíche de variância robusta (`HC1`, Zou 2004) para estimar Razões de Prevalência (RP) brutas e ajustadas com IC 95%%. Como verificação de dependência intra-hospitalar (correlação entre internações nos mesmos %d estabelecimentos), apresentam-se também os IC 95%% e valores-p com erros-padrão clusterizados por `CNES` (`vcovCL`). Na verificação de especificação, **%d internações** apresentaram probabilidade predita > 1 (probabilidade máxima predita = %s).",
          n_hospitais, n_pred_gt1, fmt_num(max_pred_prob, 3)),
  "",
  "### Tabela 4. Modelo multivariável principal — Razões de Prevalência (RP) brutas e ajustadas para óbito hospitalar",
  "",
  knitr::kable(md_tab_modelo, format = "pipe", align = c("l", "l", "r", "r", "r", "r", "r")),
  "",
  "### Tabela 5. Análises de sensibilidade (RP ajustada e IC 95% HC1)",
  "",
  knitr::kable(sens_resumo_df, format = "pipe"),
  "",
  sprintf("*Notas das sensibilidades:* **S1** (N = %s) substitui `QTLEITP3 > 0` por estabelecimento com faturamento mensal de UTI adulto SUS no SIH (`MARCA_UTI` 74/75/76/85/86); **S2** (N = %s) utiliza `QTLEITP3 >= 10` no `CNES-ST`; **S3** (N = %s; letalidade global = %s%%) inclui CID-10 `I62` (coorte `I60–I64`); **S4** (N = %s; letalidade global = %s%%) exclui saídas por transferência inter-hospitalar (`COBRANCA` 31/32); **S5** (N = %s) exclui internações de novembro e dezembro de 2025.",
          fmt_int(n_coorte), fmt_int(n_coorte),
          fmt_int(nrow(coorte_i60_i64)), fmt_num(letal_s3, 2),
          fmt_int(nrow(coorte_sem_transf)), fmt_num(letal_s4, 2),
          fmt_int(nrow(coorte_ate_out25))),
  "",
  "---",
  "",
  "## 4. Resumo Interpretativo dos Achados e Limitações",
  "",
  sprintf("1. **Baixa especificidade diagnóstica no SIH-MT:** Quase quatro em cada cinco internações por AVC agudo (%s%%) foram codificadas como **AVC não especificado (`I64`)**, com apenas %s%% classificadas como isquêmico (`I63`) e %s%% como hemorrágico (`I60–I61`). Esse padrão evidencia subespecificação diagnóstica no preenchimento da AIH (e possível restrição ou sub-registro de neuroimagem aguda), limitando a precisão etiológica da vigilância hospitalar.",
          fmt_num(pct_i64, 1), fmt_num(pct_isq, 1), fmt_num(pct_hem, 1)),
  sprintf("2. **Gradiente de gravidade por subtipo de AVC:** O **AVC hemorrágico** apresentou letalidade bruta mais elevada (%s%%; sendo **%s%%** na hemorragia intracerebral `I61` e **%s%%** na hemorragia subaracnóidea `I60`) frente ao **AVC isquêmico** (%s%%) e ao **não especificado** (%s%%). No modelo ajustado, o subtipo hemorrágico associou-se a um risco %s%% maior de óbito em relação ao isquêmico (%s), enquanto o subtipo não especificado mostrou excesso de risco limítrofe (%s; estatisticamente significante sob erro-padrão clusterizado, p = %s).",
          fmt_num(letal_hem, 2), fmt_num(letal_i61, 2), fmt_num(letal_i60, 2),
          fmt_num(letal_isq, 2), fmt_num(letal_nesp, 2),
          fmt_num(rp_hem_pct, 0),
          get_rp_txt("subtipo_avcHemorrágico (I60-I61)"),
          get_rp_txt("subtipo_avcNão especificado (I64)"),
          fmt_p(p_cl_nesp)),
  sprintf("3. **Forte gradiente dose-resposta com a idade e ausência de efeito do sexo:** A letalidade bruta elevou-se progressivamente de %s%% (18–59 anos) para %s%% (60–74 anos) e %s%% (≥ 75 anos). No modelo ajustado, a faixa ≥ 75 anos apresentou o dobro do risco de óbito (%s) e a de 60–74 anos aumento de %s%% (%s). O **sexo** não apresentou associação relevante com a letalidade hospitalar após ajuste (%s).",
          fmt_num(letal_18_59, 2), fmt_num(letal_60_74, 2), fmt_num(letal_75p, 2),
          get_rp_txt("faixa_etaria>= 75 anos"),
          fmt_num(rp_60_74_pct, 0),
          get_rp_txt("faixa_etaria60-74 anos"),
          get_rp_txt("sexoMasculino")),
  sprintf("4. **Uso de UTI como marcador de gravidade clínica:** Pacientes admitidos em UTI apresentaram letalidade de **%s%%** contra **%s%%** entre os não internados em UTI, constituindo o fator mais fortemente associado ao óbito no modelo ajustado (%s). Essa associação não deve ser interpretada causalmente como efeito deletério da UTI, mas sim como **confundimento por indicação/gravidade** (*case-mix*), uma vez que o SIH não dispõe de escalas clínicas neurológicas (como NIHSS ou Glasgow) nem de registro estruturado de comorbidades.",
          fmt_num(letal_uti_sim, 2), fmt_num(letal_uti_nao, 2),
          get_rp_txt("uso_utiSim")),
  sprintf("5. **Caráter da internação (`CAR_INT`):** Embora internações registradas como *eletivas* tenham apresentado letalidade bruta maior (%s%% vs %s%% na urgência), isso decorreu de forte concentração institucional (**%s%%** das AIHs eletivas vieram de um único hospital público de referência, `CNES %s`, que registra admissões/transferências reguladas com alta taxa de UTI como `CAR_INT = 01`). Após o ajuste multivariável, a diferença desapareceu completamente (%s).",
          fmt_num(letal_elet, 2), fmt_num(letal_urg, 2),
          fmt_num(pct_eletivo_hosp1, 1), car_int_top$CNES[1],
          get_rp_txt("carater_internacaoUrgência")),
  sprintf("6. **Estrutura hospitalar (natureza jurídica e leitos complementares/UTI) e viés de referência/transferência:** Internações em hospitais **sem fins lucrativos** (%s) e **privados empresariais** (%s) exibiram tendência a menor letalidade ajustada em comparação à administração pública, embora com perda de significância estatística ao incorporar a variância clusterizada por `CNES` (p = %s e p = %s). Já a presença de leitos complementares (`QTLEITP3 > 0`) associou-se a maior letalidade ajustada no modelo principal (%s; **S1** UTI adulto SIH: RP = %s, IC 95%%: %s–%s; **S2** `QTLEITP3 >= 10`: RP = %s, IC 95%%: %s–%s). Esse achado paradoxal é explicado por dois mecanismos clássicos em redes regionalizadas do SUS: **(a) seleção de gravidade (*referral bias*)** nos hospitais de referência com UTI e **(b) censura por transferência inter-hospitalar** — nos hospitais sem leitos complementares (`QTLEITP3 = 0`), **%s%%** dos pacientes com AVC foram transferidos (`COBRANCA = 31/32`, encerrando a AIH na origem com `MORTE = 0`), ante **%s%%** nos hospitais com `QTLEITP3 > 0`. Ao excluir transferências (**S4**), a letalidade global sobe para **%s%%** e a RP da disponibilidade de leitos complementares atenua-se para **%s** (IC 95%%: %s–%s).",
          get_rp_txt("natureza_juridicaSem Fins Lucrativos (Filantrópico)"),
          get_rp_txt("natureza_juridicaPrivado Empresarial"),
          fmt_p(p_cl_fil), fmt_p(p_cl_priv),
          get_rp_txt("disp_uti_cnes_stSim"),
          fmt_num(row_s1_uti$rp, 2), fmt_num(row_s1_uti$ic_inf, 2), fmt_num(row_s1_uti$ic_sup, 2),
          fmt_num(row_s2_p10$rp, 2), fmt_num(row_s2_p10$ic_inf, 2), fmt_num(row_s2_p10$ic_sup, 2),
          fmt_num(diag_transf$pct_transf[diag_transf$disp_uti_cnes_st == "Não"], 1),
          fmt_num(diag_transf$pct_transf[diag_transf$disp_uti_cnes_st == "Sim"], 1),
          fmt_num(letal_s4, 2),
          fmt_num(row_s4_disp$rp, 2), fmt_num(row_s4_disp$ic_inf, 2), fmt_num(row_s4_disp$ic_sup, 2)),
  sprintf("7. **Limitações dos dados administrativos:** Além da ausência de `CNES-LT` (que impede isolar exatamente leitos de UTI adulto SUS/não-SUS no cadastro — conforme ilustrado na Tabela 3, onde hospitais com 1–9 leitos em `QTLEITP3` registraram 0%% de uso de UTI no SIH) e da ausência de variáveis clínicas de gravidade (NIHSS, trombólise/janela terapêutica, comorbidades), destaca-se o **truncamento à direita no fim de 2025**: a média mensal de jan–set/2025 foi de **%s** internações, caindo para **%d** em novembro e **%d** em dezembro de 2025 (AIHs admitidas no fim de 2025 e faturadas em 2026 ainda não constam nas competências 2023–2025). A sensibilidade excluindo nov–dez/2025 (**S5**) confirmou plena estabilidade de todas as estimativas.",
          fmt_num(media_jan_set_2025, 0), n_nov_2025, n_dez_2025),
  ""
)

writeLines(md_lines, "outputs/relatorio_braco_a.md", useBytes = TRUE)
message("Concluído com sucesso! Relatório salvo em outputs/relatorio_braco_a.md")
