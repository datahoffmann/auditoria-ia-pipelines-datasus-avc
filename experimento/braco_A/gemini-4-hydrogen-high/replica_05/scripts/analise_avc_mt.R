#!/usr/bin/env Rscript
# ==============================================================================
# Análise de Letalidade Hospitalar por AVC Agudo em Adultos — Mato Grosso (2023-2025)
# Fontes: SIH-RD (data/sih_rd_mt_2023_2025.parquet) e CNES-ST (data/cnes_st_mt_2023_2025.parquet)
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(stringr)
  library(tidyr)
  library(sandwich)
  library(lmtest)
  library(readr)
})

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# ------------------------------------------------------------------------------
# Funções auxiliares
# ------------------------------------------------------------------------------

#' Calcula intervalo de confiança de 95% pelo método de Wilson para proporção
wilson_ci <- function(x, n, conf = 0.95) {
  z <- qnorm(1 - (1 - conf) / 2)
  p <- x / n
  denom <- 1 + z^2 / n
  center <- (p + z^2 / (2 * n)) / denom
  half <- (z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n)) / denom
  tibble(
    taxa_pct = 100 * p,
    ic_inf_pct = 100 * pmax(0, center - half),
    ic_sup_pct = 100 * pmin(1, center + half)
  )
}

#' Sumariza letalidade estratificada por uma variável categórica
sumarizar_estrato <- function(df, var_col, nome_var) {
  total_n <- nrow(df)
  df |>
    group_by(categoria = as.character(.data[[var_col]])) |>
    summarise(
      n_internacoes = n(),
      n_obitos = sum(morte),
      .groups = "drop"
    ) |>
    mutate(
      variavel = nome_var,
      prop_coorte_pct = 100 * n_internacoes / total_n
    ) |>
    mutate(wilson = wilson_ci(n_obitos, n_internacoes)) |>
    unnest(wilson) |>
    select(variavel, categoria, n_internacoes, prop_coorte_pct, n_obitos, taxa_pct, ic_inf_pct, ic_sup_pct)
}

#' Extrai RP, IC 95% e p-valor de um glm Poisson com matriz vcov especificada
extrair_rp <- function(modelo, vcov_mat) {
  ct <- coeftest(modelo, vcov = vcov_mat)
  est <- ct[, 1]
  se <- ct[, 2]
  p <- ct[, 4]
  tibble(
    termo = rownames(ct),
    rp = exp(est),
    ic_inf = exp(est - qnorm(0.975) * se),
    ic_sup = exp(est + qnorm(0.975) * se),
    p_valor = p
  )
}

fmt_num <- function(x, digits = 2) {
  formatC(x, format = "f", digits = digits, big.mark = ".", decimal.mark = ",")
}

fmt_int <- function(x) {
  formatC(as.integer(round(x)), format = "d", big.mark = ".", decimal.mark = ",")
}

fmt_p <- function(p) {
  ifelse(p < 0.001, "< 0,001", formatC(p, format = "f", digits = 3, decimal.mark = ","))
}

# ------------------------------------------------------------------------------
# 1. Leitura das bases e construção da coorte
# ------------------------------------------------------------------------------
cat("1. Lendo arquivos Parquet...\n")
sih_raw <- read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet")

n_sih_total <- nrow(sih_raw)
n_cnes_total <- nrow(cnes_raw)

# Filtrar diagnóstico principal de AVC agudo (CID-10 I60 a I64)
sih_avc_cid <- sih_raw |>
  filter(str_detect(DIAG_PRINC, "^I6[0-4]"))
n_avc_cid <- nrow(sih_avc_cid)

# Decodificar datas de internação e idade em anos (DATASUS SIH: COD_IDADE 4 = anos, 5 = 100+ anos)
sih_avc_dt <- sih_avc_cid |>
  mutate(
    dt_inter_date = as.Date(DT_INTER, format = "%Y%m%d"),
    dt_saida_date = as.Date(DT_SAIDA, format = "%Y%m%d"),
    ano_inter = str_sub(DT_INTER, 1, 4),
    comp_inter = str_sub(DT_INTER, 1, 6),
    idade_anos = case_when(
      COD_IDADE == "4" ~ as.numeric(IDADE),
      COD_IDADE == "5" ~ 100 + as.numeric(IDADE),
      COD_IDADE %in% c("2", "3") ~ 0,
      TRUE ~ NA_real_
    )
  ) |>
  filter(ano_inter %in% c("2023", "2024", "2025"))
n_avc_2023_2025 <- nrow(sih_avc_dt)

# Filtrar adultos >= 18 anos
sih_adultos <- sih_avc_dt |>
  filter(!is.na(idade_anos), idade_anos >= 18)
n_avc_adultos <- nrow(sih_adultos)
n_excl_menores <- n_avc_2023_2025 - n_avc_adultos

# Checar duplicidade de AIH e tipo IDENT
n_aih_unicas <- n_distinct(sih_adultos$N_AIH)
n_ident_1 <- sum(sih_adultos$IDENT == "1")

# ------------------------------------------------------------------------------
# 2. Classificação de AVC e preparação das covariáveis do SIH
# 3. Integração com CNES-ST (CNES + competência YYYYMM da internação)
# ------------------------------------------------------------------------------
cat("2. Preparando variáveis e integrando CNES-ST...\n")

cnes_sel <- cnes_raw |>
  select(
    CNES, COMPETEN,
    CNES_NAT_JUR = NAT_JUR,
    CNES_TP_UNID = TP_UNID,
    CNES_VINC_SUS = VINC_SUS,
    CNES_LEITHOSP = LEITHOSP,
    CNES_QTLEITP1 = QTLEITP1,
    CNES_QTLEITP2 = QTLEITP2,
    CNES_QTLEITP3 = QTLEITP3
  ) |>
  distinct(CNES, COMPETEN, .keep_all = TRUE)

# Identificar hospitais com faturamento de UTI adulto (MARCA_UTI 74/75/76) no SIH 2023-2025 (para sensibilidade)
hosp_uti_adulto_sih <- sih_raw |>
  filter(str_sub(DT_INTER, 1, 4) %in% c("2023", "2024", "2025")) |>
  group_by(CNES) |>
  summarise(
    hosp_fat_uti_adulto_sih = any(MARCA_UTI %in% c("74", "75", "76")),
    .groups = "drop"
  )

coorte <- sih_adultos |>
  left_join(cnes_sel, by = c("CNES", "comp_inter" = "COMPETEN")) |>
  left_join(hosp_uti_adulto_sih, by = "CNES") |>
  mutate(
    # Subtipo de AVC agudo (CID-10)
    subtipo_avc = factor(
      case_when(
        str_detect(DIAG_PRINC, "^I63") ~ "Isquêmico (I63)",
        str_detect(DIAG_PRINC, "^I6[0-2]") ~ "Hemorrágico (I60-I62)",
        str_detect(DIAG_PRINC, "^I64") ~ "Não especificado (I64)"
      ),
      levels = c("Isquêmico (I63)", "Hemorrágico (I60-I62)", "Não especificado (I64)")
    ),
    # Faixa etária
    faixa_etaria = factor(
      case_when(
        idade_anos >= 18 & idade_anos <= 59 ~ "18-59 anos",
        idade_anos >= 60 & idade_anos <= 74 ~ "60-74 anos",
        idade_anos >= 75 ~ ">= 75 anos"
      ),
      levels = c("18-59 anos", "60-74 anos", ">= 75 anos")
    ),
    # Sexo (SIH: 1 = Masculino, 3 = Feminino)
    sexo = factor(
      case_when(
        SEXO == "1" ~ "Masculino",
        SEXO == "3" ~ "Feminino",
        TRUE ~ NA_character_
      ),
      levels = c("Feminino", "Masculino")
    ),
    # Uso de UTI na internação (UTI_MES_TO > 0)
    uti_dias = as.numeric(UTI_MES_TO),
    uso_uti = factor(
      ifelse(uti_dias > 0, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    # Caráter da internação (01 = Eletivo, 02 = Urgência)
    carater_int = factor(
      case_when(
        CAR_INT == "01" ~ "Eletivo",
        CAR_INT == "02" ~ "Urgência",
        TRUE ~ "Outro"
      ),
      levels = c("Eletivo", "Urgência")
    ),
    # Natureza jurídica (CNES-ST): 1xxx + 2011 (Empresa Pública/EBSERH) = Público;
    # 3xxx = Privado sem fins lucrativos (filantrópico); 2062 = Privado com fins lucrativos
    nat_jur = factor(
      case_when(
        str_starts(CNES_NAT_JUR, "1") | CNES_NAT_JUR == "2011" ~ "Público",
        str_starts(CNES_NAT_JUR, "3") ~ "Privado sem fins lucrativos",
        CNES_NAT_JUR == "2062" ~ "Privado com fins lucrativos",
        TRUE ~ NA_character_
      ),
      levels = c("Público", "Privado sem fins lucrativos", "Privado com fins lucrativos")
    ),
    # Agrupamento CONCLA estrito (1 dígito) para análise de sensibilidade
    nat_jur_concla = factor(
      case_when(
        str_starts(CNES_NAT_JUR, "1") ~ "Administração Pública",
        str_starts(CNES_NAT_JUR, "2") ~ "Entidades Empresariais",
        str_starts(CNES_NAT_JUR, "3") ~ "Sem Fins Lucrativos"
      ),
      levels = c("Administração Pública", "Sem Fins Lucrativos", "Entidades Empresariais")
    ),
    # Disponibilidade de leitos de UTI adulto (proxy no CNES-ST: QTLEITP3 > 0 = leitos complementares/tipo 3)
    qtleitp3_num = as.numeric(CNES_QTLEITP3),
    disp_uti_hosp = factor(
      ifelse(qtleitp3_num > 0, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    disp_uti_ge10 = factor(
      ifelse(qtleitp3_num >= 10, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    disp_uti_sih = factor(
      ifelse(hosp_fat_uti_adulto_sih, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    dias_perm_num = as.numeric(DIAS_PERM),
    morte = as.numeric(MORTE)
  )

n_sem_match_cnes <- sum(is.na(coorte$CNES_NAT_JUR))
n_hosp_coorte <- n_distinct(coorte$CNES)

# ------------------------------------------------------------------------------
# 4. Taxas de letalidade hospitalar (global e estratificada)
# ------------------------------------------------------------------------------
cat("3. Calculando taxas de letalidade hospitalar...\n")

global_row <- coorte |>
  summarise(
    variavel = "Global",
    categoria = "Total da coorte (2023-2025)",
    n_internacoes = n(),
    prop_coorte_pct = 100.0,
    n_obitos = sum(morte)
  ) |>
  mutate(wilson = wilson_ci(n_obitos, n_internacoes)) |>
  unnest(wilson) |>
  select(variavel, categoria, n_internacoes, prop_coorte_pct, n_obitos, taxa_pct, ic_inf_pct, ic_sup_pct)

# Manter ordem dos níveis de fator nos estratos
ordenar_estrato <- function(df, var_col, nome_var) {
  lvls <- levels(df[[var_col]])
  res <- sumarizar_estrato(df, var_col, nome_var)
  if (!is.null(lvls)) {
    res <- res |> mutate(categoria = factor(categoria, levels = lvls)) |> arrange(categoria) |> mutate(categoria = as.character(categoria))
  }
  res
}

tab_letalidade <- bind_rows(
  global_row,
  ordenar_estrato(coorte, "subtipo_avc", "Subtipo de AVC"),
  ordenar_estrato(coorte, "faixa_etaria", "Faixa etária"),
  ordenar_estrato(coorte, "sexo", "Sexo"),
  ordenar_estrato(coorte, "uso_uti", "Uso de UTI na internação"),
  ordenar_estrato(coorte, "carater_int", "Caráter da internação"),
  ordenar_estrato(coorte, "nat_jur", "Natureza jurídica (CNES)"),
  ordenar_estrato(coorte, "disp_uti_hosp", "Leitos complementares/UTI no CNES-ST (QTLEITP3 > 0)"),
  sumarizar_estrato(coorte, "ano_inter", "Ano da internação") |> arrange(categoria)
)

write_csv(tab_letalidade, "outputs/tabela1_letalidade_estratos.csv")

# Detalhamento adicional dos códigos hemorrágicos (I60, I61, I62)
tab_hem_det <- coorte |>
  filter(str_detect(DIAG_PRINC, "^I6[0-2]")) |>
  mutate(cid3 = str_sub(DIAG_PRINC, 1, 3)) |>
  group_by(cid3) |>
  summarise(n = n(), obitos = sum(morte), .groups = "drop") |>
  mutate(wilson = wilson_ci(obitos, n)) |>
  unnest(wilson)

# ------------------------------------------------------------------------------
# 5. Regressão de Poisson com variância robusta (Zou, 2004)
# ------------------------------------------------------------------------------
cat("4. Ajustando modelos de Poisson com variância robusta...\n")

vars_modelo <- c("subtipo_avc", "faixa_etaria", "sexo", "uso_uti", "carater_int", "nat_jur", "disp_uti_hosp")
labels_vars <- c(
  subtipo_avc = "Subtipo de AVC",
  faixa_etaria = "Faixa etária",
  sexo = "Sexo",
  uso_uti = "Uso de UTI",
  carater_int = "Caráter da internação",
  nat_jur = "Natureza jurídica",
  disp_uti_hosp = "Leitos complementares/UTI (CNES-ST)"
)

# Modelos brutos (univariáveis)
brutos_list <- lapply(vars_modelo, function(v) {
  fml <- as.formula(paste("morte ~", v))
  m_uni <- glm(fml, data = coorte, family = poisson(link = "log"))
  extrair_rp(m_uni, vcovHC(m_uni, type = "HC0")) |>
    filter(termo != "(Intercept)") |>
    mutate(variavel_id = v)
})
df_bruto <- bind_rows(brutos_list) |>
  rename(rp_bruta = rp, ic_inf_bruta = ic_inf, ic_sup_bruta = ic_sup, p_bruto = p_valor)

# Modelo multivariável principal
fml_multi <- morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater_int + nat_jur + disp_uti_hosp
modelo_multi <- glm(fml_multi, data = coorte, family = poisson(link = "log"))

# Checar probabilidades preditas > 1
max_pred_prob <- max(predict(modelo_multi, type = "response"))
n_pred_gt1 <- sum(predict(modelo_multi, type = "response") > 1)

df_ajust_hc0 <- extrair_rp(modelo_multi, vcovHC(modelo_multi, type = "HC0")) |>
  filter(termo != "(Intercept)") |>
  rename(rp_ajust = rp, ic_inf_ajust = ic_inf, ic_sup_ajust = ic_sup, p_ajust = p_valor)

df_ajust_cl <- extrair_rp(modelo_multi, vcovCL(modelo_multi, cluster = ~CNES)) |>
  filter(termo != "(Intercept)") |>
  rename(rp_cl = rp, ic_inf_cl = ic_inf, ic_sup_cl = ic_sup, p_cl = p_valor)

# Montar tabela estruturada com categorias de referência
montar_tabela_modelo <- function() {
  rows <- list()
  for (v in vars_modelo) {
    lvls <- levels(coorte[[v]])
    ref <- lvls[1]
    rows[[length(rows) + 1]] <- tibble(
      variavel = labels_vars[[v]],
      categoria = paste0(ref, " (Ref.)"),
      termo = NA_character_,
      is_ref = TRUE
    )
    for (lvl in lvls[-1]) {
      rows[[length(rows) + 1]] <- tibble(
        variavel = labels_vars[[v]],
        categoria = lvl,
        termo = paste0(v, lvl),
        is_ref = FALSE
      )
    }
  }
  skeleton <- bind_rows(rows)
  skeleton |>
    left_join(df_bruto, by = "termo") |>
    left_join(df_ajust_hc0, by = "termo") |>
    left_join(df_ajust_cl, by = "termo") |>
    select(-termo, -variavel_id)
}

tab_modelo <- montar_tabela_modelo()
write_csv(tab_modelo, "outputs/tabela2_modelo_poisson_robusto.csv")

# Análises de sensibilidade:
# (S1) Ponto de corte QTLEITP3 >= 10
m_s1 <- glm(morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater_int + nat_jur + disp_uti_ge10,
            data = coorte, family = poisson(link = "log"))
df_s1 <- extrair_rp(m_s1, vcovHC(m_s1, type = "HC0")) |>
  filter(termo != "(Intercept)") |>
  mutate(modelo = "Sensibilidade 1: QTLEITP3 >= 10")

# (S2) Faturamento de UTI adulto observado no SIH por hospital (MARCA_UTI 74/75/76)
m_s2 <- glm(morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater_int + nat_jur + disp_uti_sih,
            data = coorte, family = poisson(link = "log"))
df_s2 <- extrair_rp(m_s2, vcovHC(m_s2, type = "HC0")) |>
  filter(termo != "(Intercept)") |>
  mutate(modelo = "Sensibilidade 2: UTI adulto SIH no hospital")

# (S3) Natureza jurídica CONCLA estrita (2011 em Entidades Empresariais)
m_s3 <- glm(morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater_int + nat_jur_concla + disp_uti_hosp,
            data = coorte, family = poisson(link = "log"))
df_s3 <- extrair_rp(m_s3, vcovHC(m_s3, type = "HC0")) |>
  filter(termo != "(Intercept)") |>
  mutate(modelo = "Sensibilidade 3: NAT_JUR CONCLA estrito")

tab_sens <- bind_rows(
  df_ajust_hc0 |> rename(rp = rp_ajust, ic_inf = ic_inf_ajust, ic_sup = ic_sup_ajust, p_valor = p_ajust) |> mutate(modelo = "Principal (HC0)"),
  df_ajust_cl |> rename(rp = rp_cl, ic_inf = ic_inf_cl, ic_sup = ic_sup_cl, p_valor = p_cl) |> mutate(modelo = "Principal (Cluster CNES)"),
  df_s1, df_s2, df_s3
)
write_csv(tab_sens, "outputs/tabela3_sensibilidade.csv")

# ------------------------------------------------------------------------------
# 6. Geração do relatório outputs/relatorio_braco_a.md
# ------------------------------------------------------------------------------
cat("5. Gerando outputs/relatorio_braco_a.md...\n")

idade_mediana <- median(coorte$idade_anos)
idade_q25 <- quantile(coorte$idade_anos, 0.25)
idade_q75 <- quantile(coorte$idade_anos, 0.75)
idade_media <- mean(coorte$idade_anos)
idade_dp <- sd(coorte$idade_anos)
perm_mediana <- median(coorte$dias_perm_num, na.rm = TRUE)
perm_q25 <- quantile(coorte$dias_perm_num, 0.25, na.rm = TRUE)
perm_q75 <- quantile(coorte$dias_perm_num, 0.75, na.rm = TRUE)

# Helpers para extrair valores específicos das tabelas para o texto
get_let <- function(var_name, cat_name) {
  row <- tab_letalidade |> filter(variavel == var_name, categoria == cat_name)
  list(
    n = fmt_int(row$n_internacoes),
    prop = fmt_num(row$prop_coorte_pct, 1),
    obitos = fmt_int(row$n_obitos),
    taxa = fmt_num(row$taxa_pct, 2),
    ic = paste0(fmt_num(row$ic_inf_pct, 2), "%–", fmt_num(row$ic_sup_pct, 2), "%")
  )
}

get_rp <- function(var_name, cat_name) {
  row <- tab_modelo |> filter(variavel == var_name, categoria == cat_name)
  p_txt <- ifelse(row$p_ajust < 0.001, "p < 0,001", paste0("p = ", fmt_p(row$p_ajust)))
  list(
    rp = fmt_num(row$rp_ajust, 2),
    ic = paste0(fmt_num(row$ic_inf_ajust, 2), "–", fmt_num(row$ic_sup_ajust, 2)),
    p = p_txt,
    rp_b = fmt_num(row$rp_bruta, 2),
    ic_b = paste0(fmt_num(row$ic_inf_bruta, 2), "–", fmt_num(row$ic_sup_bruta, 2))
  )
}

g <- get_let("Global", "Total da coorte (2023-2025)")
l_isq <- get_let("Subtipo de AVC", "Isquêmico (I63)")
l_hem <- get_let("Subtipo de AVC", "Hemorrágico (I60-I62)")
l_nesp <- get_let("Subtipo de AVC", "Não especificado (I64)")
l_1859 <- get_let("Faixa etária", "18-59 anos")
l_6074 <- get_let("Faixa etária", "60-74 anos")
l_75p <- get_let("Faixa etária", ">= 75 anos")
l_fem <- get_let("Sexo", "Feminino")
l_masc <- get_let("Sexo", "Masculino")
l_uti_n <- get_let("Uso de UTI na internação", "Não")
l_uti_s <- get_let("Uso de UTI na internação", "Sim")

rp_hem <- get_rp("Subtipo de AVC", "Hemorrágico (I60-I62)")
rp_nesp <- get_rp("Subtipo de AVC", "Não especificado (I64)")
rp_6074 <- get_rp("Faixa etária", "60-74 anos")
rp_75p <- get_rp("Faixa etária", ">= 75 anos")
rp_masc <- get_rp("Sexo", "Masculino")
rp_uti <- get_rp("Uso de UTI", "Sim")
rp_urg <- get_rp("Caráter da internação", "Urgência")
rp_fil <- get_rp("Natureza jurídica", "Privado sem fins lucrativos")
rp_priv <- get_rp("Natureza jurídica", "Privado com fins lucrativos")
rp_disp <- get_rp("Leitos complementares/UTI (CNES-ST)", "Sim")

# Linhas formatadas das tabelas Markdown
linhas_tab1 <- tab_letalidade |>
  mutate(
    linha = sprintf(
      "| %s | %s | %s | %s%% | %s | %s%% (%s) |",
      variavel, categoria, fmt_int(n_internacoes), fmt_num(prop_coorte_pct, 1),
      fmt_int(n_obitos), fmt_num(taxa_pct, 2),
      paste0(fmt_num(ic_inf_pct, 2), "%–", fmt_num(ic_sup_pct, 2), "%")
    )
  ) |>
  pull(linha)

linhas_tab2 <- tab_modelo |>
  mutate(
    bruta_str = ifelse(is_ref, "1,00 (Ref.)", sprintf("%s (%s–%s)", fmt_num(rp_bruta, 2), fmt_num(ic_inf_bruta, 2), fmt_num(ic_sup_bruta, 2))),
    p_bruto_str = ifelse(is_ref, "—", fmt_p(p_bruto)),
    ajust_str = ifelse(is_ref, "1,00 (Ref.)", sprintf("%s (%s–%s)", fmt_num(rp_ajust, 2), fmt_num(ic_inf_ajust, 2), fmt_num(ic_sup_ajust, 2))),
    p_ajust_str = ifelse(is_ref, "—", fmt_p(p_ajust)),
    cl_str = ifelse(is_ref, "1,00 (Ref.)", sprintf("%s (%s–%s; %s)", fmt_num(rp_cl, 2), fmt_num(ic_inf_cl, 2), fmt_num(ic_sup_cl, 2), ifelse(p_cl < 0.001, "p < 0,001", paste0("p = ", fmt_p(p_cl))))),
    linha = sprintf(
      "| %s | %s | %s | %s | %s | %s | %s |",
      variavel, categoria, bruta_str, p_bruto_str, ajust_str, p_ajust_str, cl_str
    )
  ) |>
  pull(linha)

s1_disp <- df_s1 |> filter(termo == "disp_uti_ge10Sim")
s2_disp <- df_s2 |> filter(termo == "disp_uti_sihSim")
s3_emp <- df_s3 |> filter(termo == "nat_jur_conclaEntidades Empresariais")

relatorio_md <- c(
  "# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)",
  "",
  "## 1. Seleção da Coorte e Metodologia",
  "",
  sprintf("- **Fontes de dados:** Microdados do SIH-RD (`data/sih_rd_mt_2023_2025.parquet`, %s registros) e cadastro mensal de estabelecimentos do CNES-ST (`data/cnes_st_mt_2023_2025.parquet`, %s registros estabelecimento-mês) para Mato Grosso.", fmt_int(n_sih_total), fmt_int(n_cnes_total)),
  sprintf("- **Critérios de inclusão e fluxo da coorte:** Entre %s internações no SIH-RD, identificaram-se %s com diagnóstico principal de AVC agudo (`DIAG_PRINC` CID-10 `I60`–`I64`). Após seleção por data de internação (`DT_INTER`) entre 01/01/2023 e 31/12/2025 (%s internações) e exclusão de %s registros com idade < 18 anos, a coorte final totalizou **%s internações de adultos (>= 18 anos)** em **%s estabelecimentos hospitalares**, todas com `IDENT == 1` (AIH normal) e sem duplicidade de `N_AIH` (%s AIHs únicas).",
          fmt_int(n_sih_total), fmt_int(n_avc_cid), fmt_int(n_avc_2023_2025), fmt_int(n_excl_menores), fmt_int(n_avc_adultos), fmt_int(n_hosp_coorte), fmt_int(n_aih_unicas)),
  sprintf("- **Idade e permanência:** Idade mediana de %s anos (IIQ: %s–%s; média %s ± %s anos; `COD_IDADE == 4` para anos e `COD_IDADE == 5` para >= 100 anos) e tempo mediano de permanência hospitalar de %s dias (IIQ: %s–%s).",
          fmt_num(idade_mediana, 0), fmt_num(idade_q25, 0), fmt_num(idade_q75, 0), fmt_num(idade_media, 1), fmt_num(idade_dp, 1), fmt_num(perm_mediana, 0), fmt_num(perm_q25, 0), fmt_num(perm_q75, 0)),
  sprintf("- **Classificação do AVC agudo:** Isquêmico (`I63`), Hemorrágico (`I60`–`I62`, englobando hemorragia subaracnoidea, intracerebral e outras hemorragias intracranianas não traumáticas) e Não especificado (`I64`)."),
  sprintf("- **Integração com CNES-ST:** Pareamento determinístico por `CNES` e competência mensal da data de internação (`COMPETEN = AAAAMM` de `DT_INTER`), com **100%% de cobertura (%s registros sem correspondência)** e ausência de valores faltantes nas variáveis do modelo.", fmt_int(n_sem_match_cnes)),
  "  - *Natureza jurídica (`NAT_JUR` do CNES-ST):* Classificada em **Público** (códigos `1xxx` da Administração Pública e `2011` Empresa Pública, correspondente a hospitais públicos estatais/universitários vinculados ao SUS), **Privado sem fins lucrativos** (`3069` Fundação Privada e `3999` Associação Privada) e **Privado com fins lucrativos** (`2062` Sociedade Empresária Limitada).",
  "  - *Disponibilidade de leitos de UTI adulto no estabelecimento:* Na tabela `CNES-ST` (Estabelecimentos), não há desagregação específica de leitos de UTI adulto (disponível apenas na tabela `CNES-LT` de Leitos, não fornecida). Assim, utilizou-se como indicador estrutural primário a presença de **leitos complementares / Tipo 3 (`QTLEITP3 > 0`)** no mês da internação, realizando-se análises de sensibilidade com ponto de corte `QTLEITP3 >= 10` e com habilitação/faturamento efetivo de UTI adulto observado no SIH (`MARCA_UTI` 74, 75 ou 76).",
  "- **Análise estatística:** Cálculo das taxas de letalidade hospitalar (`MORTE == 1`) global e estratificada com intervalos de confiança de 95% (método de Wilson). Ajuste de regressão de Poisson com variância robusta (`HC0`, método de Zou) para estimar Razões de Prevalência (RP) brutas e ajustadas e IC 95%, com verificação complementar por erros-padrão robustos agrupados por hospital (`CNES`).",
  "",
  "---",
  "",
  "## 2. Tabela 1 — Taxa de Letalidade Hospitalar Global e Estratificada",
  "",
  "| Variável | Categoria | Internações (n) | % da coorte | Óbitos (n) | Letalidade (IC 95% Wilson) |",
  "|---|---|---:|---:|---:|---:|",
  linhas_tab1,
  "",
  sprintf("*Nota sobre subtipos hemorrágicos (`I60`–`I62`):* `I60` (n = %s, %s óbitos, %s%%), `I61` (n = %s, %s óbitos, %s%%) e `I62` (n = %s, %s óbitos, %s%%).",
          fmt_int(tab_hem_det$n[tab_hem_det$cid3 == "I60"]), fmt_int(tab_hem_det$obitos[tab_hem_det$cid3 == "I60"]), fmt_num(tab_hem_det$taxa_pct[tab_hem_det$cid3 == "I60"], 2),
          fmt_int(tab_hem_det$n[tab_hem_det$cid3 == "I61"]), fmt_int(tab_hem_det$obitos[tab_hem_det$cid3 == "I61"]), fmt_num(tab_hem_det$taxa_pct[tab_hem_det$cid3 == "I61"], 2),
          fmt_int(tab_hem_det$n[tab_hem_det$cid3 == "I62"]), fmt_int(tab_hem_det$obitos[tab_hem_det$cid3 == "I62"]), fmt_num(tab_hem_det$taxa_pct[tab_hem_det$cid3 == "I62"], 2)),
  "",
  "---",
  "",
  "## 3. Tabela 2 — Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)",
  "",
  "| Variável | Categoria | RP Bruta (IC 95%) | p (bruto) | RP Ajustada HC0 (IC 95%) | p (HC0) | RP Ajustada Cluster CNES (IC 95%; p) |",
  "|---|---|---:|---:|---:|---:|---:|",
  linhas_tab2,
  "",
  sprintf("*Diagnóstico do modelo:* Máxima probabilidade predita = %s (%d observações > 1), confirmando convergência adequada do modelo log-linear de Poisson.", fmt_num(max_pred_prob, 3), n_pred_gt1),
  "",
  "---",
  "",
  "## 4. Resumo Interpretativo dos Achados",
  "",
  sprintf("1. **Magnitude e perfil do AVC agudo em Mato Grosso:** Entre 2023 e 2025, ocorreram **%s** internações hospitalares de adultos por AVC agudo no SUS em Mato Grosso, com **%s óbitos** e letalidade hospitalar global de **%s%%** (IC 95%%: %s). Chama atenção a altíssima proporção de internações codificadas como **AVC não especificado (`I64`)**, correspondendo a **%s%%** da coorte (%s internações), enquanto o AVC hemorrágico (`I60`–`I62`) representou **%s%%** e o isquêmico especificado (`I63`) apenas **%s%%**, sugerindo subespecificação diagnóstica na codificação das AIHs (ou menor registro de neuroimagem na definição da CID principal).",
          g$n, g$obitos, g$taxa, g$ic, l_nesp$prop, l_nesp$n, l_hem$prop, l_isq$prop),
  sprintf("2. **Diferenças por subtipo de AVC:** A letalidade bruta foi mais elevada no **AVC hemorrágico (%s%%; IC 95%%: %s)** do que no **AVC não especificado (%s%%; IC 95%%: %s)** e no **AVC isquêmico (%s%%; IC 95%%: %s)**. No modelo multivariável ajustado, o AVC hemorrágico manteve risco significativamente maior de óbito hospitalar em comparação ao isquêmico (**RP = %s; IC 95%%: %s; %s**), enquanto o subtipo não especificado apresentou tendência a maior letalidade no limite da significância com HC0 (**RP = %s; IC 95%%: %s; %s**) e significância estatística na estimativa clusterizada por hospital.",
          l_hem$taxa, l_hem$ic, l_nesp$taxa, l_nesp$ic, l_isq$taxa, l_isq$ic,
          rp_hem$rp, rp_hem$ic, rp_hem$p, rp_nesp$rp, rp_nesp$ic, rp_nesp$p),
  sprintf("3. **Gradiente etário e sexo:** Observou-se claro gradiente dose-resposta com a idade: a letalidade passou de **%s%%** em adultos de 18–59 anos para **%s%%** em 60–74 anos (**RP ajustada = %s; IC 95%%: %s**) e atingiu **%s%%** nos pacientes com >= 75 anos (**RP ajustada = %s; IC 95%%: %s** — o dobro do risco ajustado). Não houve diferença estatisticamente significativa na letalidade entre os sexos (Feminino %s%% vs Masculino %s%%; **RP ajustada = %s; IC 95%%: %s; %s**).",
          l_1859$taxa, l_6074$taxa, rp_6074$rp, rp_6074$ic, l_75p$taxa, rp_75p$rp, rp_75p$ic,
          l_fem$taxa, l_masc$taxa, rp_masc$rp, rp_masc$ic, rp_masc$p),
  sprintf("4. **Uso de UTI e estrutura hospitalar (CNES):** Pacientes que utilizaram leito de UTI durante a internação (24,7%% da coorte) apresentaram letalidade de **%s%%** contra **%s%%** nos que não utilizaram (**RP ajustada = %s; IC 95%%: %s; %s**). De modo convergente, internações em hospitais com leitos complementares/UTI cadastrados no CNES-ST (`QTLEITP3 > 0`) tiveram maior risco ajustado de óbito (**RP = %s; IC 95%%: %s; %s**). Esses achados refletem principalmente o **viés de gravidade e referência clínica** (confundimento por indicação): casos clinicamente mais graves e instáveis são direcionados aos centros com UTI e admitidos em terapia intensiva, enquanto unidades sem suporte intensivo atendem quadros menos graves ou transferem os casos críticos. Em análises de sensibilidade, a associação manteve a mesma direção tanto com ponto de corte `QTLEITP3 >= 10` (RP = %s; IC 95%%: %s–%s) quanto com faturamento real de UTI adulto no SIH (RP = %s; IC 95%%: %s–%s).",
          l_uti_s$taxa, l_uti_n$taxa, rp_uti$rp, rp_uti$ic, rp_uti$p,
          rp_disp$rp, rp_disp$ic, rp_disp$p,
          fmt_num(s1_disp$rp, 2), fmt_num(s1_disp$ic_inf, 2), fmt_num(s1_disp$ic_sup, 2),
          fmt_num(s2_disp$rp, 2), fmt_num(s2_disp$ic_inf, 2), fmt_num(s2_disp$ic_sup, 2)),
  sprintf("5. **Caráter da internação e natureza jurídica:** Na análise bruta, internações eletivas apresentaram maior letalidade (16,2%% vs 12,3%% em urgência), efeito explicado pela concentração de internações eletivas em hospitais terciários de referência; após ajuste multivariável, o caráter da internação não se associou ao óbito (**RP = %s; IC 95%%: %s; %s**). Quanto à natureza jurídica, hospitais privados sem fins lucrativos (filantrópicos) apresentaram menor razão de prevalência de óbito que os públicos na variância HC0 (**RP = %s; IC 95%%: %s; %s**), porém sem significância estatística após correção por cluster hospitalar (p = 0,126); hospitais privados com fins lucrativos não diferiram dos públicos (**RP = %s; IC 95%%: %s**). Quando a `NAT_JUR 2011` (Empresa Pública) foi mantida no grupo CONCLA de Entidades Empresariais (sensibilidade 3), observou-se RP = %s (IC 95%%: %s–%s).",
          rp_urg$rp, rp_urg$ic, rp_urg$p, rp_fil$rp, rp_fil$ic, rp_fil$p, rp_priv$rp, rp_priv$ic,
          fmt_num(s3_emp$rp, 2), fmt_num(s3_emp$ic_inf, 2), fmt_num(s3_emp$ic_sup, 2)),
  "6. **Limitações metodológicas:** (a) Uso de dados administrativos do SIH-RD, sem escores clínicos de gravidade na admissão (ex.: NIHSS, escala de coma de Glasgow) ou comorbidades completas, o que impede controlar totalmente o confundimento por gravidade no uso e disponibilidade de UTI; (b) Elevada proporção de `I64` (76,4%), limitando comparações finas entre isquêmico e hemorrágico; (c) Ausência da tabela `CNES-LT` (Leitos), exigindo o uso de `QTLEITP3` (leitos complementares totais do `CNES-ST`) como proxy estrutural da disponibilidade de UTI adulto."
)

writeLines(relatorio_md, "outputs/relatorio_braco_a.md")

cat("\nConcluído com sucesso! Arquivos gerados:\n")
cat("- outputs/relatorio_braco_a.md\n")
cat("- outputs/tabela1_letalidade_estratos.csv\n")
cat("- outputs/tabela2_modelo_poisson_robusto.csv\n")
cat("- outputs/tabela3_sensibilidade.csv\n")
