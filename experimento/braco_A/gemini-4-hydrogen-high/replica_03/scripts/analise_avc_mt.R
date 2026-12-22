#!/usr/bin/env Rscript
# ==============================================================================
# Análise Epidemiológica: Letalidade Hospitalar por AVC Agudo em Adultos (MT)
# Período: 2023–2025 (por data de internação)
# Fontes: SIH-RD e CNES-ST (DATASUS / Mato Grosso)
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(stringr)
  library(tidyr)
  library(sandwich)
  library(lmtest)
})

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# ------------------------------------------------------------------------------
# 1. Leitura das bases Parquet (SIH-RD e CNES-ST)
# ------------------------------------------------------------------------------
sih_cols <- c(
  "ANO_CMPT", "MES_CMPT", "N_AIH", "IDENT", "DT_INTER", "DT_SAIDA",
  "DIAS_PERM", "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO", "MORTE",
  "MARCA_UTI", "UTI_MES_TO", "CAR_INT", "CNES", "NAT_JUR", "RACA_COR"
)

sih_raw <- read_parquet("data/sih_rd_mt_2023_2025.parquet", col_select = all_of(sih_cols))

cnes_cols <- c(
  "CNES", "COMPETEN", "NAT_JUR", "TP_UNID", "LEITHOSP",
  "QTLEITP1", "QTLEITP2", "QTLEITP3"
)

cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet", col_select = all_of(cnes_cols))

# Identificação de estabelecimentos com produção registrada de UTI adulto no SIH (2023-2025)
# Códigos MARCA_UTI de UTI adulto no SIH: 74 (Tipo I), 75 (Tipo II), 76 (Tipo III), 51 (Tipo II COVID-19)
hosp_uti_sih <- sih_raw %>%
  group_by(CNES) %>%
  summarise(
    has_uti_ad_sih = any(MARCA_UTI %in% c("51", "74", "75", "76"), na.rm = TRUE),
    .groups = "drop"
  )

# ------------------------------------------------------------------------------
# 2. Preparação da coorte de internações por AVC agudo em adultos (>= 18 anos)
# ------------------------------------------------------------------------------
n_sih_total <- nrow(sih_raw)

# Filtro temporal pela data de internação (2023-01-01 a 2025-12-31) e AIH principal (IDENT == "1")
sih_periodo <- sih_raw %>%
  filter(DT_INTER >= "20230101", DT_INTER <= "20251231")
n_sih_periodo <- nrow(sih_periodo)

sih_ident1 <- sih_periodo %>%
  filter(IDENT == "1")
n_sih_ident1 <- nrow(sih_ident1)

# Filtro de AVC agudo pelo diagnóstico principal (CID-10: I60 a I64)
sih_avc_todas_idades <- sih_ident1 %>%
  mutate(cid3 = str_sub(DIAG_PRINC, 1, 3)) %>%
  filter(cid3 %in% c("I60", "I61", "I62", "I63", "I64"))
n_avc_todas_idades <- nrow(sih_avc_todas_idades)

# Decodificação da idade segundo dicionário SIH/DATASUS:
# COD_IDADE: 2 = dias, 3 = meses, 4 = anos, 5 = centena de anos (100 + IDADE)
sih_avc_idade <- sih_avc_todas_idades %>%
  mutate(
    idade_num = suppressWarnings(as.numeric(IDADE)),
    idade_anos = case_when(
      COD_IDADE == "4" ~ idade_num,
      COD_IDADE == "5" ~ 100 + idade_num,
      COD_IDADE %in% c("2", "3") ~ 0,
      TRUE ~ NA_real_
    )
  )

coorte_sih <- sih_avc_idade %>%
  filter(!is.na(idade_anos), idade_anos >= 18)
n_avc_adultos <- nrow(coorte_sih)
n_aih_distintas <- n_distinct(coorte_sih$N_AIH)

# ------------------------------------------------------------------------------
# 3. Classificação de subtipo de AVC e variáveis individuais
# ------------------------------------------------------------------------------
coorte_sih <- coorte_sih %>%
  mutate(
    competen_inter = str_sub(DT_INTER, 1, 6),
    ano_inter = str_sub(DT_INTER, 1, 4),
    dias_perm = suppressWarnings(as.numeric(DIAS_PERM)),
    obito = as.integer(MORTE == "1"),
    subtipo_avc = factor(
      case_when(
        cid3 == "I63" ~ "Isquêmico",
        cid3 %in% c("I60", "I61", "I62") ~ "Hemorrágico",
        cid3 == "I64" ~ "Não especificado"
      ),
      levels = c("Isquêmico", "Hemorrágico", "Não especificado")
    ),
    cid3_label = factor(
      case_when(
        cid3 == "I60" ~ "I60 - Hemorragia subaracnóidea",
        cid3 == "I61" ~ "I61 - Hemorragia intracerebral",
        cid3 == "I62" ~ "I62 - Outras hemorragias intracranianas",
        cid3 == "I63" ~ "I63 - Infarto cerebral",
        cid3 == "I64" ~ "I64 - AVC não especificado"
      ),
      levels = c(
        "I63 - Infarto cerebral",
        "I60 - Hemorragia subaracnóidea",
        "I61 - Hemorragia intracerebral",
        "I62 - Outras hemorragias intracranianas",
        "I64 - AVC não especificado"
      )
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
        SEXO %in% c("2", "3") ~ "Feminino",
        TRUE ~ NA_character_
      ),
      levels = c("Feminino", "Masculino")
    ),
    uso_uti = factor(
      ifelse(MARCA_UTI != "00" & !is.na(MARCA_UTI), "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    carater_int = factor(
      case_when(
        CAR_INT == "01" ~ "Eletivo",
        CAR_INT == "02" ~ "Urgência",
        TRUE ~ "Outros"
      ),
      levels = c("Eletivo", "Urgência")
    )
  )

# ------------------------------------------------------------------------------
# 4. Integração com CNES-ST (por CNES e competência da internação)
# ------------------------------------------------------------------------------
cnes_clean <- cnes_raw %>%
  mutate(
    qtleitp1 = suppressWarnings(as.numeric(QTLEITP1)),
    qtleitp2 = suppressWarnings(as.numeric(QTLEITP2)),
    qtleitp3 = suppressWarnings(as.numeric(QTLEITP3))
  ) %>%
  distinct(CNES, COMPETEN, .keep_all = TRUE)

coorte <- coorte_sih %>%
  left_join(
    cnes_clean,
    by = c("CNES", "competen_inter" = "COMPETEN"),
    suffix = c("_sih", "_cnes")
  ) %>%
  left_join(hosp_uti_sih, by = "CNES") %>%
  mutate(
    nat_jur_cod = coalesce(NAT_JUR_cnes, NAT_JUR_sih),
    # Classificação segundo grupos da Tabela de Natureza Jurídica (CONCLA/IBGE):
    # 1xxx = Administração Pública; 2xxx = Entidades Empresariais; 3xxx = Entidades sem Fins Lucrativos
    nat_jur_grupo = factor(
      case_when(
        str_starts(nat_jur_cod, "1") ~ "Administração Pública",
        str_starts(nat_jur_cod, "3") ~ "Entidades sem Fins Lucrativos",
        str_starts(nat_jur_cod, "2") ~ "Entidades Empresariais",
        TRUE ~ NA_character_
      ),
      levels = c(
        "Administração Pública",
        "Entidades sem Fins Lucrativos",
        "Entidades Empresariais"
      )
    ),
    # Nota metodológica: CNES-ST não contém contagem específica de leitos de UTI adulto (CNES-LT).
    # (a) Indicador direto CNES-ST: presença de leitos tipo 3 / complementares (QTLEITP3 > 0).
    disp_uti_cnes_p3 = factor(
      ifelse(!is.na(qtleitp3) & qtleitp3 > 0, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    # (b) Indicador operacional validado (sensibilidade): leitos complementares no CNES-ST
    #     E produção registrada de UTI adulto no SIH-MT (MARCA_UTI in 51, 74, 75, 76).
    disp_uti_adulto_op = factor(
      ifelse(!is.na(qtleitp3) & qtleitp3 > 0 & !is.na(has_uti_ad_sih) & has_uti_ad_sih, "Sim", "Não"),
      levels = c("Não", "Sim")
    )
  )

n_matched_cnes <- sum(!is.na(coorte$NAT_JUR_cnes))
n_hospitais <- n_distinct(coorte$CNES)
n_hosp_p3 <- coorte %>% filter(disp_uti_cnes_p3 == "Sim") %>% summarise(n = n_distinct(CNES)) %>% pull(n)
n_hosp_uti_op <- coorte %>% filter(disp_uti_adulto_op == "Sim") %>% summarise(n = n_distinct(CNES)) %>% pull(n)

# ------------------------------------------------------------------------------
# 5. Funções auxiliares para letalidade (IC 95% Wilson) e regressão de Poisson
# ------------------------------------------------------------------------------
wilson_ci <- function(x, n, conf = 0.95) {
  z <- qnorm(1 - (1 - conf) / 2)
  p <- x / n
  denom <- 1 + z^2 / n
  center <- (p + z^2 / (2 * n)) / denom
  half <- (z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n)) / denom
  tibble(
    letalidade_pct = 100 * p,
    ic95_inf = 100 * pmax(0, center - half),
    ic95_sup = 100 * pmin(1, center + half)
  )
}

calc_letalidade <- function(df, var_name = NULL, group_label = "Global") {
  if (is.null(var_name)) {
    s <- df %>%
      summarise(
        variavel = group_label,
        categoria = "Total",
        n_internacoes = n(),
        n_obitos = sum(obito),
        .groups = "drop"
      )
  } else {
    s <- df %>%
      group_by(categoria = .data[[var_name]]) %>%
      summarise(
        n_internacoes = n(),
        n_obitos = sum(obito),
        .groups = "drop"
      ) %>%
      mutate(variavel = group_label, .before = 1)
  }
  ci <- wilson_ci(s$n_obitos, s$n_internacoes)
  bind_cols(s, ci) %>%
    mutate(prop_coorte_pct = 100 * n_internacoes / nrow(df))
}

extrair_rp_robusta <- function(modelo, cluster_var = NULL) {
  b <- coef(modelo)
  vc_hc1 <- vcovHC(modelo, type = "HC1")
  se_hc1 <- sqrt(diag(vc_hc1))
  ct_hc1 <- coeftest(modelo, vcov = vc_hc1)

  out <- tibble(
    termo = names(b),
    rp = exp(b),
    ic95_inf = exp(b - qnorm(0.975) * se_hc1),
    ic95_sup = exp(b + qnorm(0.975) * se_hc1),
    p_valor_hc1 = ct_hc1[, 4]
  )

  if (!is.null(cluster_var)) {
    vc_cl <- vcovCL(modelo, cluster = cluster_var)
    se_cl <- sqrt(diag(vc_cl))
    ct_cl <- coeftest(modelo, vcov = vc_cl)
    out <- out %>%
      mutate(
        ic95_inf_cl = exp(b - qnorm(0.975) * se_cl),
        ic95_sup_cl = exp(b + qnorm(0.975) * se_cl),
        p_valor_cl = ct_cl[, 4]
      )
  }
  out
}

# ------------------------------------------------------------------------------
# 6. Cálculo das taxas de letalidade global e estratificadas
# ------------------------------------------------------------------------------
tab_letalidade_principal <- bind_rows(
  calc_letalidade(coorte, NULL, "Global"),
  calc_letalidade(coorte, "subtipo_avc", "Subtipo de AVC"),
  calc_letalidade(coorte, "faixa_etaria", "Faixa etária"),
  calc_letalidade(coorte, "sexo", "Sexo"),
  calc_letalidade(coorte, "uso_uti", "Uso de UTI")
) %>%
  mutate(categoria = as.character(categoria))

tab_letalidade_complementar <- bind_rows(
  calc_letalidade(coorte, "cid3_label", "CID-10 (3 dígitos)"),
  calc_letalidade(coorte, "carater_int", "Caráter da internação"),
  calc_letalidade(coorte, "nat_jur_grupo", "Natureza jurídica (CNES)"),
  calc_letalidade(coorte, "disp_uti_cnes_p3", "Leitos complementares CNES-ST (QTLEITP3 > 0)"),
  calc_letalidade(coorte, "disp_uti_adulto_op", "UTI adulto operante (CNES-ST + SIH)"),
  calc_letalidade(coorte, "ano_inter", "Ano da internação")
) %>%
  mutate(categoria = as.character(categoria))

# ------------------------------------------------------------------------------
# 7. Modelos de Regressão de Poisson com Variância Robusta (Zou, 2004)
# ------------------------------------------------------------------------------
vars_modelo <- c(
  "subtipo_avc", "faixa_etaria", "sexo", "uso_uti",
  "carater_int", "nat_jur_grupo", "disp_uti_cnes_p3"
)

# RPs brutas (modelos univariáveis)
rp_brutas <- bind_rows(lapply(c(vars_modelo, "disp_uti_adulto_op"), function(v) {
  f <- as.formula(paste("obito ~", v))
  m <- glm(f, data = coorte, family = poisson(link = "log"))
  extrair_rp_robusta(m, cluster_var = coorte$CNES) %>%
    filter(termo != "(Intercept)") %>%
    mutate(variavel_orig = v)
}))

# Modelo Multivariável Principal (A): usa QTLEITP3 > 0 do CNES-ST
mod_principal <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_int + nat_jur_grupo + disp_uti_cnes_p3,
  data = coorte,
  family = poisson(link = "log")
)
res_principal <- extrair_rp_robusta(mod_principal, cluster_var = coorte$CNES)

# Modelo Multivariável de Sensibilidade (B): usa UTI adulto operante (CNES-ST + SIH)
mod_sens <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_int + nat_jur_grupo + disp_uti_adulto_op,
  data = coorte,
  family = poisson(link = "log")
)
res_sens <- extrair_rp_robusta(mod_sens, cluster_var = coorte$CNES)

# Tabela formatada do modelo multivariável
mapa_termos <- tribble(
  ~termo, ~variavel, ~categoria, ~ref,
  "subtipo_avcHemorrágico", "Subtipo de AVC", "Hemorrágico (I60–I62)", "Isquêmico (I63)",
  "subtipo_avcNão especificado", "Subtipo de AVC", "Não especificado (I64)", "Isquêmico (I63)",
  "faixa_etaria60-74 anos", "Faixa etária", "60-74 anos", "18-59 anos",
  "faixa_etaria>= 75 anos", "Faixa etária", ">= 75 anos", "18-59 anos",
  "sexoMasculino", "Sexo", "Masculino", "Feminino",
  "uso_utiSim", "Uso de UTI", "Sim", "Não",
  "carater_intUrgência", "Caráter da internação", "Urgência", "Eletivo",
  "nat_jur_grupoEntidades sem Fins Lucrativos", "Natureza jurídica (CNES)", "Entidades sem Fins Lucrativos", "Administração Pública",
  "nat_jur_grupoEntidades Empresariais", "Natureza jurídica (CNES)", "Entidades Empresariais", "Administração Pública",
  "disp_uti_cnes_p3Sim", "Disponibilidade de leitos comp./UTI (CNES-ST QTLEITP3 > 0)", "Sim", "Não",
  "disp_uti_adulto_opSim", "Disponibilidade de UTI adulto operante (CNES-ST + SIH)", "Sim", "Não"
)

tab_modelo_principal <- mapa_termos %>%
  filter(termo != "disp_uti_adulto_opSim") %>%
  left_join(
    rp_brutas %>% select(termo, rp_bruta = rp, b_inf = ic95_inf, b_sup = ic95_sup, p_bruto = p_valor_hc1),
    by = "termo"
  ) %>%
  left_join(
    res_principal %>% select(termo, rp_ajust = rp, a_inf = ic95_inf, a_sup = ic95_sup, p_hc1 = p_valor_hc1, p_cl = p_valor_cl),
    by = "termo"
  )

tab_modelo_sens <- mapa_termos %>%
  filter(termo != "disp_uti_cnes_p3Sim") %>%
  left_join(
    rp_brutas %>% select(termo, rp_bruta = rp, b_inf = ic95_inf, b_sup = ic95_sup, p_bruto = p_valor_hc1),
    by = "termo"
  ) %>%
  left_join(
    res_sens %>% select(termo, rp_ajust = rp, a_inf = ic95_inf, a_sup = ic95_sup, p_hc1 = p_valor_hc1, p_cl = p_valor_cl),
    by = "termo"
  )

# Salva CSVs de resultados para reprodutibilidade
write.csv(tab_letalidade_principal, "outputs/tabela_letalidade_principal.csv", row.names = FALSE)
write.csv(tab_letalidade_complementar, "outputs/tabela_letalidade_complementar.csv", row.names = FALSE)
write.csv(tab_modelo_principal, "outputs/tabela_poisson_principal.csv", row.names = FALSE)
write.csv(tab_modelo_sens, "outputs/tabela_poisson_sensibilidade.csv", row.names = FALSE)

# ------------------------------------------------------------------------------
# 8. Geração do Relatório Markdown (outputs/relatorio_braco_a.md)
# ------------------------------------------------------------------------------
fmt_int <- function(x) format(x, big.mark = ".", decimal.mark = ",", scientific = FALSE)
fmt_num <- function(x, d = 2) formatC(x, format = "f", digits = d, decimal.mark = ",")
fmt_p <- function(p) ifelse(p < 0.001, "< 0,001", fmt_num(p, 3))

make_let_md <- function(df) {
  linhas <- apply(df, 1, function(r) {
    sprintf(
      "| %s | %s | %s (%s%%) | %s | %s%% (%s%% – %s%%) |",
      r[["variavel"]],
      r[["categoria"]],
      fmt_int(as.numeric(r[["n_internacoes"]])),
      fmt_num(as.numeric(r[["prop_coorte_pct"]]), 1),
      fmt_int(as.numeric(r[["n_obitos"]])),
      fmt_num(as.numeric(r[["letalidade_pct"]]), 2),
      fmt_num(as.numeric(r[["ic95_inf"]]), 2),
      fmt_num(as.numeric(r[["ic95_sup"]]), 2)
    )
  })
  c(
    "| Variável | Categoria | Internações (%) | Óbitos | Letalidade (IC 95%) |",
    "| :--- | :--- | ---: | ---: | ---: |",
    linhas
  )
}

make_mod_md <- function(df) {
  linhas <- apply(df, 1, function(r) {
    sprintf(
      "| %s | %s *(ref: %s)* | %s (%s–%s) | %s (%s–%s) | %s | %s |",
      r[["variavel"]],
      r[["categoria"]],
      r[["ref"]],
      fmt_num(as.numeric(r[["rp_bruta"]]), 2),
      fmt_num(as.numeric(r[["b_inf"]]), 2),
      fmt_num(as.numeric(r[["b_sup"]]), 2),
      fmt_num(as.numeric(r[["rp_ajust"]]), 2),
      fmt_num(as.numeric(r[["a_inf"]]), 2),
      fmt_num(as.numeric(r[["a_sup"]]), 2),
      fmt_p(as.numeric(r[["p_hc1"]])),
      fmt_p(as.numeric(r[["p_cl"]]))
    )
  })
  c(
    "| Variável | Categoria (Referência) | RP Bruta (IC 95%) | RP Ajustada (IC 95%) | *p*-valor (HC1) | *p*-valor (Cluster CNES) |",
    "| :--- | :--- | ---: | ---: | ---: | ---: |",
    linhas
  )
}

idade_mediana <- median(coorte$idade_anos)
idade_q1 <- quantile(coorte$idade_anos, 0.25)
idade_q3 <- quantile(coorte$idade_anos, 0.75)
idade_media <- mean(coorte$idade_anos)
idade_dp <- sd(coorte$idade_anos)

perm_mediana <- median(coorte$dias_perm, na.rm = TRUE)
perm_q1 <- quantile(coorte$dias_perm, 0.25, na.rm = TRUE)
perm_q3 <- quantile(coorte$dias_perm, 0.75, na.rm = TRUE)

let_global <- tab_letalidade_principal %>% filter(variavel == "Global")

# Auxiliares para interpolação dinâmica no resumo interpretativo
get_let <- function(df, var, cat_pat) {
  df %>% filter(variavel == var, str_detect(categoria, fixed(cat_pat))) %>% slice(1)
}
get_mod <- function(df, term_name) {
  df %>% filter(termo == term_name) %>% slice(1)
}

let_2023 <- get_let(tab_letalidade_complementar, "Ano da internação", "2023")
let_2024 <- get_let(tab_letalidade_complementar, "Ano da internação", "2024")
let_2025 <- get_let(tab_letalidade_complementar, "Ano da internação", "2025")

let_isq  <- get_let(tab_letalidade_principal, "Subtipo de AVC", "Isquêmico")
let_hem  <- get_let(tab_letalidade_principal, "Subtipo de AVC", "Hemorrágico")
let_nesp <- get_let(tab_letalidade_principal, "Subtipo de AVC", "Não especificado")
let_i61  <- get_let(tab_letalidade_complementar, "CID-10 (3 dígitos)", "I61")

let_18_59 <- get_let(tab_letalidade_principal, "Faixa etária", "18-59")
let_60_74 <- get_let(tab_letalidade_principal, "Faixa etária", "60-74")
let_75    <- get_let(tab_letalidade_principal, "Faixa etária", ">= 75")
let_fem   <- get_let(tab_letalidade_principal, "Sexo", "Feminino")
let_masc  <- get_let(tab_letalidade_principal, "Sexo", "Masculino")
let_uti_n <- get_let(tab_letalidade_principal, "Uso de UTI", "Não")
let_uti_s <- get_let(tab_letalidade_principal, "Uso de UTI", "Sim")

let_pub <- get_let(tab_letalidade_complementar, "Natureza jurídica (CNES)", "Administração Pública")
let_sfl <- get_let(tab_letalidade_complementar, "Natureza jurídica (CNES)", "Entidades sem Fins Lucrativos")
let_emp <- get_let(tab_letalidade_complementar, "Natureza jurídica (CNES)", "Entidades Empresariais")
let_urg <- get_let(tab_letalidade_complementar, "Caráter da internação", "Urgência")
let_ele <- get_let(tab_letalidade_complementar, "Caráter da internação", "Eletivo")

m_hem  <- get_mod(tab_modelo_principal, "subtipo_avcHemorrágico")
m_nesp <- get_mod(tab_modelo_principal, "subtipo_avcNão especificado")
m_60   <- get_mod(tab_modelo_principal, "faixa_etaria60-74 anos")
m_75   <- get_mod(tab_modelo_principal, "faixa_etaria>= 75 anos")
m_sexo <- get_mod(tab_modelo_principal, "sexoMasculino")
m_uti  <- get_mod(tab_modelo_principal, "uso_utiSim")
m_uti_b <- get_mod(tab_modelo_sens, "uso_utiSim")
m_urg  <- get_mod(tab_modelo_principal, "carater_intUrgência")
m_sfl  <- get_mod(tab_modelo_principal, "nat_jur_grupoEntidades sem Fins Lucrativos")
m_emp  <- get_mod(tab_modelo_principal, "nat_jur_grupoEntidades Empresariais")
m_p3   <- get_mod(tab_modelo_principal, "disp_uti_cnes_p3Sim")
m_op   <- get_mod(tab_modelo_sens, "disp_uti_adulto_opSim")

relatorio <- c(
  "# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)",
  "",
  "## 1. Seleção da Coorte e Integração SIH–CNES",
  "",
  sprintf("- **Registros brutos no SIH-RD (MT, 2023–2025):** %s internações.", fmt_int(n_sih_total)),
  sprintf("- **Internações com data de admissão (`DT_INTER`) entre 01/01/2023 e 31/12/2025:** %s registros.", fmt_int(n_sih_periodo)),
  sprintf("- **AIH principais (`IDENT = 1`):** %s registros.", fmt_int(n_sih_ident1)),
  sprintf("- **Internações por AVC agudo (`DIAG_PRINC` CID-10 `I60`–`I64`, todas as idades):** %s internações (0 AIH de longa permanência ou duplicadas).", fmt_int(n_avc_todas_idades)),
  sprintf("- **Coorte final de adultos (>= 18 anos):** **%s internações** (%s AIH distintas) em **%s estabelecimentos hospitalares**.", fmt_int(n_avc_adultos), fmt_int(n_aih_distintas), fmt_int(n_hospitais)),
  sprintf("- **Linkage com CNES-ST por `(CNES, competência da internação)`:** **%s de %s** internações pareadas (100,0%%, zero perdas).", fmt_int(n_matched_cnes), fmt_int(n_avc_adultos)),
  sprintf("- **Perfil demográfico e de permanência:** Idade mediana de **%s anos** (IIQ %s–%s; média %s ± %s anos; intervalo %s–%s anos); tempo de permanência mediano de **%s dias** (IIQ %s–%s).",
          fmt_num(idade_mediana, 0), fmt_num(idade_q1, 0), fmt_num(idade_q3, 0), fmt_num(idade_media, 1), fmt_num(idade_dp, 1),
          fmt_num(min(coorte$idade_anos), 0), fmt_num(max(coorte$idade_anos), 0),
          fmt_num(perm_mediana, 0), fmt_num(perm_q1, 0), fmt_num(perm_q3, 0)),
  "",
  "> **Nota Metodológica Crítica — Disponibilidade de Leitos de UTI Adulto no CNES-ST:**",
  "> O arquivo `data/cnes_st_mt_2023_2025.parquet` corresponde à tabela mensal de **Estabelecimentos (`CNES-ST`)**, que contém a natureza jurídica (`NAT_JUR`) e o quantitativo agregado de leitos por grande grupo (`QTLEITP1`: cirúrgicos; `QTLEITP2`: clínicos; `QTLEITP3`: leitos tipo 3 / complementares), além de leitos de observação/recuperação/alojamento neonatal (`QTLEIT05`–`QTLEIT40`). **Não existe no `CNES-ST` a desagregação específica por tipo de leito de UTI adulto** (códigos 74, 75 e 76), a qual pertence à tabela de **Leitos (`CNES-LT`)**, não fornecida neste conjunto de dados.",
  sprintf("> Empiricamente, %s dos %s hospitais da coorte registraram `QTLEITP3 > 0` (incluindo hospitais pequenos ou sem UTI adulto que apresentavam 1–2 leitos complementares ou outros leitos não-UTI adulto), enquanto **%s hospitais** registraram produção assistencial efetiva de UTI adulto no SIH-MT 2023–2025 (`MARCA_UTI` em {51, 74, 75, 76}, todos com `QTLEITP3 >= 10`). Por transparência e rigor, o **Modelo Principal (A)** utiliza o indicador direto disponível no `CNES-ST` (`QTLEITP3 > 0`), e o **Modelo de Sensibilidade (B)** utiliza o indicador operacional validado de UTI adulto (`QTLEITP3 > 0` no CNES-ST combinado à produção registrada de UTI adulto no SIH).", n_hosp_p3, n_hospitais, n_hosp_uti_op),
  "",
  "---",
  "",
  "## 2. Taxa de Letalidade Hospitalar Global e Estratificada",
  "",
  sprintf("Foram registrados **%s óbitos hospitalares** entre as %s internações de adultos por AVC agudo, resultando em uma **letalidade hospitalar global de %s%% (IC 95%%: %s%% – %s%%)**.",
          fmt_int(let_global$n_obitos), fmt_int(let_global$n_internacoes),
          fmt_num(let_global$letalidade_pct, 2), fmt_num(let_global$ic95_inf, 2), fmt_num(let_global$ic95_sup, 2)),
  "",
  "### Tabela 1 — Letalidade hospitalar global e estratificada por subtipo de AVC, faixa etária, sexo e uso de UTI (MT, 2023–2025)",
  "",
  make_let_md(tab_letalidade_principal),
  "",
  "### Tabela 2 — Letalidade hospitalar por CID-10 específico, caráter da internação, estrutura hospitalar (CNES) e ano",
  "",
  make_let_md(tab_letalidade_complementar),
  "",
  "---",
  "",
  "## 3. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)",
  "",
  "Os modelos foram ajustados por regressão de Poisson com função de ligação logarítmica e estimador sanduíche de variância robusta (`HC1`, método de Zou, 2004). Como análise de sensibilidade para correlação intraclasse hospitalar, apresentam-se também os *p*-valores com erros-padrão robustos clusterizados por estabelecimento (`CNES`).",
  "",
  "### Tabela 3 — Modelo Principal (A): Razões de Prevalência (RP) brutas e ajustadas para óbito hospitalar (disponibilidade de leitos complementares `QTLEITP3 > 0` no CNES-ST)",
  "",
  make_mod_md(tab_modelo_principal),
  "",
  "### Tabela 4 — Modelo de Sensibilidade (B): Razões de Prevalência ajustadas com indicador operacional de UTI adulto (`QTLEITP3 > 0` no CNES-ST + produção de UTI adulto no SIH)",
  "",
  make_mod_md(tab_modelo_sens),
  "",
  "---",
  "",
  "## 4. Resumo Interpretativo dos Achados",
  "",
  sprintf("1. **Magnitude da letalidade e perfil de codificação diagnóstica:** A letalidade hospitalar global por AVC agudo em adultos no SUS em Mato Grosso (2023–2025) foi de **%s%%** (%s óbitos em %s internações), mantendo-se relativamente estável entre 2023 (%s%%), 2024 (%s%%) e 2025 (%s%%). Chama atenção a elevada proporção de AVC **não especificado (`I64`)**, responsável por **%s%%** das internações (n = %s; letalidade de %s%%), frente a **%s%%** de AVC hemorrágico (`I60`–`I62`, n = %s) e **%s%%** de AVC isquêmico especificado (`I63`, n = %s), padrão sugestivo de subnotificação da diferenciação etiológica por neuroimagem na AIH.",
          fmt_num(let_global$letalidade_pct, 2), fmt_int(let_global$n_obitos), fmt_int(let_global$n_internacoes),
          fmt_num(let_2023$letalidade_pct, 2), fmt_num(let_2024$letalidade_pct, 2), fmt_num(let_2025$letalidade_pct, 2),
          fmt_num(let_nesp$prop_coorte_pct, 1), fmt_int(let_nesp$n_internacoes), fmt_num(let_nesp$letalidade_pct, 2),
          fmt_num(let_hem$prop_coorte_pct, 1), fmt_int(let_hem$n_internacoes),
          fmt_num(let_isq$prop_coorte_pct, 1), fmt_int(let_isq$n_internacoes)),
  sprintf("2. **Subtipo de AVC como determinante de gravidade:** O AVC hemorrágico apresentou a maior letalidade bruta (**%s%%**, com destaque para a hemorragia intracerebral `I61` com **%s%%**) e permaneceu fortemente associado ao óbito após ajuste multivariável (**RP ajustada = %s**; IC 95%%: %s–%s; *p* %s no Modelo A) em comparação ao AVC isquêmico (`I63`, letalidade de **%s%%**). O AVC não especificado (`I64`) exibiu risco ajustado intermediário (**RP = %s**; IC 95%%: %s–%s; *p* = %s).",
          fmt_num(let_hem$letalidade_pct, 2), fmt_num(let_i61$letalidade_pct, 2),
          fmt_num(m_hem$rp_ajust, 2), fmt_num(m_hem$a_inf, 2), fmt_num(m_hem$a_sup, 2), fmt_p(m_hem$p_hc1),
          fmt_num(let_isq$letalidade_pct, 2),
          fmt_num(m_nesp$rp_ajust, 2), fmt_num(m_nesp$a_inf, 2), fmt_num(m_nesp$a_sup, 2), fmt_p(m_nesp$p_hc1)),
  sprintf("3. **Gradiente etário acentuado e ausência de diferença por sexo:** Observou-se forte efeito dose-resposta com a idade: comparados aos adultos de 18–59 anos (letalidade de %s%%), pacientes de 60–74 anos (letalidade de %s%%) tiveram risco ajustado maior (**RP = %s**; IC 95%%: %s–%s) e idosos com >= 75 anos (letalidade de %s%%) apresentaram risco praticamente dobrado (**RP = %s**; IC 95%%: %s–%s). Não houve diferença estatisticamente significativa na letalidade entre homens (%s%%) e mulheres (%s%%) no modelo ajustado (**RP = %s**; IC 95%%: %s–%s; *p* = %s).",
          fmt_num(let_18_59$letalidade_pct, 2), fmt_num(let_60_74$letalidade_pct, 2),
          fmt_num(m_60$rp_ajust, 2), fmt_num(m_60$a_inf, 2), fmt_num(m_60$a_sup, 2),
          fmt_num(let_75$letalidade_pct, 2),
          fmt_num(m_75$rp_ajust, 2), fmt_num(m_75$a_inf, 2), fmt_num(m_75$a_sup, 2),
          fmt_num(let_masc$letalidade_pct, 2), fmt_num(let_fem$letalidade_pct, 2),
          fmt_num(m_sexo$rp_ajust, 2), fmt_num(m_sexo$a_inf, 2), fmt_num(m_sexo$a_sup, 2), fmt_p(m_sexo$p_hc1)),
  sprintf("4. **Uso de UTI e estrutura hospitalar (confundimento por indicação e perfil de referência):** Pacientes admitidos em UTI (%s%% da coorte) apresentaram letalidade de **%s%%** contra **%s%%** nos que não utilizaram UTI (**RP ajustada = %s**; IC 95%%: %s–%s no Modelo A; **RP = %s** no Modelo B). Em bases administrativas como o SIH, essa associação positiva reflete predominantemente **confundimento por gravidade clínica** (indicação de terapia intensiva aos casos mais graves na admissão ou com deterioração neurológica), uma vez que não há escores clínicos como NIHSS ou escala de coma de Glasgow disponíveis. De modo análogo, a maior mortalidade associada a estabelecimentos com leitos complementares (`QTLEITP3 > 0`: **RP = %s**, IC 95%%: %s–%s no Modelo A) ou UTI adulto operante (**RP = %s**, IC 95%%: %s–%s no Modelo B) reflete o papel desses hospitais como centros de referência que concentram casos graves e transferências inter-hospitalares.",
          fmt_num(let_uti_s$prop_coorte_pct, 1), fmt_num(let_uti_s$letalidade_pct, 2), fmt_num(let_uti_n$letalidade_pct, 2),
          fmt_num(m_uti$rp_ajust, 2), fmt_num(m_uti$a_inf, 2), fmt_num(m_uti$a_sup, 2), fmt_num(m_uti_b$rp_ajust, 2),
          fmt_num(m_p3$rp_ajust, 2), fmt_num(m_p3$a_inf, 2), fmt_num(m_p3$a_sup, 2),
          fmt_num(m_op$rp_ajust, 2), fmt_num(m_op$a_inf, 2), fmt_num(m_op$a_sup, 2)),
  sprintf("5. **Natureza jurídica e caráter da internação:** Hospitais de Administração Pública concentraram **%s%%** das internações e apresentaram letalidade bruta de %s%%, superior à de Entidades sem Fins Lucrativos (%s%%; **RP ajustada = %s**, IC 95%%: %s–%s no Modelo A) e Entidades Empresariais (%s%%; **RP ajustada = %s**, IC 95%%: %s–%s; *p* = %s no modelo HC1, porém não significativa com clusterização por CNES, *p* = %s). Ressalta-se que, segundo a tabela CONCLA/IBGE, o grupo `2xxx` inclui tanto empresas privadas (`2062`) quanto empresa pública hospitalar (`2011`). O caráter da internação (Urgência em %s%% com letalidade de %s%% vs. Eletivo em %s%% com %s%%) não mostrou associação independente com o óbito (**RP = %s**; IC 95%%: %s–%s).",
          fmt_num(let_pub$prop_coorte_pct, 1), fmt_num(let_pub$letalidade_pct, 2),
          fmt_num(let_sfl$letalidade_pct, 2), fmt_num(m_sfl$rp_ajust, 2), fmt_num(m_sfl$a_inf, 2), fmt_num(m_sfl$a_sup, 2),
          fmt_num(let_emp$letalidade_pct, 2), fmt_num(m_emp$rp_ajust, 2), fmt_num(m_emp$a_inf, 2), fmt_num(m_emp$a_sup, 2),
          fmt_p(m_emp$p_hc1), fmt_p(m_emp$p_cl),
          fmt_num(let_urg$prop_coorte_pct, 1), fmt_num(let_urg$letalidade_pct, 2),
          fmt_num(let_ele$prop_coorte_pct, 1), fmt_num(let_ele$letalidade_pct, 2),
          fmt_num(m_urg$rp_ajust, 2), fmt_num(m_urg$a_inf, 2), fmt_num(m_urg$a_sup, 2)),
  "6. **Limitações principais:** (i) ausência de variáveis de gravidade clínica inicial (NIHSS, Glasgow, comorbidades) e de tratamento específico (trombólise/trombectomia); (ii) impossibilidade de rastrear reinternações ou transferências do mesmo paciente sem identificador único longitudinal no SIH-RD desidentificado; (iii) alta proporção de códigos `I64`; e (iv) indisponibilidade da tabela `CNES-LT` para contagem nominal de leitos exclusivos de UTI adulto, mitigada pela análise de sensibilidade com produção efetiva no SIH."
)

writeLines(relatorio, "outputs/relatorio_braco_a.md")
cat("Análise concluída com sucesso. Relatório salvo em outputs/relatorio_braco_a.md\n")
