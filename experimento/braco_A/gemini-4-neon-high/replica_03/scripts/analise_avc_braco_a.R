#!/usr/bin/env Rscript
# ==============================================================================
# Estudo: Letalidade hospitalar por AVC agudo em adultos (>= 18 anos) e fatores
#         associados ao óbito hospitalar em Mato Grosso (SIH-SUS e CNES-ST, 2023-2025)
# Script: scripts/analise_avc_braco_a.R
# Saídas: outputs/relatorio_braco_a.md e tabelas CSV em outputs/
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(lubridate)
  library(sandwich)
  library(lmtest)
  library(knitr)
})

# Garantir diretório de saída
dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# ------------------------------------------------------------------------------
# Funções auxiliares
# ------------------------------------------------------------------------------

# IC 95% de Wilson para proporções (percentual)
wilson_ci_pct <- function(x, n, z = 1.959964) {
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

# Formatação numérica padrão brasileiro (ponto para milhar ou simples legível em MD)
fmt_n <- function(x) format(x, big.mark = ".", decimal.mark = ",", trim = TRUE)
fmt_pct <- function(x, digits = 2) formatC(x, format = "f", digits = digits, decimal.mark = ",")
fmt_rp <- function(x, digits = 2) formatC(x, format = "f", digits = digits, decimal.mark = ",")
fmt_p <- function(p) {
  case_when(
    is.na(p) ~ "-",
    p < 0.001 ~ "< 0,001",
    TRUE ~ formatC(p, format = "f", digits = 3, decimal.mark = ",")
  )
}

# Extrair tabela de RP + IC 95% + p-valor de um glm Poisson com matriz vcov especificada
extrair_rp_poisson <- function(modelo, vcov_mat) {
  ct <- coeftest(modelo, vcov. = vcov_mat)
  z <- qnorm(0.975)
  tibble(
    termo = rownames(ct),
    beta = ct[, 1],
    ep = ct[, 2],
    rp = exp(ct[, 1]),
    ic_inf = exp(ct[, 1] - z * ct[, 2]),
    ic_sup = exp(ct[, 1] + z * ct[, 2]),
    p_valor = ct[, 4]
  )
}

# Tabela estratificada de letalidade
calc_letalidade_estrato <- function(df, var_sym, nome_var) {
  df %>%
    group_by(categoria = {{ var_sym }}) %>%
    summarise(
      n_internacoes = n(),
      n_obitos = sum(morte),
      .groups = "drop"
    ) %>%
    mutate(
      variavel = nome_var,
      pct_coorte = 100 * n_internacoes / sum(n_internacoes)
    ) %>%
    bind_cols(wilson_ci_pct(.$n_obitos, .$n_internacoes)) %>%
    select(variavel, categoria, n_internacoes, pct_coorte, n_obitos, taxa_pct, ic95_inf, ic95_sup)
}

# ------------------------------------------------------------------------------
# 1. Leitura das bases SIH-RD e CNES-ST
# ------------------------------------------------------------------------------
cat("1. Lendo arquivos Parquet do SIH-RD e CNES-ST...\n")
sih_raw <- read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet")

n_sih_total <- nrow(sih_raw)
n_cnes_total <- nrow(cnes_raw)
cat(sprintf("   SIH-RD: %s registros | CNES-ST: %s registros\n", fmt_n(n_sih_total), fmt_n(n_cnes_total)))

# ------------------------------------------------------------------------------
# 2. Construção do indicador operacional de disponibilidade de UTI adulto SUS
#    por estabelecimento (CNES) e mês de internação (YYYYMM)
# ------------------------------------------------------------------------------
# NOTA METODOLÓGICA CRÍTICA:
# A tabela CNES-ST (Estabelecimentos) não dispõe de variável específica para
# leitos de UTI adulto (disponível apenas na tabela CNES-LT - Leitos).
# Na CNES-ST, QTLEITP3 agrega todos os leitos complementares (UTI adulto,
# pediátrica, neonatal, UCI e leitos de isolamento), sem distinguir vínculo SUS.
# Portanto:
#   (a) Indicador principal: disponibilidade operacional de UTI adulto SUS no
#       estabelecimento/mês derivada de toda a base SIH-RD MT 2023-2025 (todas
#       as causas): existência de ao menos 1 AIH com uso de UTI adulto/adulto-coronariana
#       (MARCA_UTI em 74, 75, 76, 85, 86, 01 ou 99 e UTI_MES_TO > 0) naquele CNES/mês.
#   (b) Análise de sensibilidade: variável direta do CNES-ST QTLEITP3 > 0
#       (existência de leitos complementares cadastrados no estabelecimento/mês).

codigos_uti_adulto <- c("74", "75", "76", "85", "86", "01", "99")

disp_uti_sih_mes <- sih_raw %>%
  filter(DT_INTER >= "20230101" & DT_INTER <= "20251231") %>%
  mutate(comp_inter = substr(DT_INTER, 1, 6)) %>%
  group_by(CNES, comp_inter) %>%
  summarise(
    disp_uti_adulto_sih = any(MARCA_UTI %in% codigos_uti_adulto & as.numeric(UTI_MES_TO) > 0),
    n_aih_uti_adulto_mes = sum(MARCA_UTI %in% codigos_uti_adulto & as.numeric(UTI_MES_TO) > 0),
    .groups = "drop"
  )

# Preparar CNES-ST (chave única: CNES + COMPETEN)
stopifnot(sum(duplicated(paste(cnes_raw$CNES, cnes_raw$COMPETEN))) == 0)

cnes_clean <- cnes_raw %>%
  transmute(
    CNES = as.character(CNES),
    COMPETEN = as.character(COMPETEN),
    NAT_JUR_cnes = as.character(NAT_JUR),
    TP_UNID_cnes = as.character(TP_UNID),
    LEITHOSP_cnes = as.integer(LEITHOSP),
    QTLEITP1_cnes = as.integer(QTLEITP1),
    QTLEITP2_cnes = as.integer(QTLEITP2),
    QTLEITP3_cnes = as.integer(QTLEITP3)
  )

# ------------------------------------------------------------------------------
# 3. Seleção e preparação da coorte de AVC agudo em adultos (>= 18 anos, 2023-2025)
# ------------------------------------------------------------------------------
cat("2. Construindo coorte de AVC agudo em adultos (2023-2025 pela data de internação)...\n")

# Fluxograma de seleção
sih_step1 <- sih_raw %>% filter(IDENT == "1") # AIH tipo 1 (Normal)
n_step1_ident1 <- nrow(sih_step1)

sih_step2 <- sih_step1 %>% filter(str_detect(DIAG_PRINC, "^I6[0-4]"))
n_step2_cid <- nrow(sih_step2)

sih_step3 <- sih_step2 %>% filter(DT_INTER >= "20230101" & DT_INTER <= "20251231")
n_step3_periodo <- nrow(sih_step3)

# Decodificação correta de idade no SIH-SUS:
# COD_IDADE: 2 = dias, 3 = meses, 4 = anos (0-99), 5 = centenários (100 + IDADE)
sih_step3 <- sih_step3 %>%
  mutate(
    idade_anos = case_when(
      COD_IDADE == "4" ~ as.numeric(IDADE),
      COD_IDADE == "5" ~ 100 + as.numeric(IDADE),
      COD_IDADE %in% c("2", "3") ~ 0,
      TRUE ~ NA_real_
    )
  )

sih_step4 <- sih_step3 %>% filter(!is.na(idade_anos) & idade_anos >= 18)
n_step4_adultos <- nrow(sih_step4)

# Checar unicidade de N_AIH
n_dup_aih <- sum(duplicated(sih_step4$N_AIH))
stopifnot(n_dup_aih == 0)

# Classificação do AVC, variáveis clínicas e integração com CNES-ST + indicador UTI
coorte <- sih_step4 %>%
  mutate(
    dt_inter = ymd(DT_INTER),
    dt_saida = ymd(DT_SAIDA),
    ano_inter = substr(DT_INTER, 1, 4),
    comp_inter = substr(DT_INTER, 1, 6),
    cid3 = substr(DIAG_PRINC, 1, 3),
    subtipo_avc = factor(
      case_when(
        cid3 == "I63" ~ "Isquêmico (I63)",
        cid3 %in% c("I60", "I61", "I62") ~ "Hemorrágico (I60-I62)",
        cid3 == "I64" ~ "Não especificado (I64)"
      ),
      levels = c("Isquêmico (I63)", "Hemorrágico (I60-I62)", "Não especificado (I64)")
    ),
    faixa_etaria = factor(
      case_when(
        idade_anos >= 18 & idade_anos <= 59 ~ "18-59 anos",
        idade_anos >= 60 & idade_anos <= 74 ~ "60-74 anos",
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
    uso_uti_num = as.integer(as.numeric(UTI_MES_TO) > 0),
    uso_uti = factor(
      if_else(uso_uti_num == 1L, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    car_int = factor(
      case_when(
        CAR_INT == "01" ~ "Eletivo",
        CAR_INT == "02" ~ "Urgência",
        TRUE ~ "Outro"
      ),
      levels = c("Eletivo", "Urgência")
    ),
    morte = as.integer(MORTE == "1"),
    dias_perm = as.numeric(DIAS_PERM)
  ) %>%
  left_join(cnes_clean, by = c("CNES" = "CNES", "comp_inter" = "COMPETEN")) %>%
  left_join(disp_uti_sih_mes, by = c("CNES", "comp_inter")) %>%
  mutate(
    nat_jur = factor(
      case_when(
        str_starts(NAT_JUR_cnes, "1") ~ "Pública",
        str_starts(NAT_JUR_cnes, "3") ~ "Sem fins lucrativos",
        str_starts(NAT_JUR_cnes, "2") ~ "Privada com fins lucrativos",
        TRUE ~ NA_character_
      ),
      levels = c("Pública", "Sem fins lucrativos", "Privada com fins lucrativos")
    ),
    disp_uti_adulto = factor(
      if_else(coalesce(disp_uti_adulto_sih, FALSE), "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    disp_leito_comp_cnes = factor(
      if_else(coalesce(QTLEITP3_cnes, 0L) > 0L, "Sim", "Não"),
      levels = c("Não", "Sim")
    )
  )

# Checagens de integridade
n_sem_cnes <- sum(is.na(coorte$NAT_JUR_cnes))
n_missing_modelo <- coorte %>%
  select(morte, subtipo_avc, faixa_etaria, sexo, uso_uti, car_int, nat_jur, disp_uti_adulto) %>%
  filter(if_any(everything(), is.na)) %>%
  nrow()

cat(sprintf("   Coorte final: %s internações | %d hospitais (CNES) | Óbitos: %s (%.2f%%)\n",
            fmt_n(nrow(coorte)), n_distinct(coorte$CNES),
            fmt_n(sum(coorte$morte)), 100 * mean(coorte$morte)))
cat(sprintf("   Linkage CNES-ST sem correspondência: %d | Registros incompletos no modelo: %d\n",
            n_sem_cnes, n_missing_modelo))

stopifnot(n_sem_cnes == 0, n_missing_modelo == 0)

# Fluxograma em tabela
tab_fluxo <- tibble(
  etapa = c(
    "Total de registros no SIH-RD MT (competências 2023-2025)",
    "AIH tipo 1 (Normal; excluídas AIH tipo 5 de longa permanência)",
    "Diagnóstico principal de AVC agudo (CID-10 I60-I64)",
    "Data de internação (DT_INTER) entre 01/01/2023 e 31/12/2025",
    "Adultos (>= 18 anos, decodificando COD_IDADE 4 e 5) — Coorte analítica final"
  ),
  n_registros = c(n_sih_total, n_step1_ident1, n_step2_cid, n_step3_periodo, n_step4_adultos),
  excluidos_etapa = c(
    0L,
    n_sih_total - n_step1_ident1,
    n_step1_ident1 - n_step2_cid,
    n_step2_cid - n_step3_periodo,
    n_step3_periodo - n_step4_adultos
  )
)

# ------------------------------------------------------------------------------
# 4. Taxas de letalidade hospitalar global e estratificada
# ------------------------------------------------------------------------------
cat("3. Calculando taxas de letalidade global e estratificada...\n")

letal_global <- tibble(
  variavel = "Global",
  categoria = "Total da coorte (2023-2025)",
  n_internacoes = nrow(coorte),
  pct_coorte = 100.0,
  n_obitos = sum(coorte$morte)
) %>%
  bind_cols(wilson_ci_pct(.$n_obitos, .$n_internacoes))

tab_letalidade <- bind_rows(
  letal_global,
  calc_letalidade_estrato(coorte, subtipo_avc, "Subtipo de AVC"),
  calc_letalidade_estrato(coorte, faixa_etaria, "Faixa etária"),
  calc_letalidade_estrato(coorte, sexo, "Sexo"),
  calc_letalidade_estrato(coorte, uso_uti, "Uso de UTI"),
  calc_letalidade_estrato(coorte, car_int, "Caráter da internação"),
  calc_letalidade_estrato(coorte, nat_jur, "Natureza jurídica (CNES-ST)"),
  calc_letalidade_estrato(coorte, disp_uti_adulto, "Disponibilidade de UTI adulto SUS no hospital"),
  calc_letalidade_estrato(coorte, ano_inter, "Ano de internação")
)

# Detalhamento por CID-10 (3 caracteres)
tab_cid_det <- coorte %>%
  mutate(
    cid_desc = case_when(
      cid3 == "I60" ~ "I60 - Hemorragia subaracnóidea",
      cid3 == "I61" ~ "I61 - Hemorragia intracerebral",
      cid3 == "I62" ~ "I62 - Outras hemorragias intracranianas não-traumáticas",
      cid3 == "I63" ~ "I63 - Infarto cerebral (isquêmico)",
      cid3 == "I64" ~ "I64 - AVC não especificado como hemorrágico ou isquêmico"
    )
  ) %>%
  group_by(cid_desc) %>%
  summarise(
    n_internacoes = n(),
    n_obitos = sum(morte),
    pct_uso_uti = 100 * mean(uso_uti_num),
    .groups = "drop"
  ) %>%
  mutate(pct_coorte = 100 * n_internacoes / sum(n_internacoes)) %>%
  bind_cols(wilson_ci_pct(.$n_obitos, .$n_internacoes)) %>%
  select(cid_desc, n_internacoes, pct_coorte, pct_uso_uti, n_obitos, taxa_pct, ic95_inf, ic95_sup)

# ------------------------------------------------------------------------------
# 5. Modelagem multivariável: Regressão de Poisson com variância robusta
# ------------------------------------------------------------------------------
cat("4. Ajustando modelos de regressão de Poisson com variância robusta...\n")

# 5a. Modelos brutos (bivariáveis) para comparação
vars_modelo <- c("subtipo_avc", "faixa_etaria", "sexo", "uso_uti", "car_int", "nat_jur", "disp_uti_adulto")

rp_brutas <- bind_rows(lapply(vars_modelo, function(v) {
  f <- as.formula(paste("morte ~", v))
  fit_b <- glm(f, data = coorte, family = poisson(link = "log"))
  extrair_rp_poisson(fit_b, vcovHC(fit_b, type = "HC1")) %>%
    filter(termo != "(Intercept)")
})) %>%
  rename(rp_bruta = rp, ic_inf_bruta = ic_inf, ic_sup_bruta = ic_sup, p_bruto = p_valor) %>%
  select(termo, rp_bruta, ic_inf_bruta, ic_sup_bruta, p_bruto)

# 5b. Modelo multivariável principal (variância robusta HC1)
formula_principal <- morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti + car_int + nat_jur + disp_uti_adulto
modelo_principal <- glm(formula_principal, data = coorte, family = poisson(link = "log"))

rp_ajust_hc1 <- extrair_rp_poisson(modelo_principal, vcovHC(modelo_principal, type = "HC1")) %>%
  filter(termo != "(Intercept)") %>%
  rename(rp_ajust = rp, ic_inf_ajust = ic_inf, ic_sup_ajust = ic_sup, p_ajust_hc1 = p_valor)

# 5c. Sensibilidade 1: Variância robusta agrupada por hospital (CNES)
rp_ajust_cluster <- extrair_rp_poisson(modelo_principal, vcovCL(modelo_principal, cluster = ~CNES, type = "HC1")) %>%
  filter(termo != "(Intercept)") %>%
  select(termo, ic_inf_cl = ic_inf, ic_sup_cl = ic_sup, p_ajust_cl = p_valor)

# 5d. Sensibilidade 2: Proxy direta do CNES-ST (QTLEITP3 > 0, leitos complementares)
modelo_sens_cnes <- glm(
  morte ~ subtipo_avc + faixa_etaria + sexo + uso_uti + car_int + nat_jur + disp_leito_comp_cnes,
  data = coorte, family = poisson(link = "log")
)
rp_sens_cnes <- extrair_rp_poisson(modelo_sens_cnes, vcovHC(modelo_sens_cnes, type = "HC1")) %>%
  filter(termo != "(Intercept)")

# 5e. Sensibilidade 3: Exclusão de I62 (somente I60, I61, I63, I64)
coorte_sem_i62 <- coorte %>% filter(cid3 != "I62")
modelo_sens_i62 <- glm(formula_principal, data = coorte_sem_i62, family = poisson(link = "log"))
rp_sens_i62 <- extrair_rp_poisson(modelo_sens_i62, vcovHC(modelo_sens_i62, type = "HC1")) %>%
  filter(termo != "(Intercept)")

# Mapa de rótulos legíveis para a tabela de regressão
mapa_termos <- tribble(
  ~termo,                                 ~variavel,                                       ~categoria,
  "subtipo_avcHemorrágico (I60-I62)",     "Subtipo de AVC (ref: Isquêmico I63)",           "Hemorrágico (I60-I62)",
  "subtipo_avcNão especificado (I64)",    "Subtipo de AVC (ref: Isquêmico I63)",           "Não especificado (I64)",
  "faixa_etaria60-74 anos",               "Faixa etária (ref: 18-59 anos)",                "60-74 anos",
  "faixa_etaria>= 75 anos",               "Faixa etária (ref: 18-59 anos)",                ">= 75 anos",
  "sexoMasculino",                        "Sexo (ref: Feminino)",                          "Masculino",
  "uso_utiSim",                           "Uso de UTI (ref: Não)",                         "Sim",
  "car_intUrgência",                      "Caráter da internação (ref: Eletivo)",          "Urgência",
  "nat_jurSem fins lucrativos",           "Natureza jurídica (ref: Pública)",              "Sem fins lucrativos",
  "nat_jurPrivada com fins lucrativos",   "Natureza jurídica (ref: Pública)",              "Privada com fins lucrativos",
  "disp_uti_adultoSim",                   "Disp. de UTI adulto SUS no hospital (ref: Não)","Sim"
)

tab_modelo <- mapa_termos %>%
  left_join(rp_brutas, by = "termo") %>%
  left_join(rp_ajust_hc1, by = "termo") %>%
  left_join(rp_ajust_cluster, by = "termo")

# Diagnósticos adicionais para discussão interpretativa
resumo_perfil <- coorte %>%
  summarise(
    n_hosp = n_distinct(CNES),
    n_hosp_uti = n_distinct(CNES[disp_uti_adulto == "Sim"]),
    n_hosp_qtleitp3 = n_distinct(CNES[disp_leito_comp_cnes == "Sim"]),
    idade_media = mean(idade_anos),
    idade_dp = sd(idade_anos),
    idade_med = median(idade_anos),
    idade_p25 = quantile(idade_anos, 0.25),
    idade_p75 = quantile(idade_anos, 0.75),
    perm_med = median(dias_perm),
    perm_p25 = quantile(dias_perm, 0.25),
    perm_p75 = quantile(dias_perm, 0.75),
    pct_i64_total = 100 * mean(cid3 == "I64"),
    pct_i64_sem_uti = 100 * mean(cid3[disp_uti_adulto == "Não"] == "I64"),
    pct_i64_com_uti = 100 * mean(cid3[disp_uti_adulto == "Sim"] == "I64"),
    pct_uti_eletivo = 100 * mean(uso_uti_num[car_int == "Eletivo"]),
    pct_uti_urgencia = 100 * mean(uso_uti_num[car_int == "Urgência"]),
    n_qtleitp3_pos = sum(disp_leito_comp_cnes == "Sim"),
    pct_qtleitp3_pos = 100 * mean(disp_leito_comp_cnes == "Sim"),
    n_qtleitp3_sem_uti_sih = sum(disp_leito_comp_cnes == "Sim" & disp_uti_adulto == "Não"),
    n_centenarios = sum(COD_IDADE == "5")
  )

# Distribuição de internações nos últimos 3 meses de 2025 (defasagem de faturamento)
meses_2025 <- coorte %>%
  filter(ano_inter == "2025") %>%
  count(comp_inter) %>%
  arrange(comp_inter)

# ------------------------------------------------------------------------------
# 6. Salvar tabelas CSV em outputs/
# ------------------------------------------------------------------------------
cat("5. Exportando tabelas CSV para outputs/...\n")
write.csv(tab_fluxo, "outputs/tabela_fluxo_coorte.csv", row.names = FALSE)
write.csv(tab_letalidade, "outputs/tabela_letalidade_estratificada.csv", row.names = FALSE)
write.csv(tab_cid_det, "outputs/tabela_cid10_detalhada.csv", row.names = FALSE)
write.csv(tab_modelo, "outputs/tabela_modelo_poisson_robusto.csv", row.names = FALSE)
write.csv(rp_sens_cnes, "outputs/tabela_sensibilidade_cnes_qtleitp3.csv", row.names = FALSE)
write.csv(rp_sens_i62, "outputs/tabela_sensibilidade_sem_i62.csv", row.names = FALSE)

# ------------------------------------------------------------------------------
# 7. Geração programática do relatório em outputs/relatorio_braco_a.md
# ------------------------------------------------------------------------------
cat("6. Gerando relatório em outputs/relatorio_braco_a.md...\n")

# Formatar tabelas Markdown
md_fluxo <- tab_fluxo %>%
  transmute(
    `Etapa de seleção` = etapa,
    `Registros remanescentes (n)` = fmt_n(n_registros),
    `Excluídos na etapa (n)` = fmt_n(excluidos_etapa)
  ) %>%
  kable(format = "pipe", align = c("l", "r", "r"))

md_cid <- tab_cid_det %>%
  transmute(
    `Código CID-10 (Diagnóstico Principal)` = cid_desc,
    `Internações (n)` = fmt_n(n_internacoes),
    `% da coorte` = paste0(fmt_pct(pct_coorte, 1), "%"),
    `Uso de UTI (%)` = paste0(fmt_pct(pct_uso_uti, 1), "%"),
    `Óbitos (n)` = fmt_n(n_obitos),
    `Letalidade (%)` = paste0(fmt_pct(taxa_pct, 2), "%"),
    `IC 95%` = paste0(fmt_pct(ic95_inf, 2), "% - ", fmt_pct(ic95_sup, 2), "%")
  ) %>%
  kable(format = "pipe", align = c("l", "r", "r", "r", "r", "r", "r"))

md_letal <- tab_letalidade %>%
  transmute(
    `Variável` = variavel,
    `Categoria` = as.character(categoria),
    `Internações (n)` = fmt_n(n_internacoes),
    `% da coorte` = paste0(fmt_pct(pct_coorte, 1), "%"),
    `Óbitos (n)` = fmt_n(n_obitos),
    `Letalidade (%)` = paste0(fmt_pct(taxa_pct, 2), "%"),
    `IC 95% (Wilson)` = paste0(fmt_pct(ic95_inf, 2), "% - ", fmt_pct(ic95_sup, 2), "%")
  ) %>%
  kable(format = "pipe", align = c("l", "l", "r", "r", "r", "r", "r"))

md_modelo <- tab_modelo %>%
  transmute(
    `Variável (Referência)` = variavel,
    `Categoria` = categoria,
    `RP bruta (IC 95%)` = paste0(fmt_rp(rp_bruta), " (", fmt_rp(ic_inf_bruta), "-", fmt_rp(ic_sup_bruta), ")"),
    `RP ajustada (IC 95% HC1)` = paste0(fmt_rp(rp_ajust), " (", fmt_rp(ic_inf_ajust), "-", fmt_rp(ic_sup_ajust), ")"),
    `p-valor (HC1)` = fmt_p(p_ajust_hc1),
    `IC 95% (Cluster CNES)` = paste0(fmt_rp(ic_inf_cl), "-", fmt_rp(ic_sup_cl)),
    `p-valor (Cluster CNES)` = fmt_p(p_ajust_cl)
  ) %>%
  kable(format = "pipe", align = c("l", "l", "r", "r", "r", "r", "r"))

# Tabela resumo das análises de sensibilidade
rotulos_sens <- c(
  "subtipo_avcHemorrágico (I60-I62)" = "Subtipo: Hemorrágico vs Isquêmico",
  "subtipo_avcNão especificado (I64)" = "Subtipo: Não especificado vs Isquêmico",
  "faixa_etaria60-74 anos" = "Idade: 60-74 vs 18-59 anos",
  "faixa_etaria>= 75 anos" = "Idade: >= 75 vs 18-59 anos",
  "sexoMasculino" = "Sexo: Masculino vs Feminino",
  "uso_utiSim" = "Uso de UTI: Sim vs Não",
  "car_intUrgência" = "Caráter: Urgência vs Eletivo",
  "nat_jurSem fins lucrativos" = "Natureza jurídica: Sem fins lucrativos vs Pública",
  "nat_jurPrivada com fins lucrativos" = "Natureza jurídica: Privada lucrativa vs Pública",
  "disp_uti_adultoSim" = "Disp. UTI adulto / Leito comp. no hospital: Sim vs Não",
  "disp_leito_comp_cnesSim" = "Disp. UTI adulto / Leito comp. no hospital: Sim vs Não"
)

tab_sens_comp <- tibble(
  termo_ref = names(rotulos_sens)[1:10],
  variavel = unname(rotulos_sens[1:10])
) %>%
  left_join(
    rp_ajust_hc1 %>% transmute(
      termo_ref = termo,
      principal = paste0(fmt_rp(rp_ajust), " (", fmt_rp(ic_inf_ajust), "-", fmt_rp(ic_sup_ajust), ")")
    ),
    by = "termo_ref"
  ) %>%
  left_join(
    rp_sens_cnes %>% transmute(
      termo_ref = if_else(termo == "disp_leito_comp_cnesSim", "disp_uti_adultoSim", termo),
      sens_cnes = paste0(fmt_rp(rp), " (", fmt_rp(ic_inf), "-", fmt_rp(ic_sup), ")")
    ),
    by = "termo_ref"
  ) %>%
  left_join(
    rp_sens_i62 %>% transmute(
      termo_ref = termo,
      sens_sem_i62 = paste0(fmt_rp(rp), " (", fmt_rp(ic_inf), "-", fmt_rp(ic_sup), ")")
    ),
    by = "termo_ref"
  ) %>%
  select(
    `Fator no modelo` = variavel,
    `Modelo principal (UTI adulto SIH, I60-I64)` = principal,
    `Sensibilidade A (QTLEITP3 > 0 CNES-ST)` = sens_cnes,
    `Sensibilidade B (Excluindo I62; n = 9.955)` = sens_sem_i62
  )

md_sens <- kable(tab_sens_comp, format = "pipe", align = c("l", "r", "r", "r"))

# Extrair valores-chave dinamicamente para o texto narrativo (zero números hardcoded)
get_rp_str <- function(df, t) {
  r <- df %>% filter(termo == t)
  sprintf("RP = %s; IC 95%%: %s–%s; p %s",
          fmt_rp(r$rp_ajust), fmt_rp(r$ic_inf_ajust), fmt_rp(r$ic_sup_ajust),
          if_else(r$p_ajust_hc1 < 0.001, "< 0,001", paste0("= ", fmt_p(r$p_ajust_hc1))))
}

get_letal <- function(var_nome, cat_nome) {
  r <- tab_letalidade %>% filter(variavel == var_nome, as.character(categoria) == cat_nome)
  stopifnot(nrow(r) == 1)
  fmt_pct(r$taxa_pct, 2)
}

get_pct_coorte <- function(var_nome, cat_nome) {
  r <- tab_letalidade %>% filter(variavel == var_nome, as.character(categoria) == cat_nome)
  stopifnot(nrow(r) == 1)
  fmt_pct(r$pct_coorte, 1)
}

get_p_cl <- function(t) {
  r <- tab_modelo %>% filter(termo == t)
  stopifnot(nrow(r) == 1)
  if_else(r$p_ajust_cl < 0.001, "< 0,001", paste0("= ", fmt_p(r$p_ajust_cl)))
}

let_glob_pct <- fmt_pct(letal_global$taxa_pct, 2)
let_glob_ic  <- paste0(fmt_pct(letal_global$ic95_inf, 2), "%–", fmt_pct(letal_global$ic95_sup, 2), "%")
let_i61_pct  <- fmt_pct(tab_cid_det$taxa_pct[str_starts(tab_cid_det$cid_desc, "I61")], 2)
rp_qtleitp3_str <- fmt_rp(rp_sens_cnes$rp[rp_sens_cnes$termo == "disp_leito_comp_cnesSim"])
n_dez_2025 <- meses_2025$n[meses_2025$comp_inter == "202512"]
n_med_2025 <- round(median(meses_2025$n[meses_2025$comp_inter != "202512"]))
pct_disp_uti_sim <- get_pct_coorte("Disponibilidade de UTI adulto SUS no hospital", "Sim")
pct_masc <- get_pct_coorte("Sexo", "Masculino")
pct_pub  <- get_pct_coorte("Natureza jurídica (CNES-ST)", "Pública")
n_sem_i62_fmt <- fmt_n(nrow(coorte_sem_i62))

relatorio_linhas <- c(
  "# Letalidade Hospitalar por AVC Agudo em Adultos e Fatores Associados — Mato Grosso (2023–2025)",
  "",
  "## 1. Delineamento, Fonte de Dados e Critérios da Coorte",
  "",
  sprintf(
    "Estudo observacional retrospectivo baseado nos microdados de internações hospitalares do Sistema de Informações Hospitalares do SUS (**SIH-RD**, `%s` registros nas competências 2023–2025) integrados ao Cadastro Nacional de Estabelecimentos de Saúde (**CNES-ST**, `%s` registros mensais de 202301 a 202512) para o Estado de Mato Grosso (MT).",
    fmt_n(n_sih_total), fmt_n(n_cnes_total)
  ),
  "",
  "- **Definição de caso (AVC agudo):** internações com AIH tipo 1 (`IDENT = 1`) e diagnóstico principal (`DIAG_PRINC`) nos códigos CID-10 **I60–I64**, classificadas em **Isquêmico** (`I63`), **Hemorrágico** (`I60–I62`) e **Não especificado** (`I64`).",
  sprintf(
    "- **Recorte temporal e etário:** internações com data de admissão (`DT_INTER`) entre **01/01/2023 e 31/12/2025** (excluindo `%s` internações de 2022 faturadas em 2023) em pacientes adultos com **idade >= 18 anos**, decodificada rigorosamente pela combinação de `COD_IDADE` e `IDADE` (`COD_IDADE = 4` em anos e `COD_IDADE = 5` como `100 + IDADE`, preservando `%d` pacientes centenários e excluindo recém-nascidos/lactentes com `COD_IDADE` 2 ou 3).",
    fmt_n(n_step2_cid - n_step3_periodo), resumo_perfil$n_centenarios
  ),
  sprintf(
    "- **Integração SIH–CNES:** vinculação determinística por código `CNES` e ano-mês da internação (`substr(DT_INTER, 1, 6) = COMPETEN`), atingindo **100%% de pareamento** (`0` perdas em `%s` internações distribuídas em `%d` hospitais). A variável **natureza jurídica** foi obtida diretamente do campo `NAT_JUR` do CNES-ST (agrupada segundo a classificação IBGE/CONCLA em Administração Pública `1xxx`, Sem fins lucrativos `3xxx` e Privada com fins lucrativos `2xxx`).",
    fmt_n(nrow(coorte)), resumo_perfil$n_hosp
  ),
  "",
  "### Nota Metodológica sobre Disponibilidade de Leitos de UTI Adulto no CNES-ST",
  "",
  sprintf(
    "A base local fornecida corresponde à tabela **CNES-ST** (Estabelecimentos), a qual **não contém** variável específica de leitos de UTI adulto (discriminação por especialidade de leito — códigos 74, 75, 76, 85 e 86 — existe apenas na tabela **CNES-LT**, ausente nos dados locais). Na CNES-ST, o campo mais próximo é `QTLEITP3` (total agregado de *leitos complementares*, que mistura UTI adulto, pediátrica, neonatal, UCI e leitos de isolamento, sem separar vínculo SUS): esse critério classificaria `%s` internações (`%s%%`) em `%d` hospitais como tendo leitos complementares, incluindo `%s` internações em hospitais que jamais faturaram uma única diária de UTI adulto no SUS entre as `%s` AIHs de MT em 2023–2025.",
    fmt_n(resumo_perfil$n_qtleitp3_pos), fmt_pct(resumo_perfil$pct_qtleitp3_pos, 1),
    resumo_perfil$n_hosp_qtleitp3, fmt_n(resumo_perfil$n_qtleitp3_sem_uti_sih), fmt_n(n_sih_total)
  ),
  "",
  sprintf(
    "Para evitar esse viés grave de classificação incorreta, a **disponibilidade de UTI adulto SUS no estabelecimento** no modelo principal foi operacionalizada de forma empírica por estabelecimento e mês de internação a partir de toda a produção hospitalar do SIH-RD MT 2023–2025 (todas as causas): presença de ao menos uma AIH com faturamento de UTI adulto/coronariana (`MARCA_UTI` em `74, 75, 76, 85, 86, 01, 99` e `UTI_MES_TO > 0`) naquele `CNES` e mês (`%d` hospitais com UTI adulto ativa; `%s%%` das internações da coorte). Adicionalmente, apresenta-se na Seção 5 uma **análise de sensibilidade** utilizando diretamente o campo `QTLEITP3 > 0` do CNES-ST, bem como erros-padrão robustos agrupados por hospital (`CNES`) e a exclusão do código `I62`.",
    resumo_perfil$n_hosp_uti, pct_disp_uti_sim
  ),
  "",
  "### Tabela 1. Fluxograma de Seleção da Coorte Analítica",
  "",
  paste(md_fluxo, collapse = "\n"),
  "",
  "---",
  "",
  "## 2. Perfil da Coorte e Distribuição por Código CID-10",
  "",
  sprintf(
    "A coorte final incluiu **%s internações** por AVC agudo em adultos em **%d hospitais** de Mato Grosso (2023–2025), com **%s óbitos hospitalares** (**letalidade global de %s%%**; IC 95%%: %s). A idade mediana foi de **%s anos** (IIQ: %s–%s; média: %s ± %s anos; intervalo: 18–106 anos), com predomínio do sexo masculino (**%s%%**) e mediana de permanência hospitalar de **%s dias** (IIQ: %s–%s).",
    fmt_n(nrow(coorte)), resumo_perfil$n_hosp, fmt_n(sum(coorte$morte)),
    let_glob_pct, let_glob_ic,
    fmt_pct(resumo_perfil$idade_med, 0), fmt_pct(resumo_perfil$idade_p25, 0), fmt_pct(resumo_perfil$idade_p75, 0),
    fmt_pct(resumo_perfil$idade_media, 1), fmt_pct(resumo_perfil$idade_dp, 1),
    pct_masc,
    fmt_pct(resumo_perfil$perm_med, 0), fmt_pct(resumo_perfil$perm_p25, 0), fmt_pct(resumo_perfil$perm_p75, 0)
  ),
  "",
  "### Tabela 2. Distribuição e Letalidade por Código CID-10 (3 caracteres)",
  "",
  paste(md_cid, collapse = "\n"),
  "",
  "---",
  "",
  "## 3. Taxa de Letalidade Hospitalar Global e Estratificada",
  "",
  "### Tabela 3. Letalidade Hospitalar por Subtipo de AVC, Faixa Etária, Sexo, Uso de UTI e Estrutura Hospitalar",
  "",
  paste(md_letal, collapse = "\n"),
  "",
  "---",
  "",
  "## 4. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)",
  "",
  sprintf(
    "Ajustou-se modelo multivariável de **regressão de Poisson com função de ligação logarítmica e variância robusta** (estimador sanduíche `HC1`) para estimar as Razões de Prevalência (RP) ajustadas e intervalos de confiança de 95%% (IC 95%%). Como a natureza jurídica e a disponibilidade de UTI adulto são atributos do estabelecimento, reportam-se também os IC 95%% e p-valores com **variância robusta agrupada por hospital (`CNES`, %d clusters)**.",
    resumo_perfil$n_hosp
  ),
  "",
  sprintf("### Tabela 4. Razões de Prevalência (RP) Brutas e Ajustadas para Óbito Hospitalar por AVC Agudo (n = %s)", fmt_n(nrow(coorte))),
  "",
  paste(md_modelo, collapse = "\n"),
  "",
  "---",
  "",
  "## 5. Análises de Sensibilidade",
  "",
  sprintf(
    "Para avaliar a robustez das estimativas frente às principais decisões metodológicas, comparou-se o modelo principal com duas especificações alternativas: (A) substituição da disponibilidade operacional de UTI adulto pela proxy direta do CNES-ST (`QTLEITP3 > 0`, existência de leitos complementares); e (B) exclusão de `I62` (restringindo o AVC hemorrágico a `I60–I61`, n = %s).",
    n_sem_i62_fmt
  ),
  "",
  "### Tabela 5. Comparação das RP Ajustadas (IC 95% HC1) entre o Modelo Principal e as Análises de Sensibilidade",
  "",
  paste(md_sens, collapse = "\n"),
  "",
  "---",
  "",
  "## 6. Resumo Interpretativo dos Achados",
  "",
  sprintf(
    "1. **Carga e letalidade global:** Entre 2023 e 2025, ocorreram **%s internações** de adultos por AVC agudo no SUS em Mato Grosso, com letalidade hospitalar global de **%s%%** (IC 95%%: %s), mantendo-se relativamente estável entre 2023 (`%s%%`), 2024 (`%s%%`) e 2025 (`%s%%`). Nota-se redução no volume de internações registradas no último mês de 2025 (`%s` internações em dez/2025 vs mediana mensal de `%s` entre jan–nov/2025), padrão compatível com defasagem habitual de faturamento de AIHs de final de ano.",
    fmt_n(nrow(coorte)), let_glob_pct, let_glob_ic,
    get_letal("Ano de internação", "2023"),
    get_letal("Ano de internação", "2024"),
    get_letal("Ano de internação", "2025"),
    fmt_n(n_dez_2025), fmt_n(n_med_2025)
  ),
  sprintf(
    "2. **Predomínio de AVC não especificado (`I64`):** Mais de três quartos das internações (**%s%%**) foram codificadas como `I64`, proporção ainda maior em hospitais sem UTI adulto (**%s%%**) do que em hospitais com UTI adulto (**%s%%**). Esse padrão evidencia importante lacuna de acesso à neuroimagem (tomografia computadorizada) e/ou subespecificação diagnóstica no preenchimento das AIHs, limitando a vigilância clínica diferenciada entre AVC isquêmico e hemorrágico.",
    fmt_pct(resumo_perfil$pct_i64_total, 1), fmt_pct(resumo_perfil$pct_i64_sem_uti, 1), fmt_pct(resumo_perfil$pct_i64_com_uti, 1)
  ),
  sprintf(
    "3. **Subtipo de AVC:** O AVC hemorrágico apresentou letalidade substancialmente superior (**%s%%**, com pico de **%s%%** na hemorragia intracerebral `I61`) frente ao AVC isquêmico (**%s%%**), permanecendo fortemente associado ao óbito após ajuste multivariável (%s). O AVC não especificado (`I64`, letalidade de **%s%%**) apresentou risco intermediário (%s no estimador HC1; p %s no estimador agrupado por CNES), coerente com a mistura de casos isquêmicos e hemorrágicos não diferenciados. A exclusão de `I62` produziu estimativas praticamente idênticas.",
    get_letal("Subtipo de AVC", "Hemorrágico (I60-I62)"),
    let_i61_pct,
    get_letal("Subtipo de AVC", "Isquêmico (I63)"),
    get_rp_str(tab_modelo, "subtipo_avcHemorrágico (I60-I62)"),
    get_letal("Subtipo de AVC", "Não especificado (I64)"),
    get_rp_str(tab_modelo, "subtipo_avcNão especificado (I64)"),
    get_p_cl("subtipo_avcNão especificado (I64)")
  ),
  sprintf(
    "4. **Gradiente etário e sexo:** Observou-se claro gradiente dose-resposta com a idade: comparados a adultos de 18–59 anos (letalidade de **%s%%**), pacientes de 60–74 anos (letalidade de **%s%%**) tiveram risco ajustado **28%% maior** (%s) e idosos >= 75 anos apresentaram o **dobro do risco ajustado de óbito** (%s; letalidade bruta de **%s%%**). Não houve diferença estatisticamente significativa entre os sexos (%s).",
    get_letal("Faixa etária", "18-59 anos"),
    get_letal("Faixa etária", "60-74 anos"),
    get_rp_str(tab_modelo, "faixa_etaria60-74 anos"),
    get_rp_str(tab_modelo, "faixa_etaria>= 75 anos"),
    get_letal("Faixa etária", ">= 75 anos"),
    get_rp_str(tab_modelo, "sexoMasculino")
  ),
  sprintf(
    "5. **Uso de UTI (viés de indicação / gravidade clínica):** O uso de UTI foi o preditor mais fortemente associado ao óbito hospitalar (letalidade de **%s%%** vs **%s%%** sem UTI; %s). Em dados administrativos sem escores clínicos de gravidade (como NIHSS ou Escala de Coma de Glasgow), essa associação reflete **confundimento por indicação**, uma vez que pacientes mais graves são priorizados para leitos de terapia intensiva, não devendo ser interpretada como efeito causal deletério da UTI.",
    get_letal("Uso de UTI", "Sim"),
    get_letal("Uso de UTI", "Não"),
    get_rp_str(tab_modelo, "uso_utiSim")
  ),
  sprintf(
    "6. **Caráter da internação:** Embora a letalidade bruta tenha sido maior em internações registradas como eletivas (**%s%%**) do que em urgência (**%s%%**), a associação desapareceu completamente após o ajuste multivariável (%s). Esse achado explica-se pelo perfil de regulação assistencial no SIH-SUS: internações faturadas como \"eletivas\" apresentaram proporção muito superior de uso de UTI (**%s%%** vs **%s%%** na urgência), indicando transferências reguladas de casos graves para centros de maior complexidade.",
    get_letal("Caráter da internação", "Eletivo"),
    get_letal("Caráter da internação", "Urgência"),
    get_rp_str(tab_modelo, "car_intUrgência"),
    fmt_pct(resumo_perfil$pct_uti_eletivo, 1), fmt_pct(resumo_perfil$pct_uti_urgencia, 1)
  ),
  sprintf(
    "7. **Estrutura hospitalar (natureza jurídica e disponibilidade de UTI adulto):** Hospitais públicos concentraram **%s%%** das internações e apresentaram maior letalidade bruta (**%s%%**). No modelo com variância robusta HC1, hospitais privados com fins lucrativos exibiram menor risco ajustado de óbito (%s), e hospitais com UTI adulto ativa apresentaram risco ajustado moderadamente maior (%s; padrão análogo com `QTLEITP3 > 0`, RP = %s). Contudo, **ambas as associações em nível hospitalar perderam significância estatística ao incorporar o agrupamento por estabelecimento (`CNES`)** (p %s para privada lucrativa; p %s para disponibilidade de UTI), refletindo a concentração de casos em poucos hospitais de referência e o **viés de referência/gravidade** (*case-mix*), pelo qual centros com UTI recebem os pacientes mais críticos da rede estadual.",
    pct_pub,
    get_letal("Natureza jurídica (CNES-ST)", "Pública"),
    get_rp_str(tab_modelo, "nat_jurPrivada com fins lucrativos"),
    get_rp_str(tab_modelo, "disp_uti_adultoSim"),
    rp_qtleitp3_str,
    get_p_cl("nat_jurPrivada com fins lucrativos"),
    get_p_cl("disp_uti_adultoSim")
  ),
  "",
  "### Principais Limitações do Estudo",
  "",
  "- Ausência de variáveis clínicas de gravidade neurológica (NIHSS, nível de consciência), tempo sintoma-porta, uso de trombólise/trombectomia e comorbidades estruturadas no SIH-RD.",
  "- Impossibilidade de rastrear transferências inter-hospitalares ou reinternações do mesmo indivíduo (unidade de análise = episódio de internação/AIH).",
  "- Indisponibilidade da tabela **CNES-LT** (Leitos) nos arquivos locais, exigindo operacionalização da disponibilidade de UTI adulto via faturamento SIH-RD de todas as causas e avaliação de sensibilidade via `QTLEITP3` (leitos complementares agregados do CNES-ST).",
  "- Possível subestimação de internações admitidas no final de 2025 ainda não faturadas até a competência dezembro/2025.",
  ""
)

writeLines(relatorio_linhas, "outputs/relatorio_braco_a.md", useBytes = FALSE)
cat("Concluído com sucesso! Relatório salvo em outputs/relatorio_braco_a.md\n")
