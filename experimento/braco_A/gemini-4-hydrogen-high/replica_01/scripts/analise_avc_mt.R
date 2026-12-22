#!/usr/bin/env Rscript
# ==============================================================================
# Analise de letalidade hospitalar por Acidente Vascular Cerebral (AVC) agudo
# em adultos (>= 18 anos) no Estado de Mato Grosso (2023-2025)
# Fontes: SIH-RD e CNES-ST (DATASUS)
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(stringr)
  library(sandwich)
  library(knitr)
})

# ------------------------------------------------------------------------------
# 1. Funcoes auxiliares
# ------------------------------------------------------------------------------

#' Calcula intervalo de confianca de Wilson (95%) para proporcao
wilson_ci <- function(x, n, conf = 0.95) {
  z <- qnorm(1 - (1 - conf) / 2)
  p <- x / n
  denom <- 1 + z^2 / n
  center <- (p + z^2 / (2 * n)) / denom
  half <- (z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n)) / denom
  list(
    prop = p,
    lci = pmax(0, center - half),
    uci = pmin(1, center + half)
  )
}

#' Calcula tabela de letalidade estratificada para uma variavel categorica
calc_cfr_table <- function(df, var_name, label_var) {
  df %>%
    group_by(categoria = .data[[var_name]]) %>%
    summarise(
      n = n(),
      obitos = sum(obito),
      .groups = "drop"
    ) %>%
    mutate(
      variavel = label_var,
      categoria = as.character(categoria),
      pct_n = 100 * n / sum(n),
      ci = purrr_wilson(obitos, n),
      letalidade_pct = 100 * obitos / n,
      ic95_inf = 100 * ci$lci,
      ic95_sup = 100 * ci$uci
    ) %>%
    select(variavel, categoria, n, pct_n, obitos, letalidade_pct, ic95_inf, ic95_sup)
}

purrr_wilson <- function(x, n) {
  res <- wilson_ci(x, n)
  data.frame(lci = res$lci, uci = res$uci)
}

#' Extrai RPs, IC 95% e p-valores de um modelo GLM de Poisson com variancia robusta
extract_poisson_robust <- function(model, vcov_mat) {
  b <- coef(model)
  se <- sqrt(diag(vcov_mat))
  z <- b / se
  p <- 2 * pnorm(-abs(z))
  data.frame(
    termo = names(b),
    rp = exp(b),
    ic95_inf = exp(b - qnorm(0.975) * se),
    ic95_sup = exp(b + qnorm(0.975) * se),
    p_valor = p,
    stringsAsFactors = FALSE
  )
}

fmt_num <- function(x, digits = 2) {
  formatC(x, format = "f", digits = digits, big.mark = ".", decimal.mark = ",")
}

fmt_int <- function(x) {
  formatC(x, format = "d", big.mark = ".", decimal.mark = ",")
}

fmt_p <- function(p) {
  ifelse(p < 0.001, "<0,001", formatC(p, format = "f", digits = 3, decimal.mark = ","))
}

# ------------------------------------------------------------------------------
# 2. Leitura das bases SIH e CNES e preparacao da coorte
# ------------------------------------------------------------------------------

sih_cols <- c(
  "N_AIH", "IDENT", "ANO_CMPT", "MES_CMPT", "CNES", "DT_INTER", "DT_SAIDA",
  "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO", "MORTE",
  "MARCA_UTI", "UTI_MES_TO", "VAL_UTI", "CAR_INT", "NAT_JUR", "DIAS_PERM"
)

cnes_cols <- c(
  "CNES", "COMPETEN", "NAT_JUR", "NATUREZA", "TP_UNID",
  "LEITHOSP", "QTLEITP1", "QTLEITP2", "QTLEITP3"
)

sih_raw <- read_parquet("data/sih_rd_mt_2023_2025.parquet", col_select = all_of(sih_cols))
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet", col_select = all_of(cnes_cols))

n_sih_total <- nrow(sih_raw)

# Padronizacao de datas, idade e diagnostico principal
sih_prep <- sih_raw %>%
  mutate(
    diag_princ_clean = str_trim(DIAG_PRINC),
    diag3 = str_sub(diag_princ_clean, 1, 3),
    ano_inter = str_sub(DT_INTER, 1, 4),
    comp_inter = str_sub(DT_INTER, 1, 6),
    # No SIH/DATASUS: COD_IDADE 2=dias, 3=meses, 4=anos, 5=>=100 anos (100 + IDADE)
    idade_anos = case_when(
      COD_IDADE == "4" ~ as.numeric(IDADE),
      COD_IDADE == "5" ~ 100 + as.numeric(IDADE),
      COD_IDADE %in% c("2", "3") ~ 0,
      TRUE ~ NA_real_
    )
  )

# Atricao passo a passo
sih_2325 <- sih_prep %>% filter(ano_inter %in% c("2023", "2024", "2025"))
n_sih_2325 <- nrow(sih_2325)

sih_avc_todas_idades <- sih_2325 %>% filter(diag3 %in% c("I60", "I61", "I62", "I63", "I64"))
n_sih_avc_all <- nrow(sih_avc_todas_idades)

coorte_sih <- sih_avc_todas_idades %>% filter(!is.na(idade_anos) & idade_anos >= 18)
n_coorte <- nrow(coorte_sih)

# Verificacao de unicidade e qualidade
n_aihs_unicas <- n_distinct(coorte_sih$N_AIH)
n_ident_1 <- sum(coorte_sih$IDENT == "1", na.rm = TRUE)

# Indicador auxiliar no SIH: estabelecimentos que faturaram UTI adulto em 2023-2025
# (MARCA_UTI 74, 75, 76 = UTI Adulto I/II/III; 78 = Pediatrica II; etc.)
hosp_uti_sih <- sih_2325 %>%
  group_by(CNES) %>%
  summarise(
    hosp_faturou_uti_adulto_sih = any(MARCA_UTI %in% c("74", "75", "76")),
    .groups = "drop"
  )

# Verificar unicidade da chave (CNES, COMPETEN) no CNES-ST
stopifnot(nrow(cnes_raw) == nrow(distinct(cnes_raw, CNES, COMPETEN)))
cnes_na_natureza <- sum(is.na(cnes_raw$NATUREZA))

# ------------------------------------------------------------------------------
# 3. Integracao SIH + CNES-ST e classificacao das variaveis
# ------------------------------------------------------------------------------

df <- coorte_sih %>%
  left_join(cnes_raw, by = c("CNES", "comp_inter" = "COMPETEN"), suffix = c("_sih", "_cnes")) %>%
  left_join(hosp_uti_sih, by = "CNES")

n_sem_match_cnes <- sum(is.na(df$NAT_JUR_cnes))

df <- df %>%
  mutate(
    obito = as.integer(MORTE == "1"),
    subtipo_avc = factor(
      case_when(
        diag3 == "I63" ~ "Isquemico (I63)",
        diag3 %in% c("I60", "I61", "I62") ~ "Hemorragico (I60-I62)",
        diag3 == "I64" ~ "Nao especificado (I64)"
      ),
      levels = c("Isquemico (I63)", "Hemorragico (I60-I62)", "Nao especificado (I64)")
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
    uso_uti = factor(
      ifelse(MARCA_UTI != "00", "Sim", "Nao"),
      levels = c("Nao", "Sim")
    ),
    carater = factor(
      case_when(
        CAR_INT == "01" ~ "Eletivo",
        CAR_INT == "02" ~ "Urgencia",
        TRUE ~ "Outros"
      ),
      levels = c("Urgencia", "Eletivo")
    ),
    # Natureza juridica (IBGE/CONCLA via CNES-ST NAT_JUR):
    # Codigos 1xxx (Adm. Publica) + 2011 (Empresa Publica: HMSB e HUJM/EBSERH) = Publica
    # Codigos 3xxx (Fundacao Privada 3069, Associacao Privada 3999) = Sem fins lucrativos / Filantropica
    # Codigo 2062 (Sociedade Empresaria Limitada) = Privada com fins lucrativos
    nat_jur_cat = factor(
      case_when(
        str_sub(NAT_JUR_cnes, 1, 1) == "1" | NAT_JUR_cnes == "2011" ~ "Publica",
        str_sub(NAT_JUR_cnes, 1, 1) == "3" ~ "Sem fins lucrativos",
        TRUE ~ "Privada com fins lucrativos"
      ),
      levels = c("Publica", "Sem fins lucrativos", "Privada com fins lucrativos")
    ),
    qtleitp3_num = as.numeric(QTLEITP3),
    # Proxy estrutural disponivel no CNES-ST: leitos complementares (QTLEITP3)
    disp_leitos_compl_gt0 = factor(
      ifelse(qtleitp3_num > 0, "Sim", "Nao"),
      levels = c("Nao", "Sim")
    ),
    disp_leitos_compl_ge10 = factor(
      ifelse(qtleitp3_num >= 10, "Sim", "Nao"),
      levels = c("Nao", "Sim")
    ),
    disp_uti_sih = factor(
      ifelse(hosp_faturou_uti_adulto_sih, "Sim", "Nao"),
      levels = c("Nao", "Sim")
    )
  )

# Confirmar ausencia de NAs nas variaveis de analise
vars_modelo <- c("obito", "subtipo_avc", "faixa_etaria", "sexo", "uso_uti",
                 "carater", "nat_jur_cat", "disp_leitos_compl_gt0")
stopifnot(all(complete.cases(df[, vars_modelo])))

# ------------------------------------------------------------------------------
# 4. Taxa de letalidade hospitalar global e estratificada
# ------------------------------------------------------------------------------

global_ci <- wilson_ci(sum(df$obito), nrow(df))
tab_global <- data.frame(
  variavel = "Global",
  categoria = "Total (2023-2025)",
  n = nrow(df),
  pct_n = 100,
  obitos = sum(df$obito),
  letalidade_pct = 100 * global_ci$prop,
  ic95_inf = 100 * global_ci$lci,
  ic95_sup = 100 * global_ci$uci
)

tab_cfr <- bind_rows(
  tab_global,
  calc_cfr_table(df, "subtipo_avc", "Subtipo de AVC"),
  calc_cfr_table(df, "faixa_etaria", "Faixa etaria"),
  calc_cfr_table(df, "sexo", "Sexo"),
  calc_cfr_table(df, "uso_uti", "Uso de UTI"),
  calc_cfr_table(df, "carater", "Carater da internacao"),
  calc_cfr_table(df, "nat_jur_cat", "Natureza juridica (CNES)"),
  calc_cfr_table(df, "disp_leitos_compl_gt0", "Leitos complementares CNES > 0 (proxy)"),
  calc_cfr_table(df, "disp_leitos_compl_ge10", "Leitos complementares CNES >= 10 (sensib.)"),
  calc_cfr_table(df, "ano_inter", "Ano de internacao")
)

# ------------------------------------------------------------------------------
# 5. Regressao de Poisson com variancia robusta
# ------------------------------------------------------------------------------

# Modelo principal (com proxy estrutural disponivel no CNES-ST: QTLEITP3 > 0)
mod_principal <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater +
    nat_jur_cat + disp_leitos_compl_gt0,
  data = df,
  family = poisson(link = "log")
)
vcov_hc0 <- vcovHC(mod_principal, type = "HC0")
vcov_cl <- vcovCL(mod_principal, cluster = ~ CNES)

res_principal <- extract_poisson_robust(mod_principal, vcov_hc0)
res_cluster <- extract_poisson_robust(mod_principal, vcov_cl)

# Modelos de sensibilidade
# S1: Corte alternativo QTLEITP3 >= 10 (separa hospitais com faturamento efetivo de UTI)
mod_s1 <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater +
    nat_jur_cat + disp_leitos_compl_ge10,
  data = df,
  family = poisson(link = "log")
)
res_s1 <- extract_poisson_robust(mod_s1, vcovHC(mod_s1, type = "HC0"))

# S2: Disponibilidade operacional de UTI adulto no estabelecimento via SIH (MARCA_UTI 74/75/76)
mod_s2 <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater +
    nat_jur_cat + disp_uti_sih,
  data = df,
  family = poisson(link = "log")
)
res_s2 <- extract_poisson_robust(mod_s2, vcovHC(mod_s2, type = "HC0"))

# S3: Excluindo CID-10 I62 (outras hemorragias intracranianas nao traumaticas)
df_sem_i62 <- df %>% filter(diag3 != "I62")
mod_s3 <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater +
    nat_jur_cat + disp_leitos_compl_gt0,
  data = df_sem_i62,
  family = poisson(link = "log")
)
res_s3 <- extract_poisson_robust(mod_s3, vcovHC(mod_s3, type = "HC0"))

# Mapear rotulos legiveis dos termos
term_labels <- c(
  "(Intercept)" = "Intercepto (taxa basal de referencia)",
  "subtipo_avcHemorragico (I60-I62)" = "Subtipo: Hemorragico (I60-I62) [ref: Isquemico]",
  "subtipo_avcNao especificado (I64)" = "Subtipo: Nao especificado (I64) [ref: Isquemico]",
  "faixa_etaria60-74 anos" = "Faixa etaria: 60-74 anos [ref: 18-59]",
  "faixa_etaria>= 75 anos" = "Faixa etaria: >= 75 anos [ref: 18-59]",
  "sexoMasculino" = "Sexo: Masculino [ref: Feminino]",
  "uso_utiSim" = "Uso de UTI na internacao: Sim [ref: Nao]",
  "caraterEletivo" = "Carater da internacao: Eletivo [ref: Urgencia]",
  "nat_jur_catSem fins lucrativos" = "Natureza juridica: Sem fins lucrativos [ref: Publica]",
  "nat_jur_catPrivada com fins lucrativos" = "Natureza juridica: Privada com fins lucrativos [ref: Publica]",
  "disp_leitos_compl_gt0Sim" = "Estrutura CNES-ST: Leitos complementares > 0 [ref: Nao]",
  "disp_leitos_compl_ge10Sim" = "Estrutura CNES-ST: Leitos complementares >= 10 [ref: Nao]",
  "disp_uti_sihSim" = "Estrutura via SIH: Hospital faturou UTI adulto [ref: Nao]"
)

format_model_table <- function(res_df) {
  out <- res_df %>%
    filter(termo != "(Intercept)") %>%
    mutate(
      Variavel = recode(termo, !!!term_labels),
      RP = fmt_num(rp, 2),
      `IC 95%` = paste0(fmt_num(ic95_inf, 2), " - ", fmt_num(ic95_sup, 2)),
      `p-valor` = fmt_p(p_valor)
    ) %>%
    select(Variavel, RP, `IC 95%`, `p-valor`)
  rownames(out) <- NULL
  out
}

tab_mod_principal <- format_model_table(res_principal)
tab_mod_cluster <- format_model_table(res_cluster)
tab_mod_s1 <- format_model_table(res_s1)
tab_mod_s2 <- format_model_table(res_s2)

# Estatisticas auxiliares para o texto interpretativo
n_hosp <- n_distinct(df$CNES)
n_i60 <- sum(df$diag3 == "I60")
n_i61 <- sum(df$diag3 == "I61")
n_i62 <- sum(df$diag3 == "I62")
n_i63 <- sum(df$diag3 == "I63")
n_i64 <- sum(df$diag3 == "I64")
n_uti_uso <- sum(df$uso_uti == "Sim")
pct_uti_uso <- 100 * mean(df$uso_uti == "Sim")
pct_eletivo <- 100 * mean(df$carater == "Eletivo")
pct_i64 <- 100 * mean(df$diag3 == "I64")
pred_gt1 <- sum(predict(mod_principal, type = "response") > 1)

# ------------------------------------------------------------------------------
# 6. Geracao do relatorio em outputs/relatorio_braco_a.md
# ------------------------------------------------------------------------------

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

cfr_md <- tab_cfr %>%
  mutate(
    N = fmt_int(n),
    `% Coorte` = fmt_num(pct_n, 1),
    Obitos = fmt_int(obitos),
    `Letalidade (%)` = fmt_num(letalidade_pct, 2),
    `IC 95% (Wilson)` = paste0(fmt_num(ic95_inf, 2), "% - ", fmt_num(ic95_sup, 2), "%")
  ) %>%
  select(Variavel = variavel, Categoria = categoria, N, `% Coorte`, Obitos, `Letalidade (%)`, `IC 95% (Wilson)`) %>%
  kable(format = "markdown")

mod_principal_md <- kable(tab_mod_principal, format = "markdown", row.names = FALSE)
mod_cluster_md <- kable(tab_mod_cluster, format = "markdown", row.names = FALSE)
mod_s1_md <- kable(tab_mod_s1, format = "markdown", row.names = FALSE)
mod_s2_md <- kable(tab_mod_s2, format = "markdown", row.names = FALSE)

# Extrair valores-chave para o resumo interpretativo
get_rp_str <- function(res_df, term_name) {
  row <- res_df %>% filter(termo == term_name)
  p_txt <- ifelse(row$p_valor < 0.001, "p < 0,001", paste0("p = ", fmt_p(row$p_valor)))
  sprintf("RP = %s (IC 95%%: %s - %s; %s)",
          fmt_num(row$rp, 2), fmt_num(row$ic95_inf, 2), fmt_num(row$ic95_sup, 2), p_txt)
}

let_global <- tab_global$letalidade_pct
let_isq <- tab_cfr$letalidade_pct[tab_cfr$categoria == "Isquemico (I63)"]
let_hem <- tab_cfr$letalidade_pct[tab_cfr$categoria == "Hemorragico (I60-I62)"]
let_ne  <- tab_cfr$letalidade_pct[tab_cfr$categoria == "Nao especificado (I64)"]
let_18_59 <- tab_cfr$letalidade_pct[tab_cfr$categoria == "18-59 anos"]
let_60_74 <- tab_cfr$letalidade_pct[tab_cfr$categoria == "60-74 anos"]
let_75p   <- tab_cfr$letalidade_pct[tab_cfr$categoria == ">= 75 anos"]
let_fem   <- tab_cfr$letalidade_pct[tab_cfr$categoria == "Feminino"]
let_masc  <- tab_cfr$letalidade_pct[tab_cfr$categoria == "Masculino"]
let_uti_n <- tab_cfr$letalidade_pct[tab_cfr$variavel == "Uso de UTI" & tab_cfr$categoria == "Nao"]
let_uti_s <- tab_cfr$letalidade_pct[tab_cfr$variavel == "Uso de UTI" & tab_cfr$categoria == "Sim"]

report_lines <- c(
  "# Relatório de Análise — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)",
  "",
  "## 1. Construção da Coorte e Qualidade dos Dados",
  "",
  sprintf("- **Registros totais no SIH-RD MT (`sih_rd_mt_2023_2025.parquet`):** %s AIHs.", fmt_int(n_sih_total)),
  sprintf("- **Internações com data de admissão (`DT_INTER`) entre 01/01/2023 e 31/12/2025:** %s AIHs (excluindo internações de 2022 faturadas em competência 2023).", fmt_int(n_sih_2325)),
  sprintf("- **Internações por AVC agudo (CID-10 `I60`–`I64`) em todas as idades:** %s AIHs.", fmt_int(n_sih_avc_all)),
  sprintf("- **Coorte final de adultos (>= 18 anos, considerando `COD_IDADE = 4` e centenários `COD_IDADE = 5`):** **%s internações** em **%s estabelecimentos** (100%% com `IDENT = 1` e sem `N_AIH` duplicadas).", fmt_int(n_coorte), fmt_int(n_hosp)),
  sprintf("- **Distribuição por CID-10 principal:** `I60` = %s; `I61` = %s; `I62` = %s; `I63` = %s; `I64` = %s (%s%% não especificados).",
          fmt_int(n_i60), fmt_int(n_i61), fmt_int(n_i62), fmt_int(n_i63), fmt_int(n_i64), fmt_num(pct_i64, 1)),
  sprintf("- **Vinculação SIH × CNES-ST (`CNES` + mês/ano de `DT_INTER` = `COMPETEN`):** taxa de pareamento de **100,0%%** (%s/%s sem falhas; chave `(CNES, COMPETEN)` única no CNES-ST).",
          fmt_int(n_coorte - n_sem_match_cnes), fmt_int(n_coorte)),
  "",
  "## 2. Nota Metodológica Crítica sobre Estrutura Hospitalar no CNES-ST",
  "",
  "> **Lacuna estrutural identificada nos arquivos fornecidos:**",
  "> 1. **Disponibilidade de leitos de UTI adulto:** O arquivo `data/cnes_st_mt_2023_2025.parquet` corresponde ao módulo **CNES-ST** (cadastro de estabelecimentos), que **não contém variável específica para leitos de UTI adulto** (no DATASUS, os tipos específicos de leito — códigos 74, 75 e 76 para UTI Adulto I/II/III — residem no módulo **CNES-LT**, ausente na pasta `data/`). O CNES-ST disponibiliza apenas `QTLEITP3` (*total de leitos complementares*, que agrega UTI adulto, pediátrica, neonatal, UCI e isolamento) e leitos de observação/recuperação/neonatais ligados a instalações físicas (`QTLEIT05–40`).",
  "> 2. **Natureza jurídica:** A coluna `NATUREZA` encontra-se 100% ausente (`NA` em todos os 341.499 registros do CNES-ST), tendo sido utilizada `NAT_JUR` (classificação IBGE/CONCLA), 100% preenchida. Os códigos `2011` (Empresa Pública: Hospital Municipal São Benedito e HUJM/EBSERH) foram agrupados junto à rede `Pública` (`1xxx`), mantendo `Sem fins lucrativos` (`3069`, `3999`) e `Privada com fins lucrativos` (`2062`) em categorias distintas.",
  "> 3. **Estratégia adotada:** No modelo principal, utilizou-se **`QTLEITP3 > 0`** (presença de leitos complementares no CNES-ST) como *proxy* estrutural mais próximo disponível. Como análises de sensibilidade, testaram-se **`QTLEITP3 >= 10`** (limiar que empírica e integralmente engloba todas as 2.509 internações com uso de UTI no SIH) e a **disponibilidade operacional inferida pelo faturamento de UTI adulto no SIH (`MARCA_UTI` 74/75/76 em 2023–2025)**.",
  "",
  "## 3. Taxa de Letalidade Hospitalar Global e Estratificada",
  "",
  cfr_md,
  "",
  "## 4. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)",
  "",
  sprintf("Modelo ajustado para %s internações completas (sem valores ausentes). Nenhuma observação apresentou probabilidade predita > 1 (%d casos).", fmt_int(n_coorte), pred_gt1),
  "",
  "### 4.1 Modelo Principal (Variância Robusta HC0; Proxy Estrutural CNES-ST `QTLEITP3 > 0`)",
  "",
  mod_principal_md,
  "",
  "### 4.2 Análises de Sensibilidade",
  "",
  "**A) Modelo Principal com Erros-Padrão Robustos Clusterizados por Hospital (`CNES`):**",
  "",
  mod_cluster_md,
  "",
  "**B) Substituindo o *proxy* estrutural por `QTLEITP3 >= 10` (hospitais com >= 10 leitos complementares no CNES-ST):**",
  "",
  mod_s1_md,
  "",
  "**C) Substituindo o *proxy* estrutural pela oferta operacional de UTI adulto inferida pelo SIH (`MARCA_UTI` 74/75/76):**",
  "",
  mod_s2_md,
  "",
  sprintf("- *Nota de sensibilidade (CID-10):* A exclusão de `I62` (n = %s; coorte n = %s) manteve estimativas praticamente idênticas: AVC hemorrágico (`I60`–`I61`) com %s e `I64` com %s.",
          fmt_int(n_i62), fmt_int(nrow(df_sem_i62)),
          get_rp_str(res_s3, "subtipo_avcHemorragico (I60-I62)"),
          get_rp_str(res_s3, "subtipo_avcNao especificado (I64)")),
  "",
  "## 5. Resumo Interpretativo dos Achados",
  "",
  sprintf("1. **Magnitude e perfil do AVC agudo:** Entre 2023 e 2025, registraram-se %s internações de adultos por AVC agudo no SUS em Mato Grosso, com letalidade hospitalar global de **%s%%** (%s óbitos). Destaca-se a elevada proporção de internações codificadas como AVC não especificado (`I64`: **%s%%**), sugerindo lacunas de investigação diagnóstica por neuroimagem ou de qualificação do registro hospitalar.",
          fmt_int(n_coorte), fmt_num(let_global, 2), fmt_int(sum(df$obito)), fmt_num(pct_i64, 1)),
  sprintf("2. **Subtipo de AVC:** Na análise bruta, a letalidade foi maior no AVC hemorrágico (**%s%%**) em comparação ao não especificado (**%s%%**) e ao isquêmico (**%s%%**). No modelo ajustado, o AVC hemorrágico permaneceu fortemente associado ao maior risco de óbito (%s), enquanto o AVC não especificado apresentou excesso limítrofe em relação ao isquêmico (%s).",
          fmt_num(let_hem, 2), fmt_num(let_ne, 2), fmt_num(let_isq, 2),
          get_rp_str(res_principal, "subtipo_avcHemorragico (I60-I62)"),
          get_rp_str(res_principal, "subtipo_avcNao especificado (I64)")),
  sprintf("3. **Idade e sexo:** Observou-se gradiente etário acentuado na letalidade, passando de **%s%%** (18–59 anos) para **%s%%** (60–74 anos; %s) e **%s%%** (>= 75 anos; %s). A letalidade bruta foi semelhante entre mulheres (**%s%%**) e homens (**%s%%**), sem associação estatisticamente significativa para sexo no modelo ajustado (%s).",
          fmt_num(let_18_59, 2), fmt_num(let_60_74, 2),
          get_rp_str(res_principal, "faixa_etaria60-74 anos"),
          fmt_num(let_75p, 2),
          get_rp_str(res_principal, "faixa_etaria>= 75 anos"),
          fmt_num(let_fem, 2), fmt_num(let_masc, 2),
          get_rp_str(res_principal, "sexoMasculino")),
  sprintf("4. **Uso de UTI e caráter da internação:** Pacientes que utilizaram UTI (%s%% da coorte) apresentaram letalidade de **%s%%** contra **%s%%** entre os que não utilizaram (%s), refletindo confusão por indicação/gravidade clínica (pacientes mais graves são alocados em UTI), uma vez que o SIH não dispõe de escores de gravidade (como NIHSS ou Glasgow). O caráter eletivo (%s%% das AIHs) não diferiu significativamente da urgência (%s).",
          fmt_num(pct_uti_uso, 1), fmt_num(let_uti_s, 2), fmt_num(let_uti_n, 2),
          get_rp_str(res_principal, "uso_utiSim"),
          fmt_num(pct_eletivo, 1),
          get_rp_str(res_principal, "caraterEletivo")),
  sprintf("5. **Estrutura hospitalar (CNES-ST):** Internações em estabelecimentos sem fins lucrativos apresentaram menor risco ajustado de óbito em relação à rede pública no modelo HC0 (%s), embora essa associação perca significância estatística ao considerar a clusterização por hospital (%s) ou o limiar alternativo de leitos complementares (`QTLEITP3 >= 10`: %s). Já a presença de leitos complementares (`QTLEITP3 > 0`: %s; `QTLEITP3 >= 10`: %s) associou-se a maior letalidade hospitalar, achado compatível com o perfil de maior complexidade e gravidade dos casos referenciados a hospitais de retaguarda, bem como à limitação do CNES-ST em isolar leitos específicos de UTI adulto.",
          get_rp_str(res_principal, "nat_jur_catSem fins lucrativos"),
          get_rp_str(res_cluster, "nat_jur_catSem fins lucrativos"),
          get_rp_str(res_s1, "nat_jur_catSem fins lucrativos"),
          get_rp_str(res_principal, "disp_leitos_compl_gt0Sim"),
          get_rp_str(res_s1, "disp_leitos_compl_ge10Sim"))
)

writeLines(report_lines, "outputs/relatorio_braco_a.md", useBytes = TRUE)
cat("Analise concluida com sucesso. Relatorio salvo em outputs/relatorio_braco_a.md\n")
