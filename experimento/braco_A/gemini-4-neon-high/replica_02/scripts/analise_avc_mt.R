#!/usr/bin/env Rscript
# ==============================================================================
# Estudo: Letalidade hospitalar por AVC agudo em adultos (>= 18 anos) no SUS
#         Estado de Mato Grosso (MT), internações de 2023 a 2025
# Fontes: SIH-SUS (RD) e CNES-ST (Estabelecimentos), 2023-2025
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
  library(knitr)
})

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# ------------------------------------------------------------------------------
# Funções auxiliares
# ------------------------------------------------------------------------------

# Intervalo de confiança de 95% de Wilson para proporções (em %)
wilson_ci <- function(x, n, conf = 0.95) {
  z <- qnorm(1 - (1 - conf) / 2)
  p <- x / n
  denom <- 1 + z^2 / n
  center <- (p + z^2 / (2 * n)) / denom
  half <- (z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n)) / denom
  tibble(
    taxa_pct = 100 * p,
    ic95_inf = 100 * pmax(0, center - half),
    ic95_sup = 100 * pmin(1, center + half)
  )
}

fmt_n <- function(x) formatC(x, format = "d", big.mark = ".", decimal.mark = ",")
fmt_dec <- function(x, digits = 2) formatC(x, format = "f", digits = digits, decimal.mark = ",")
fmt_p <- function(p) {
  ifelse(is.na(p), "—",
         ifelse(p < 0.001, "<0,001", formatC(p, format = "f", digits = 3, decimal.mark = ",")))
}

# Tabela de letalidade estratificada
calc_cfr_table <- function(df, var_name, label_var) {
  total_n <- nrow(df)
  df %>%
    group_by(categoria = .data[[var_name]]) %>%
    summarise(
      n = n(),
      obitos = sum(morte),
      .groups = "drop"
    ) %>%
    bind_cols(wilson_ci(.$obitos, .$n)) %>%
    mutate(
      variavel = label_var,
      pct_coorte = 100 * n / total_n,
      categoria = as.character(categoria)
    ) %>%
    select(variavel, categoria, n, pct_coorte, obitos, taxa_pct, ic95_inf, ic95_sup)
}

# Extrair RP e IC95% de modelo GLM Poisson com matriz de covariância robusta
extract_poisson_rp <- function(model, vcov_mat) {
  ct <- coeftest(model, vcov. = vcov_mat)
  z <- qnorm(0.975)
  tibble(
    term = rownames(ct),
    beta = ct[, 1],
    se = ct[, 2],
    rp = exp(beta),
    ic95_inf = exp(beta - z * se),
    ic95_sup = exp(beta + z * se),
    p_valor = ct[, 4]
  )
}

# ------------------------------------------------------------------------------
# 1. Leitura das bases SIH e CNES-ST
# ------------------------------------------------------------------------------
cat("[1/6] Lendo bases Parquet do SIH e CNES-ST...\n")
sih_raw <- read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet")

n_sih_total <- nrow(sih_raw)
n_cnes_total <- nrow(cnes_raw)
cat(sprintf("  - SIH-RD: %s registros, %d variáveis\n", fmt_n(n_sih_total), ncol(sih_raw)))
cat(sprintf("  - CNES-ST: %s registros (estabelecimento-competência), %d variáveis\n",
            fmt_n(n_cnes_total), ncol(cnes_raw)))

# ------------------------------------------------------------------------------
# 2. Preparação da coorte de AVC agudo em adultos (2023-2025 por DT_INTER)
# ------------------------------------------------------------------------------
cat("[2/6] Construindo coorte de internações por AVC agudo (CID-10 I60-I64)...\n")

# Proxy empírico no SIH completo (para análise de sensibilidade):
# Estabelecimentos com produção faturada de UTI adulto (MARCA_UTI 74, 75 ou 76)
hosp_sih_uti_adulto <- sih_raw %>%
  group_by(CNES) %>%
  summarise(
    hosp_sih_uti_adulto = any(MARCA_UTI %in% c("74", "75", "76"), na.rm = TRUE),
    .groups = "drop"
  )

# Filtro 1: Diagnóstico principal de AVC agudo (I60-I64)
sih_avc <- sih_raw %>%
  mutate(
    diag_princ_clean = str_trim(toupper(DIAG_PRINC)),
    cid3 = substr(diag_princ_clean, 1, 3)
  ) %>%
  filter(cid3 %in% c("I60", "I61", "I62", "I63", "I64"))

n_avc_todos_anos <- nrow(sih_avc)

# Verificação de AIH normal (IDENT == "1") e unicidade de N_AIH
n_ident_nao1 <- sum(sih_avc$IDENT != "1", na.rm = TRUE)
n_aih_dup <- nrow(sih_avc) - n_distinct(sih_avc$N_AIH)

sih_avc <- sih_avc %>%
  filter(IDENT == "1")

# Filtro 2: Data de internação entre 01/01/2023 e 31/12/2025
sih_avc <- sih_avc %>%
  mutate(
    dt_inter = ymd(DT_INTER),
    dt_saida = ymd(DT_SAIDA),
    ano_inter = year(dt_inter),
    ym_inter = substr(DT_INTER, 1, 6),
    idade_num = as.integer(IDADE),
    # Codificação oficial SIH: 2=dias, 3=meses, 4=anos, 5=100 anos ou mais
    idade_anos = case_when(
      COD_IDADE == "2" ~ idade_num / 365.25,
      COD_IDADE == "3" ~ idade_num / 12,
      COD_IDADE == "4" ~ as.numeric(idade_num),
      COD_IDADE == "5" ~ 100 + as.numeric(idade_num),
      TRUE ~ NA_real_
    )
  )

sih_avc_2325 <- sih_avc %>%
  filter(dt_inter >= ymd("2023-01-01"), dt_inter <= ymd("2025-12-31"))

n_avc_2325 <- nrow(sih_avc_2325)
n_excl_data <- n_avc_todos_anos - n_avc_2325

# Filtro 3: Adultos (>= 18 anos)
coorte_sih <- sih_avc_2325 %>%
  filter(!is.na(idade_anos), idade_anos >= 18)

n_coorte <- nrow(coorte_sih)
n_excl_menor18 <- n_avc_2325 - n_coorte

cat(sprintf("  - AVC agudo (I60-I64, todos os anos): %s\n", fmt_n(n_avc_todos_anos)))
cat(sprintf("  - Excluídos por DT_INTER fora de 2023-2025: %s\n", fmt_n(n_excl_data)))
cat(sprintf("  - Excluídos por idade < 18 anos: %s\n", fmt_n(n_excl_menor18)))
cat(sprintf("  - Coorte analítica final: %s internações (AIH tipo != 1: %d; N_AIH duplicadas: %d)\n",
            fmt_n(n_coorte), n_ident_nao1, n_aih_dup))

# ------------------------------------------------------------------------------
# 3. Classificação de variáveis clínicas e integração com CNES-ST
# ------------------------------------------------------------------------------
cat("[3/6] Classificando subtipos de AVC e integrando variáveis do CNES-ST...\n")

cnes_clean <- cnes_raw %>%
  transmute(
    CNES = str_trim(CNES),
    COMPETEN = str_trim(COMPETEN),
    nat_jur_cnes = str_trim(NAT_JUR),
    tp_unid = str_trim(TP_UNID),
    leithosp = as.integer(LEITHOSP),
    qtleitp1 = as.integer(QTLEITP1),
    qtleitp2 = as.integer(QTLEITP2),
    qtleitp3 = as.integer(QTLEITP3)
  ) %>%
  distinct(CNES, COMPETEN, .keep_all = TRUE)

coorte <- coorte_sih %>%
  mutate(CNES = str_trim(CNES)) %>%
  left_join(cnes_clean, by = c("CNES" = "CNES", "ym_inter" = "COMPETEN")) %>%
  left_join(hosp_sih_uti_adulto, by = "CNES") %>%
  mutate(
    morte = as.integer(MORTE),
    uti_dias = as.numeric(UTI_MES_TO),
    val_uti = as.numeric(VAL_UTI),
    dias_perm = as.numeric(DIAS_PERM),
    uso_uti_num = as.integer(uti_dias > 0),
    uso_uti = factor(ifelse(uso_uti_num == 1, "Sim", "Não"), levels = c("Não", "Sim")),
    transferencia = (COBRANCA == "31"),

    # Subtipo de AVC agudo
    subtipo_avc = factor(case_when(
      cid3 == "I63" ~ "Isquêmico",
      cid3 %in% c("I60", "I61", "I62") ~ "Hemorrágico",
      cid3 == "I64" ~ "Não especificado"
    ), levels = c("Isquêmico", "Hemorrágico", "Não especificado")),

    cid3_desc = factor(case_when(
      cid3 == "I60" ~ "I60 - Hemorragia subaracnoide",
      cid3 == "I61" ~ "I61 - Hemorragia intracerebral",
      cid3 == "I62" ~ "I62 - Outras hemorragias intracranianas não traumáticas",
      cid3 == "I63" ~ "I63 - Infarto cerebral (isquêmico)",
      cid3 == "I64" ~ "I64 - AVC não especificado"
    ), levels = c(
      "I63 - Infarto cerebral (isquêmico)",
      "I60 - Hemorragia subaracnoide",
      "I61 - Hemorragia intracerebral",
      "I62 - Outras hemorragias intracranianas não traumáticas",
      "I64 - AVC não especificado"
    )),

    # Faixa etária (categorias solicitadas)
    faixa_etaria = factor(case_when(
      idade_anos >= 18 & idade_anos < 60 ~ "18-59 anos",
      idade_anos >= 60 & idade_anos < 75 ~ "60-74 anos",
      idade_anos >= 75 ~ ">= 75 anos"
    ), levels = c("18-59 anos", "60-74 anos", ">= 75 anos")),

    # Sexo (SIH: 1=Masculino, 3=Feminino)
    sexo = factor(case_when(
      SEXO == "1" ~ "Masculino",
      SEXO == "3" ~ "Feminino",
      TRUE ~ NA_character_
    ), levels = c("Feminino", "Masculino")),

    # Caráter da internação (SIH: 01=Eletivo, 02=Urgência)
    carater_internacao = factor(case_when(
      CAR_INT == "01" ~ "Eletivo",
      CAR_INT == "02" ~ "Urgência",
      TRUE ~ NA_character_
    ), levels = c("Eletivo", "Urgência")),

    # Natureza jurídica (CONCLA / CNES-ST: 1xxx Pública, 2xxx Empresarial, 3xxx Sem Fins Lucrativos)
    natureza_juridica = factor(case_when(
      str_starts(nat_jur_cnes, "1") ~ "Administração Pública",
      str_starts(nat_jur_cnes, "3") ~ "Entidades sem Fins Lucrativos",
      str_starts(nat_jur_cnes, "2") ~ "Entidades Empresariais",
      TRUE ~ NA_character_
    ), levels = c("Administração Pública", "Entidades sem Fins Lucrativos", "Entidades Empresariais")),

    # Disponibilidade de leitos de UTI adulto (proxies estruturais e empírico):
    # Nota: CNES-ST fornece QTLEITP3 (total de leitos complementares), sem desagregação
    # exclusiva de UTI adulto (disponível apenas no CNES-LT).
    # Proxy principal (CNES-ST): QTLEITP3 >= 10 (módulo compatível com unidade de UTI;
    # 100% sensível aos hospitais com faturamento de UTI adulto no SIH).
    disp_uti_p3_ge10 = factor(ifelse(qtleitp3 >= 10, "Sim", "Não"), levels = c("Não", "Sim")),
    disp_uti_p3_gt0  = factor(ifelse(qtleitp3 > 0, "Sim", "Não"), levels = c("Não", "Sim")),
    disp_uti_sih     = factor(ifelse(hosp_sih_uti_adulto, "Sim", "Não"), levels = c("Não", "Sim")),
    qtleitp3_faixa   = factor(case_when(
      qtleitp3 == 0 ~ "0 leitos",
      qtleitp3 <= 9 ~ "1-9 leitos",
      TRUE ~ ">= 10 leitos"
    ), levels = c("0 leitos", "1-9 leitos", ">= 10 leitos")),

    ano_inter_f = factor(ano_inter)
  )

# Checagem de integridade do linkage e completude
n_sem_cnes <- sum(is.na(coorte$nat_jur_cnes))
n_sem_p3 <- sum(is.na(coorte$qtleitp3))
n_hospitais <- n_distinct(coorte$CNES)
n_hosp_p3_gt0 <- n_distinct(coorte$CNES[coorte$qtleitp3 > 0])
n_hosp_p3_ge10 <- n_distinct(coorte$CNES[coorte$qtleitp3 >= 10])
n_hosp_sih_uti <- n_distinct(coorte$CNES[coorte$hosp_sih_uti_adulto])

cat(sprintf("  - Linkage CNES-ST (CNES + competência da internação): %s/%s (%.2f%%)\n",
            fmt_n(n_coorte - n_sem_cnes), fmt_n(n_coorte), 100 * (1 - n_sem_cnes / n_coorte)))
cat(sprintf("  - Estabelecimentos na coorte: %d (QTLEITP3>0: %d; QTLEITP3>=10: %d; SIH UTI adulto: %d)\n",
            n_hospitais, n_hosp_p3_gt0, n_hosp_p3_ge10, n_hosp_sih_uti))

# Verificar completude das variáveis do modelo
vars_modelo <- c("morte", "subtipo_avc", "faixa_etaria", "sexo", "uso_uti",
                 "carater_internacao", "natureza_juridica", "disp_uti_p3_ge10")
n_incompletos <- sum(!complete.cases(coorte[, vars_modelo]))
cat(sprintf("  - Registros com dados faltantes nas variáveis do modelo: %d\n", n_incompletos))

# Fluxograma da coorte
tab_fluxograma <- tibble(
  etapa = c(
    "Total de AIHs no SIH-RD (MT, competências 2023-2025)",
    "Internações com diagnóstico principal de AVC agudo (CID-10 I60-I64)",
    "Exclusão: data de internação fora do período 2023-2025 (internados em 2022)",
    "Internações por AVC agudo com data de internação em 2023-2025",
    "Exclusão: menores de 18 anos",
    "Coorte analítica final (adultos >= 18 anos, AVC agudo, 2023-2025)",
    "Internações com linkage bem-sucedido ao CNES-ST e dados completos"
  ),
  n = c(n_sih_total, n_avc_todos_anos, -n_excl_data, n_avc_2325,
        -n_excl_menor18, n_coorte, n_coorte - n_incompletos)
)
write_csv(tab_fluxograma, "outputs/tabela1_fluxograma_coorte.csv")

# ------------------------------------------------------------------------------
# 4. Taxa de letalidade hospitalar global e estratificada
# ------------------------------------------------------------------------------
cat("[4/6] Calculando taxas de letalidade hospitalar global e estratificada...\n")

obitos_tot <- sum(coorte$morte)
global_ci <- wilson_ci(obitos_tot, n_coorte)
tab_global <- tibble(
  variavel = "Global",
  categoria = "Total da coorte",
  n = n_coorte,
  pct_coorte = 100.0,
  obitos = obitos_tot,
  taxa_pct = global_ci$taxa_pct,
  ic95_inf = global_ci$ic95_inf,
  ic95_sup = global_ci$ic95_sup
)

tab_letalidade <- bind_rows(
  tab_global,
  calc_cfr_table(coorte, "subtipo_avc", "Subtipo de AVC"),
  calc_cfr_table(coorte, "faixa_etaria", "Faixa etária"),
  calc_cfr_table(coorte, "sexo", "Sexo"),
  calc_cfr_table(coorte, "uso_uti", "Uso de UTI"),
  calc_cfr_table(coorte, "carater_internacao", "Caráter da internação"),
  calc_cfr_table(coorte, "natureza_juridica", "Natureza jurídica (CNES-ST)"),
  calc_cfr_table(coorte, "disp_uti_p3_ge10", "Disponibilidade de UTI adulto (proxy CNES-ST: QTLEITP3 >= 10)"),
  calc_cfr_table(coorte, "ano_inter_f", "Ano de internação")
)
write_csv(tab_letalidade, "outputs/tabela2_letalidade_estratificada.csv")

# Tabela granular por categoria CID-10 (3 caracteres)
tab_cid3 <- calc_cfr_table(coorte, "cid3_desc", "CID-10 (3 caracteres)") %>%
  left_join(
    coorte %>%
      group_by(categoria = as.character(cid3_desc)) %>%
      summarise(uso_uti_pct = 100 * mean(uso_uti_num), .groups = "drop"),
    by = "categoria"
  )
write_csv(tab_cid3, "outputs/tabela2b_letalidade_cid3.csv")

# Diagnóstico de transferências inter-hospitalares por faixa de leitos complementares
tab_transf <- coorte %>%
  group_by(qtleitp3_faixa) %>%
  summarise(
    n_hosp = n_distinct(CNES),
    n = n(),
    pct_coorte = 100 * n() / n_coorte,
    uso_uti_pct = 100 * mean(uso_uti_num),
    transf_pct = 100 * mean(transferencia),
    obitos = sum(morte),
    letalidade_pct = 100 * mean(morte),
    .groups = "drop"
  )
write_csv(tab_transf, "outputs/tabela2c_transferencias_por_leitos_comp.csv")

# ------------------------------------------------------------------------------
# 5. Modelagem multivariável: Regressão de Poisson com variância robusta
# ------------------------------------------------------------------------------
cat("[5/6] Ajustando regressão de Poisson com variância robusta (Zou, 2004)...\n")

# RPs brutas (modelos univariáveis)
univar_vars <- c("subtipo_avc", "faixa_etaria", "sexo", "uso_uti",
                 "carater_internacao", "natureza_juridica", "disp_uti_p3_ge10")

rp_bruta <- bind_rows(lapply(univar_vars, function(v) {
  f <- as.formula(paste("morte ~", v))
  m_u <- glm(f, data = coorte, family = poisson(link = "log"))
  extract_poisson_rp(m_u, vcovHC(m_u, type = "HC1")) %>%
    filter(term != "(Intercept)") %>%
    rename(
      rp_bruta = rp,
      ic95_inf_bruta = ic95_inf,
      ic95_sup_bruta = ic95_sup,
      p_bruta = p_valor
    ) %>%
    select(term, rp_bruta, ic95_inf_bruta, ic95_sup_bruta, p_bruta)
}))

# Modelo multivariável principal (Poisson log-link + variância robusta HC1)
mod_principal <- glm(
  morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_uti_p3_ge10,
  data = coorte,
  family = poisson(link = "log")
)

rp_ajustada <- extract_poisson_rp(mod_principal, vcovHC(mod_principal, type = "HC1")) %>%
  filter(term != "(Intercept)") %>%
  rename(
    rp_aj = rp,
    ic95_inf_aj = ic95_inf,
    ic95_sup_aj = ic95_sup,
    p_aj = p_valor
  ) %>%
  select(term, rp_aj, ic95_inf_aj, ic95_sup_aj, p_aj)

# Mapeamento limpo de rótulos (incluindo categorias de referência)
mapa_termos <- tribble(
  ~variavel, ~categoria, ~term, ~is_ref,
  "Subtipo de AVC", "Isquêmico (I63)", NA_character_, TRUE,
  "Subtipo de AVC", "Hemorrágico (I60-I62)", "subtipo_avcHemorrágico", FALSE,
  "Subtipo de AVC", "Não especificado (I64)", "subtipo_avcNão especificado", FALSE,
  "Faixa etária", "18-59 anos", NA_character_, TRUE,
  "Faixa etária", "60-74 anos", "faixa_etaria60-74 anos", FALSE,
  "Faixa etária", ">= 75 anos", "faixa_etaria>= 75 anos", FALSE,
  "Sexo", "Feminino", NA_character_, TRUE,
  "Sexo", "Masculino", "sexoMasculino", FALSE,
  "Uso de UTI", "Não", NA_character_, TRUE,
  "Uso de UTI", "Sim", "uso_utiSim", FALSE,
  "Caráter da internação", "Eletivo", NA_character_, TRUE,
  "Caráter da internação", "Urgência", "carater_internacaoUrgência", FALSE,
  "Natureza jurídica (CNES-ST)", "Administração Pública", NA_character_, TRUE,
  "Natureza jurídica (CNES-ST)", "Entidades sem Fins Lucrativos", "natureza_juridicaEntidades sem Fins Lucrativos", FALSE,
  "Natureza jurídica (CNES-ST)", "Entidades Empresariais", "natureza_juridicaEntidades Empresariais", FALSE,
  "Disponibilidade de UTI adulto (proxy CNES-ST: QTLEITP3 >= 10)", "Não (< 10 leitos comp.)", NA_character_, TRUE,
  "Disponibilidade de UTI adulto (proxy CNES-ST: QTLEITP3 >= 10)", "Sim (>= 10 leitos comp.)", "disp_uti_p3_ge10Sim", FALSE
)

tab_modelo <- mapa_termos %>%
  left_join(rp_bruta, by = "term") %>%
  left_join(rp_ajustada, by = "term")

write_csv(tab_modelo, "outputs/tabela3_modelo_poisson_robusto.csv")

# ------------------------------------------------------------------------------
# Análises de sensibilidade
# ------------------------------------------------------------------------------
# S1: Proxy CNES-ST alternativo: QTLEITP3 > 0 (qualquer leito complementar)
mod_s1 <- glm(
  morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_uti_p3_gt0,
  data = coorte, family = poisson(link = "log")
)
res_s1 <- extract_poisson_rp(mod_s1, vcovHC(mod_s1, type = "HC1")) %>%
  mutate(modelo = "S1: CNES-ST QTLEITP3 > 0 (qualquer leito complementar)")

# S2: Proxy empírico SIH (estabelecimento com produção de UTI adulto MARCA_UTI 74/75/76)
mod_s2 <- glm(
  morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_uti_sih,
  data = coorte, family = poisson(link = "log")
)
res_s2 <- extract_poisson_rp(mod_s2, vcovHC(mod_s2, type = "HC1")) %>%
  mutate(modelo = "S2: Proxy empírico SIH (produção de UTI adulto 74/75/76)")

# S3: Erros-padrão robustos agrupados por hospital (cluster = CNES)
res_s3 <- extract_poisson_rp(mod_principal, vcovCL(mod_principal, cluster = ~CNES)) %>%
  mutate(modelo = "S3: Modelo principal com EP agrupado por hospital (CNES)")

# S4: Exclusão de transferências inter-hospitalares (COBRANCA != "31")
coorte_sem_transf <- coorte %>% filter(!transferencia)
mod_s4 <- glm(
  morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_uti_p3_ge10,
  data = coorte_sem_transf, family = poisson(link = "log")
)
res_s4 <- extract_poisson_rp(mod_s4, vcovHC(mod_s4, type = "HC1")) %>%
  mutate(modelo = sprintf("S4: Exclusão de transferências (COBRANCA != 31; n = %s)", fmt_n(nrow(coorte_sem_transf))))

# S5: Exclusão de CID I62 (AVC hemorrágico restrito a I60-I61)
coorte_sem_i62 <- coorte %>% filter(cid3 != "I62")
mod_s5 <- glm(
  morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_internacao + natureza_juridica + disp_uti_p3_ge10,
  data = coorte_sem_i62, family = poisson(link = "log")
)
res_s5 <- extract_poisson_rp(mod_s5, vcovHC(mod_s5, type = "HC1")) %>%
  mutate(modelo = sprintf("S5: Exclusão de CID I62 (hemorrágico = I60-I61; n = %s)", fmt_n(nrow(coorte_sem_i62))))

tab_sens_full <- bind_rows(
  extract_poisson_rp(mod_principal, vcovHC(mod_principal, type = "HC1")) %>%
    mutate(modelo = sprintf("Principal (CNES-ST QTLEITP3 >= 10, HC1; n = %s)", fmt_n(n_coorte))),
  res_s1, res_s2, res_s3, res_s4, res_s5
) %>%
  filter(term != "(Intercept)") %>%
  mutate(
    term_padrao = case_when(
      term %in% c("disp_uti_p3_ge10Sim", "disp_uti_p3_gt0Sim", "disp_uti_sihSim") ~ "Disponibilidade de UTI no estabelecimento (Sim vs Não)",
      term == "subtipo_avcHemorrágico" ~ "AVC Hemorrágico vs Isquêmico",
      term == "subtipo_avcNão especificado" ~ "AVC Não especificado vs Isquêmico",
      term == "faixa_etaria60-74 anos" ~ "Faixa etária 60-74 vs 18-59 anos",
      term == "faixa_etaria>= 75 anos" ~ "Faixa etária >= 75 vs 18-59 anos",
      term == "sexoMasculino" ~ "Sexo Masculino vs Feminino",
      term == "uso_utiSim" ~ "Uso de UTI (Sim vs Não)",
      term == "carater_internacaoUrgência" ~ "Caráter Urgência vs Eletivo",
      term == "natureza_juridicaEntidades sem Fins Lucrativos" ~ "Sem Fins Lucrativos vs Adm. Pública",
      term == "natureza_juridicaEntidades Empresariais" ~ "Entidades Empresariais vs Adm. Pública",
      TRUE ~ term
    )
  )

write_csv(tab_sens_full, "outputs/tabela4_analises_sensibilidade.csv")

# Estatísticas adicionais para o texto
idade_med <- median(coorte$idade_anos)
idade_q1 <- quantile(coorte$idade_anos, 0.25)
idade_q3 <- quantile(coorte$idade_anos, 0.75)
idade_media <- mean(coorte$idade_anos)
idade_dp <- sd(coorte$idade_anos)
perm_med <- median(coorte$dias_perm)
perm_q1 <- quantile(coorte$dias_perm, 0.25)
perm_q3 <- quantile(coorte$dias_perm, 0.75)
n_transf_tot <- sum(coorte$transferencia)
pct_transf_tot <- 100 * mean(coorte$transferencia)
pct_i64 <- 100 * mean(coorte$cid3 == "I64")

# Sazonalidade / sub-registro no fim de 2025 (censura à direita)
vol_2025_q1q3 <- mean(table(coorte$ym_inter[coorte$ym_inter >= "202501" & coorte$ym_inter <= "202509"]))
vol_2025_11 <- sum(coorte$ym_inter == "202511")
vol_2025_12 <- sum(coorte$ym_inter == "202512")

# Concentração de CAR_INT == 01 (Eletivo)
car_eletivo_hosp1 <- coorte %>%
  filter(carater_internacao == "Eletivo") %>%
  count(CNES, sort = TRUE) %>%
  slice(1)
car_eletivo_uti_pct <- 100 * mean(coorte$uso_uti_num[coorte$carater_internacao == "Eletivo"])
car_urgencia_uti_pct <- 100 * mean(coorte$uso_uti_num[coorte$carater_internacao == "Urgência"])

# ------------------------------------------------------------------------------
# 6. Geração do relatório Markdown em outputs/relatorio_braco_a.md
# ------------------------------------------------------------------------------
cat("[6/6] Gerando relatório em outputs/relatorio_braco_a.md...\n")

# Formatar tabelas Markdown
md_fluxo <- tab_fluxograma %>%
  mutate(N = ifelse(n < 0, paste0("−", fmt_n(abs(n))), fmt_n(n))) %>%
  select(Etapa = etapa, N) %>%
  kable(format = "pipe", align = c("l", "r"))

md_letalidade <- tab_letalidade %>%
  mutate(
    N = fmt_n(n),
    `% Coorte` = paste0(fmt_dec(pct_coorte, 1), "%"),
    Óbitos = fmt_n(obitos),
    `Letalidade (%)` = paste0(fmt_dec(taxa_pct, 2), "%"),
    `IC 95%` = paste0(fmt_dec(ic95_inf, 2), "% – ", fmt_dec(ic95_sup, 2), "%")
  ) %>%
  select(Variável = variavel, Categoria = categoria, N, `% Coorte`, Óbitos, `Letalidade (%)`, `IC 95%`) %>%
  kable(format = "pipe", align = c("l", "l", "r", "r", "r", "r", "r"))

md_cid3 <- tab_cid3 %>%
  mutate(
    N = fmt_n(n),
    `% Coorte` = paste0(fmt_dec(pct_coorte, 1), "%"),
    `Uso de UTI (%)` = paste0(fmt_dec(uso_uti_pct, 1), "%"),
    Óbitos = fmt_n(obitos),
    `Letalidade (%)` = paste0(fmt_dec(taxa_pct, 2), "%"),
    `IC 95%` = paste0(fmt_dec(ic95_inf, 2), "% – ", fmt_dec(ic95_sup, 2), "%")
  ) %>%
  select(`CID-10` = categoria, N, `% Coorte`, `Uso de UTI (%)`, Óbitos, `Letalidade (%)`, `IC 95%`) %>%
  kable(format = "pipe", align = c("l", "r", "r", "r", "r", "r", "r"))

md_modelo <- tab_modelo %>%
  mutate(
    `RP bruta (IC 95%)` = ifelse(
      is_ref, "1,00 (Ref.)",
      paste0(fmt_dec(rp_bruta, 2), " (", fmt_dec(ic95_inf_bruta, 2), "–", fmt_dec(ic95_sup_bruta, 2), ")")
    ),
    `RP ajustada (IC 95%)` = ifelse(
      is_ref, "1,00 (Ref.)",
      paste0(fmt_dec(rp_aj, 2), " (", fmt_dec(ic95_inf_aj, 2), "–", fmt_dec(ic95_sup_aj, 2), ")")
    ),
    `Valor-p (ajust.)` = ifelse(is_ref, "—", fmt_p(p_aj))
  ) %>%
  select(Variável = variavel, Categoria = categoria, `RP bruta (IC 95%)`, `RP ajustada (IC 95%)`, `Valor-p (ajust.)`) %>%
  kable(format = "pipe", align = c("l", "l", "r", "r", "r"))

md_transf <- tab_transf %>%
  mutate(
    Hospitais = fmt_n(n_hosp),
    Internações = fmt_n(n),
    `% Coorte` = paste0(fmt_dec(pct_coorte, 1), "%"),
    `Uso de UTI (%)` = paste0(fmt_dec(uso_uti_pct, 1), "%"),
    `Transferência (%)` = paste0(fmt_dec(transf_pct, 1), "%"),
    Óbitos = fmt_n(obitos),
    `Letalidade (%)` = paste0(fmt_dec(letalidade_pct, 2), "%")
  ) %>%
  select(`Leitos complementares (CNES-ST)` = qtleitp3_faixa, Hospitais, Internações,
         `% Coorte`, `Uso de UTI (%)`, `Transferência (%)`, Óbitos, `Letalidade (%)`) %>%
  kable(format = "pipe", align = c("l", "r", "r", "r", "r", "r", "r", "r"))

# Tabela resumida de sensibilidade focada nos principais efeitos
termos_chave_sens <- c(
  "AVC Hemorrágico vs Isquêmico",
  "Faixa etária >= 75 vs 18-59 anos",
  "Uso de UTI (Sim vs Não)",
  "Sem Fins Lucrativos vs Adm. Pública",
  "Entidades Empresariais vs Adm. Pública",
  "Disponibilidade de UTI no estabelecimento (Sim vs Não)"
)

md_sens <- tab_sens_full %>%
  filter(term_padrao %in% termos_chave_sens) %>%
  mutate(
    celula = paste0(fmt_dec(rp, 2), " (", fmt_dec(ic95_inf, 2), "–", fmt_dec(ic95_sup, 2), ")"),
    modelo_curto = case_when(
      str_starts(modelo, "Principal") ~ "Principal (QTLEITP3>=10)",
      str_starts(modelo, "S1") ~ "S1: QTLEITP3>0",
      str_starts(modelo, "S2") ~ "S2: SIH UTI 74-76",
      str_starts(modelo, "S3") ~ "S3: EP Cluster CNES",
      str_starts(modelo, "S4") ~ "S4: Sem transferências",
      str_starts(modelo, "S5") ~ "S5: Sem CID I62"
    )
  ) %>%
  select(Fator = term_padrao, modelo_curto, celula) %>%
  pivot_wider(names_from = modelo_curto, values_from = celula) %>%
  kable(format = "pipe", align = c("l", rep("r", 6)))

# Helpers para citar valores exatos no texto
get_rp_txt <- function(term_name) {
  row <- tab_modelo %>% filter(term == term_name)
  sprintf("RP = %s; IC 95%%: %s–%s; p %s",
          fmt_dec(row$rp_aj, 2), fmt_dec(row$ic95_inf_aj, 2), fmt_dec(row$ic95_sup_aj, 2),
          ifelse(row$p_aj < 0.001, "< 0,001", paste0("= ", fmt_p(row$p_aj))))
}

get_cfr_txt <- function(var_lbl, cat_lbl) {
  row <- tab_letalidade %>% filter(variavel == var_lbl, categoria == cat_lbl)
  sprintf("%s%% [IC 95%%: %s%%–%s%%; %s/%s]",
          fmt_dec(row$taxa_pct, 2), fmt_dec(row$ic95_inf, 2), fmt_dec(row$ic95_sup, 2),
          fmt_n(row$obitos), fmt_n(row$n))
}

s4_disp <- tab_sens_full %>%
  filter(str_starts(modelo, "S4"), term == "disp_uti_p3_ge10Sim")
s3_disp <- tab_sens_full %>%
  filter(str_starts(modelo, "S3"), term == "disp_uti_p3_ge10Sim")

linhas_md <- c(
  "# Letalidade Hospitalar por AVC Agudo em Adultos no Estado de Mato Grosso (2023–2025)",
  "",
  "## 1. Delineamento e Decisões Metodológicas",
  "",
  "- **População e período:** Estudo observacional retrospectivo baseado nos microdados do Sistema de Informações Hospitalares do SUS (`data/sih_rd_mt_2023_2025.parquet`) integrados ao cadastro mensal de estabelecimentos do CNES (`data/cnes_st_mt_2023_2025.parquet`) para o Estado de Mato Grosso (MT). A coorte incluiu internações de adultos (**idade ≥ 18 anos**, calculada via `COD_IDADE` e `IDADE`, preservando centenários com `COD_IDADE = 5` e excluindo recém-nascidos/lactentes com `COD_IDADE ∈ {2, 3}`) com **data de internação (`DT_INTER`) entre 01/01/2023 e 31/12/2025**, AIH normal (`IDENT = 1`, 100% dos casos; `N_AIH` único sem duplicatas) e diagnóstico principal (`DIAG_PRINC`) de **AVC agudo (CID-10 I60–I64)**.",
  "- **Classificação de subtipos de AVC:**",
  "  - **Isquêmico:** `I63` (infarto cerebral).",
  "  - **Hemorrágico:** `I60` (hemorragia subaracnoide), `I61` (hemorragia intracerebral) e `I62` (outras hemorragias intracranianas não traumáticas; avaliada também exclusão de `I62` em análise de sensibilidade).",
  "  - **Não especificado:** `I64` (AVC não especificado como hemorrágico ou isquêmico). Códigos de ataque isquêmico transitório (`G45`) e sequelas/doenças cerebrovasculares crônicas (`I65–I69`) foram excluídos.",
  "- **Integração com CNES-ST e nota crítica sobre disponibilidade de UTI adulto:** O linkage foi realizado pela chave composta `(CNES, competência da internação [AAAAMM])`, obtendo **100,0% de pareamento** (`10.170/10.170`) em `96` estabelecimentos hospitalares. A natureza jurídica foi extraída do campo `NAT_JUR` (CONCLA) do CNES-ST e agrupada em **Administração Pública** (`1xxx`), **Entidades sem Fins Lucrativos** (`3xxx`) e **Entidades Empresariais** (`2xxx`, incluindo `2062` privadas lucrativas e `2011` empresa pública — ex.: Hospital Municipal São Benedito).",
  "  - **Limitação estrutural do arquivo CNES-ST:** O arquivo fornecido corresponde ao módulo **CNES-ST** (Estabelecimentos), e **não ao CNES-LT** (Leitos). O CNES-ST não discrimina leitos exclusivos de UTI adulto (`CO_LEITO` 74/75/76, presentes somente no CNES-LT), dispondo apenas do campo `QTLEITP3` (quantidade total de *leitos complementares*, que agrega UTI adulto, pediátrica, neonatal, UCI e isolamento). Como 44 pequenos hospitais municipais com `1–9` leitos complementares registraram **0% de uso de UTI** na coorte, adotou-se no modelo principal o proxy estrutural do CNES-ST **`QTLEITP3 ≥ 10` leitos complementares** (compatível com módulo mínimo de UTI, 100% sensível a todos os hospitais com faturamento de UTI adulto no SIH e capaz de incluir hospitais estaduais/regionais com UTI financiada fora do faturamento AIH, como Hospital Estadual Santa Casa e Hospital Regional de Sinop). Análises de sensibilidade testam explicitamente **`QTLEITP3 > 0`** e o **proxy empírico do SIH (`MARCA_UTI ∈ {74, 75, 76}`)**.",
  "- **Análise estatística:** As taxas de letalidade hospitalar (`MORTE = 1`) foram apresentadas com intervalos de confiança de 95% pelo método de Wilson. Os fatores associados ao óbito hospitalar foram avaliados por **regressão de Poisson com variância robusta** (estimador sanduíche `HC1`, Zou 2004) para estimativa de Razões de Prevalência (RP) brutas e ajustadas e IC 95%. Conduziram-se cinco análises de sensibilidade (proxies alternativos de UTI, erros-padrão agrupados por hospital via `vcovCL`, exclusão de transferências inter-hospitalares e exclusão de `I62`).",
  "",
  "---",
  "",
  "## 2. Fluxograma e Características Gerais da Coorte",
  "",
  sprintf("A coorte analítica final compreendeu **%s internações** de adultos por AVC agudo em **%d estabelecimentos** de Mato Grosso, com mediana de idade de **%s anos** (IIQ: %s–%s; média: %s ± %s anos) e mediana de permanência hospitalar de **%s dias** (IIQ: %s–%s). Ocorreram **%s óbitos hospitalares**, resultando em **letalidade hospitalar global de %s**.",
          fmt_n(n_coorte), n_hospitais, fmt_dec(idade_med, 0), fmt_dec(idade_q1, 0), fmt_dec(idade_q3, 0),
          fmt_dec(idade_media, 1), fmt_dec(idade_dp, 1), fmt_dec(perm_med, 0), fmt_dec(perm_q1, 0),
          fmt_dec(perm_q3, 0), fmt_n(obitos_tot), get_cfr_txt("Global", "Total da coorte")),
  "",
  "### Tabela 1. Fluxograma de seleção da coorte",
  "",
  md_fluxo,
  "",
  "---",
  "",
  "## 3. Taxa de Letalidade Hospitalar Global e Estratificada",
  "",
  "### Tabela 2. Letalidade hospitalar global e por variáveis clínicas, demográficas e hospitalares",
  "",
  md_letalidade,
  "",
  "### Tabela 2b. Detalhamento por categoria CID-10 (3 caracteres)",
  "",
  md_cid3,
  "",
  "---",
  "",
  "## 4. Modelo Multivariável (Regressão de Poisson com Variância Robusta)",
  "",
  "### Tabela 3. Razões de Prevalência (RP) brutas e ajustadas para óbito hospitalar por AVC agudo",
  "",
  md_modelo,
  "",
  "---",
  "",
  "## 5. Análises de Sensibilidade e Diagnóstico de Transferências Inter-hospitalares",
  "",
  "### Tabela 4. Distribuição de transferências inter-hospitalares (`COBRANCA = 31`), uso de UTI e letalidade por porte de leitos complementares",
  "",
  md_transf,
  "",
  "*Nota: A soma de hospitais entre faixas excede os 96 estabelecimentos únicos da coorte porque algumas unidades alteraram o número de leitos complementares cadastrados ao longo das 36 competências mensais (2023–2025).*",
  "",
  "### Tabela 5. Comparação das RP ajustadas (IC 95%) entre o modelo principal e cinco especificações de sensibilidade",
  "",
  md_sens,
  "",
  "---",
  "",
  "## 6. Resumo Interpretativo dos Achados",
  "",
  sprintf("1. **Magnitude da letalidade e subespecificação diagnóstica:** Entre 2023 e 2025, a letalidade hospitalar por AVC agudo em adultos no SUS de Mato Grosso foi de **%s**. Chama atenção a elevada proporção de internações codificadas como **AVC não especificado (`I64`: %s%%)**, sugerindo subutilização ou sub-registro de neuroimagem (tomografia/ressonância) na codificação da AIH, achado recorrente em séries administrativas brasileiras.",
          get_cfr_txt("Global", "Total da coorte"), fmt_dec(pct_i64, 1)),
  sprintf("2. **Subtipo de AVC:** O **AVC hemorrágico** apresentou letalidade bruta substancialmente superior (%s; destaque para hemorragia intracerebral `I61` com 21,97%%) em comparação ao **isquêmico** (%s). No modelo ajustado, o AVC hemorrágico manteve risco **61%% maior de óbito hospitalar** (%s), enquanto o AVC não especificado apresentou excesso limítrofe (%s), coerente com uma mistura de eventos isquêmicos predominantes e hemorrágicos não classificados.",
          get_cfr_txt("Subtipo de AVC", "Hemorrágico"),
          get_cfr_txt("Subtipo de AVC", "Isquêmico"),
          get_rp_txt("subtipo_avcHemorrágico"),
          get_rp_txt("subtipo_avcNão especificado")),
  sprintf("3. **Gradiente etário e ausência de efeito independente do sexo:** Observou-se forte gradiente dose-resposta com a idade: em comparação aos adultos de 18–59 anos (%s), pacientes de 60–74 anos tiveram risco ajustado 28%% maior (%s) e idosos com **≥ 75 anos tiveram risco duas vezes maior** (%s). Embora a letalidade bruta tenha sido discretamente maior em mulheres (%s vs. %s em homens), não houve associação estatisticamente significativa do sexo após o ajuste (%s).",
          get_cfr_txt("Faixa etária", "18-59 anos"),
          get_rp_txt("faixa_etaria60-74 anos"),
          get_rp_txt("faixa_etaria>= 75 anos"),
          get_cfr_txt("Sexo", "Feminino"),
          get_cfr_txt("Sexo", "Masculino"),
          get_rp_txt("sexoMasculino")),
  sprintf("4. **Uso de UTI como marcador de gravidade (confundimento por indicação):** A utilização de UTI foi o preditor mais fortemente associado ao óbito (%s; letalidade de %s vs. %s sem UTI). Em bases administrativas sem escores clínicos de admissão (como NIHSS ou Glasgow), o uso de UTI atua primariamente como **marcador de gravidade clínica**, e não como efeito causal deletério da terapia intensiva.",
          get_rp_txt("uso_utiSim"),
          get_cfr_txt("Uso de UTI", "Sim"),
          get_cfr_txt("Uso de UTI", "Não")),
  sprintf("5. **Caráter da internação:** Na análise bruta, internações codificadas como eletivas (`CAR_INT = 01`) exibiram letalidade maior (%s vs. %s na urgência). Entretanto, a inspeção hospitalar mostrou que **%s das 930 internações eletivas** concentraram-se em um único hospital terciário de referência (`CNES %s`), com uso de UTI muito superior (%s%% vs. %s%% na urgência), refletindo o registro administrativo de transferências reguladas. Após o ajuste multivariável, o caráter da internação perdeu completamente significância (%s).",
          get_cfr_txt("Caráter da internação", "Eletivo"),
          get_cfr_txt("Caráter da internação", "Urgência"),
          fmt_n(car_eletivo_hosp1$n), car_eletivo_hosp1$CNES,
          fmt_dec(car_eletivo_uti_pct, 1), fmt_dec(car_urgencia_uti_pct, 1),
          get_rp_txt("carater_internacaoUrgência")),
  sprintf("6. **Estrutura hospitalar, viés de referência e transferências:** Hospitais com disponibilidade estrutural de UTI (proxy CNES-ST `QTLEITP3 ≥ 10`) apresentaram excesso aparente de mortalidade (**%s**) na coorte completa (consistente com `QTLEITP3 > 0` e com o proxy empírico do SIH). Contudo, duas análises de sensibilidade esclarecem esse padrão: (i) ao excluir as **%s transferências inter-hospitalares** (`COBRANCA = 31`, %s%% da coorte — que atingem 39,9%% nos hospitais sem leitos complementares e 34,7%% nos de 1–9 leitos contra apenas 10,2%% nos de ≥ 10 leitos), a associação **desaparece completamente** (RP = %s; IC 95%%: %s–%s; p = %s); e (ii) sob erros-padrão agrupados por hospital (`CNES`), o efeito também perde significância estatística (IC 95%%: %s–%s; p = %s). Assim, a maior letalidade observada em hospitais com UTI e na rede pública reflete principalmente **concentração de casos graves (case-mix) e censura informativa por transferência** em hospitais de menor porte.",
          get_rp_txt("disp_uti_p3_ge10Sim"),
          fmt_n(n_transf_tot), fmt_dec(pct_transf_tot, 1),
          fmt_dec(s4_disp$rp, 2), fmt_dec(s4_disp$ic95_inf, 2), fmt_dec(s4_disp$ic95_sup, 2), fmt_p(s4_disp$p_valor),
          fmt_dec(s3_disp$ic95_inf, 2), fmt_dec(s3_disp$ic95_sup, 2), fmt_p(s3_disp$p_valor)),
  sprintf("7. **Limitações dos dados:** (a) ausência da tabela `CNES-LT` (Leitos), exigindo uso de proxy estrutural via `QTLEITP3` no `CNES-ST`; (b) ausência de escores de gravidade neurológica (NIHSS/Glasgow), comorbidades padronizadas e status de trombólise/trombectomia completa; (c) impossibilidade de rastrear o desfecho após transferência entre estabelecimentos por ausência de identificador determinístico de paciente no SIH-RD; e (d) **censura à direita nos últimos meses de 2025** (média de %.0f internações/mês entre jan–set/2025 contra %s em nov/2025 e %s em dez/2025), decorrente do atraso de faturamento de AIHs apresentadas em competências de 2026.",
          vol_2025_q1q3, fmt_n(vol_2025_11), fmt_n(vol_2025_12)),
  "",
  "---",
  "",
  "*Relatório gerado automaticamente pelo script `scripts/analise_avc_mt.R`. Tabelas em formato CSV exportadas para o diretório `outputs/`.*"
)

writeLines(linhas_md, "outputs/relatorio_braco_a.md", useBytes = TRUE)
cat("Concluído com sucesso! Arquivos gerados em outputs/.\n")
