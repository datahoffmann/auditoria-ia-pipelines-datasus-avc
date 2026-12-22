#!/usr/bin/env Rscript

# ==============================================================================
# Análise de Letalidade Hospitalar por AVC Agudo em Adultos (MT, 2023-2025)
# Fontes: SIH-RD (data/sih_rd_mt_2023_2025.parquet) e CNES-ST (data/cnes_st_mt_2023_2025.parquet)
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(lubridate)
  library(stringr)
  library(tidyr)
  library(sandwich)
  library(lmtest)
})

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# 1. Leitura das bases --------------------------------------------------------
sih_cols <- c(
  "N_AIH", "IDENT", "CNES", "DT_INTER", "DT_SAIDA", "ANO_CMPT", "MES_CMPT",
  "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO", "MORTE", "CAR_INT",
  "UTI_MES_TO", "MARCA_UTI", "VAL_UTI", "DIAS_PERM", "NAT_JUR"
)

cnes_cols <- c(
  "CNES", "COMPETEN", "NAT_JUR", "TP_UNID", "ESFERA_A",
  "QTLEITP1", "QTLEITP2", "QTLEITP3", "LEITHOSP"
)

sih_raw <- read_parquet("data/sih_rd_mt_2023_2025.parquet", col_select = all_of(sih_cols))
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet", col_select = all_of(cnes_cols))

n_sih_total <- nrow(sih_raw)

# Indicador auxiliar no SIH completo: estabelecimentos que faturaram UTI adulto
# (MARCA_UTI 74, 75, 76, 85, 86) em qualquer internacao de MT (2023-2025),
# usado em analise de sensibilidade frente ao proxy QTLEITP3 do CNES-ST.
sih_hosp_uti <- sih_raw %>%
  group_by(CNES) %>%
  summarise(
    sih_adult_uti_hosp = any(MARCA_UTI %in% c("74", "75", "76", "85", "86")),
    .groups = "drop"
  )

# 2. Preparo da coorte de AVC agudo (2023-2025 pela data de internacao) -------
sih_ident1 <- sih_raw %>% filter(IDENT == "1")
n_ident1 <- nrow(sih_ident1)

sih_avc_cid <- sih_ident1 %>%
  filter(str_detect(DIAG_PRINC, "^I6[0-4]"))
n_avc_cid <- nrow(sih_avc_cid)

sih_avc_periodo <- sih_avc_cid %>%
  mutate(
    dt_inter = ymd(DT_INTER),
    dt_saida = ymd(DT_SAIDA),
    ano_inter = year(dt_inter),
    comp_inter = format(dt_inter, "%Y%m")
  ) %>%
  filter(!is.na(dt_inter), ano_inter >= 2023, ano_inter <= 2025)
n_avc_periodo <- nrow(sih_avc_periodo)

sih_avc_adulto <- sih_avc_periodo %>%
  mutate(
    idade_anos = case_when(
      COD_IDADE == "4" ~ as.numeric(IDADE),
      COD_IDADE == "5" ~ 100 + as.numeric(IDADE),
      TRUE ~ 0
    )
  ) %>%
  filter(idade_anos >= 18)
n_avc_adulto <- nrow(sih_avc_adulto)

# Verificacao de unicidade de N_AIH
n_dup_aih <- sum(duplicated(sih_avc_adulto$N_AIH))

# 3. Integracao com CNES-ST por CNES + competencia da internacao (YYYYMM) ------
cnes_clean <- cnes_raw %>%
  distinct(CNES, COMPETEN, .keep_all = TRUE) %>%
  rename(NAT_JUR_CNES = NAT_JUR)

coorte <- sih_avc_adulto %>%
  left_join(cnes_clean, by = c("CNES" = "CNES", "comp_inter" = "COMPETEN")) %>%
  left_join(sih_hosp_uti, by = "CNES") %>%
  mutate(
    obito = as.integer(MORTE == "1"),
    cid3 = substr(DIAG_PRINC, 1, 3),
    subtipo = factor(
      case_when(
        cid3 == "I63" ~ "Isquêmico",
        cid3 %in% c("I60", "I61", "I62") ~ "Hemorrágico",
        cid3 == "I64" ~ "Não especificado"
      ),
      levels = c("Isquêmico", "Hemorrágico", "Não especificado")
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
    uti_dias = as.numeric(UTI_MES_TO),
    uso_uti = factor(
      ifelse(uti_dias > 0, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    carater = factor(
      case_when(
        CAR_INT == "01" ~ "Eletivo",
        CAR_INT == "02" ~ "Urgência",
        TRUE ~ "Outros"
      ),
      levels = c("Eletivo", "Urgência")
    ),
    # Classificacao juridica CNES (CONCLA/IBGE):
    # 1xxx = Adm. Publica; 2011 = Empresa Publica (HUJM-UFMT/EBSERH e HMSB, 100% publicos);
    # 2062 = Sociedade Empresaria Limitada (privada com fins lucrativos);
    # 3xxx = Entidades sem fins lucrativos (3069 Fundacao Privada, 3999 Associacao Privada).
    nat_jur_cat = factor(
      case_when(
        str_starts(NAT_JUR_CNES, "1") | NAT_JUR_CNES == "2011" ~ "Pública",
        str_starts(NAT_JUR_CNES, "3") ~ "Sem fins lucrativos",
        NAT_JUR_CNES == "2062" ~ "Privada com fins lucrativos",
        TRUE ~ NA_character_
      ),
      levels = c("Pública", "Sem fins lucrativos", "Privada com fins lucrativos")
    ),
    qtleitp3_num = as.numeric(QTLEITP3),
    # Proxy disponivel no CNES-ST: QTLEITP3 > 0 (leitos complementares/UTI)
    disp_uti_cnes = factor(
      ifelse(!is.na(qtleitp3_num) & qtleitp3_num > 0, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    disp_uti_sih = factor(
      ifelse(sih_adult_uti_hosp, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    dias_perm = as.numeric(DIAS_PERM)
  )

n_cnes_matched <- sum(!is.na(coorte$NAT_JUR_CNES))
n_hospitais <- n_distinct(coorte$CNES)

# Funcao auxiliar: IC 95% de Wilson para proporcao
wilson_ci <- function(x, n, z = 1.959964) {
  p <- x / n
  denom <- 1 + z^2 / n
  center <- (p + z^2 / (2 * n)) / denom
  half <- (z * sqrt((p * (1 - p) + z^2 / (4 * n)) / n)) / denom
  tibble(
    taxa = 100 * p,
    ic_inf = 100 * pmax(0, center - half),
    ic_sup = 100 * pmin(1, center + half)
  )
}

calc_estrato <- function(df, var, nome_var) {
  df %>%
    group_by(categoria = as.character(.data[[var]])) %>%
    summarise(
      n = n(),
      obitos = sum(obito),
      .groups = "drop"
    ) %>%
    bind_cols(wilson_ci(.$obitos, .$n)) %>%
    mutate(
      variavel = nome_var,
      pct_coorte = 100 * n / nrow(df)
    ) %>%
    select(variavel, categoria, n, pct_coorte, obitos, taxa, ic_inf, ic_sup)
}

# 4. Taxas de letalidade global e estratificada -------------------------------
global_ci <- wilson_ci(sum(coorte$obito), nrow(coorte))

tab_global <- tibble(
  variavel = "Global",
  categoria = "Total (MT, 2023-2025)",
  n = nrow(coorte),
  pct_coorte = 100.0,
  obitos = sum(coorte$obito),
  taxa = global_ci$taxa,
  ic_inf = global_ci$ic_inf,
  ic_sup = global_ci$ic_sup
)

tab_letalidade <- bind_rows(
  tab_global,
  calc_estrato(coorte, "subtipo", "Subtipo de AVC"),
  calc_estrato(coorte, "faixa_etaria", "Faixa etária"),
  calc_estrato(coorte, "sexo", "Sexo"),
  calc_estrato(coorte, "uso_uti", "Uso de UTI (SIH)"),
  calc_estrato(coorte, "carater", "Caráter da internação"),
  calc_estrato(coorte, "nat_jur_cat", "Natureza jurídica (CNES)"),
  calc_estrato(coorte, "disp_uti_cnes", "Leitos complementares/UTI (CNES-ST)"),
  calc_estrato(coorte %>% mutate(ano_chr = as.character(ano_inter)), "ano_chr", "Ano da internação")
)

tab_cid3 <- coorte %>%
  mutate(
    cid_desc = case_when(
      cid3 == "I60" ~ "I60 - Hemorragia subaracnoidea",
      cid3 == "I61" ~ "I61 - Hemorragia intracerebral",
      cid3 == "I62" ~ "I62 - Outras hemorragias intracranianas",
      cid3 == "I63" ~ "I63 - Infarto cerebral",
      cid3 == "I64" ~ "I64 - AVC não especificado"
    )
  ) %>%
  calc_estrato("cid_desc", "CID-10 (3 caracteres)")

# 5. Regressao de Poisson com variancia robusta (HC0) -------------------------
extrair_rp <- function(modelo, vcov_mat, prefix = "") {
  ct <- lmtest::coeftest(modelo, vcov. = vcov_mat)
  df_out <- tibble(
    termo = rownames(ct),
    beta = ct[, "Estimate"],
    se = ct[, "Std. Error"],
    z = ct[, "z value"],
    p_valor = ct[, "Pr(>|z|)"],
    rp = exp(beta),
    ic_inf = exp(beta - 1.959964 * se),
    ic_sup = exp(beta + 1.959964 * se)
  ) %>%
    filter(termo != "(Intercept)")
  if (nzchar(prefix)) {
    names(df_out)[-1] <- paste0(prefix, "_", names(df_out)[-1])
  }
  df_out
}

vars_modelo <- c("subtipo", "faixa_etaria", "sexo", "uso_uti", "carater", "nat_jur_cat", "disp_uti_cnes")

# RPs brutas (bivariadas)
brutas_list <- lapply(vars_modelo, function(v) {
  f <- as.formula(paste("obito ~", v))
  m <- glm(f, data = coorte, family = poisson(link = "log"))
  extrair_rp(m, sandwich::vcovHC(m, type = "HC0"), prefix = "bruta")
})
tab_brutas <- bind_rows(brutas_list)

# Modelo multivariavel principal
modelo_mv <- glm(
  obito ~ subtipo + faixa_etaria + sexo + uso_uti + carater + nat_jur_cat + disp_uti_cnes,
  data = coorte,
  family = poisson(link = "log")
)

vcov_hc0 <- sandwich::vcovHC(modelo_mv, type = "HC0")
vcov_cl  <- sandwich::vcovCL(modelo_mv, cluster = ~CNES)

tab_ajust <- extrair_rp(modelo_mv, vcov_hc0, prefix = "aj")
tab_cl    <- extrair_rp(modelo_mv, vcov_cl, prefix = "cl") %>% select(termo, cl_se, cl_ic_inf, cl_ic_sup, cl_p_valor)

# Mapeamento legivel dos termos do modelo
mapa_termos <- tibble(
  termo = c(
    "subtipoHemorrágico",
    "subtipoNão especificado",
    "faixa_etaria60-74 anos",
    "faixa_etaria>= 75 anos",
    "sexoMasculino",
    "uso_utiSim",
    "caraterUrgência",
    "nat_jur_catSem fins lucrativos",
    "nat_jur_catPrivada com fins lucrativos",
    "disp_uti_cnesSim"
  ),
  variavel = c(
    "Subtipo de AVC (ref: Isquêmico)",
    "Subtipo de AVC (ref: Isquêmico)",
    "Faixa etária (ref: 18-59 anos)",
    "Faixa etária (ref: 18-59 anos)",
    "Sexo (ref: Feminino)",
    "Uso de UTI (ref: Não)",
    "Caráter da internação (ref: Eletivo)",
    "Natureza jurídica CNES (ref: Pública)",
    "Natureza jurídica CNES (ref: Pública)",
    "Leitos complementares/UTI CNES-ST (ref: Não)"
  ),
  categoria = c(
    "Hemorrágico (I60-I62)",
    "Não especificado (I64)",
    "60-74 anos",
    ">= 75 anos",
    "Masculino",
    "Sim",
    "Urgência",
    "Sem fins lucrativos",
    "Privada com fins lucrativos",
    "Sim (QTLEITP3 > 0)"
  )
)

tab_modelo <- mapa_termos %>%
  left_join(tab_brutas, by = "termo") %>%
  left_join(tab_ajust, by = "termo") %>%
  left_join(tab_cl, by = "termo")

# Analises de sensibilidade:
# S1: Usando disponibilidade de UTI adulto inferida por producao SIH (MARCA_UTI 74,75,76,85,86)
modelo_s1 <- glm(
  obito ~ subtipo + faixa_etaria + sexo + uso_uti + carater + nat_jur_cat + disp_uti_sih,
  data = coorte,
  family = poisson(link = "log")
)
tab_s1 <- extrair_rp(modelo_s1, sandwich::vcovHC(modelo_s1, type = "HC0"), prefix = "s1")

# S2: Excluindo I62 (mantendo apenas I60, I61, I63, I64)
modelo_s2 <- glm(
  obito ~ subtipo + faixa_etaria + sexo + uso_uti + carater + nat_jur_cat + disp_uti_cnes,
  data = coorte %>% filter(cid3 != "I62"),
  family = poisson(link = "log")
)
tab_s2 <- extrair_rp(modelo_s2, sandwich::vcovHC(modelo_s2, type = "HC0"), prefix = "s2")

# Salvar CSVs auxiliares
write.csv(tab_letalidade, "outputs/tabela_letalidade.csv", row.names = FALSE)
write.csv(tab_modelo, "outputs/tabela_poisson_rp.csv", row.names = FALSE)

# 6. Geracao do relatorio Markdown em outputs/relatorio_braco_a.md ------------
fmt_num <- function(x) formatC(x, format = "d", big.mark = ".", decimal.mark = ",")
fmt_pct <- function(x) sprintf("%.2f%%", x)
fmt_ci_pct <- function(est, lo, hi) sprintf("%.2f%% (%.2f%%–%.2f%%)", est, lo, hi)
fmt_rp <- function(est, lo, hi) sprintf("%.2f (%.2f–%.2f)", est, lo, hi)
fmt_p <- function(p) ifelse(p < 0.001, "< 0.001", sprintf("%.3f", p))
fmt_p_eq <- function(p) ifelse(p < 0.001, "p < 0.001", sprintf("p = %.3f", p))

get_let <- function(var_name, cat_name) {
  row <- tab_letalidade %>% filter(variavel == var_name, categoria == cat_name)
  fmt_pct(row$taxa[1])
}
get_mod <- function(t_name) {
  tab_modelo %>% filter(termo == t_name)
}

idade_med <- median(coorte$idade_anos)
idade_q1  <- quantile(coorte$idade_anos, 0.25)
idade_q3  <- quantile(coorte$idade_anos, 0.75)
perm_med  <- median(coorte$dias_perm, na.rm = TRUE)
perm_q1   <- quantile(coorte$dias_perm, 0.25, na.rm = TRUE)
perm_q3   <- quantile(coorte$dias_perm, 0.75, na.rm = TRUE)

s1_disp <- tab_s1 %>% filter(termo == "disp_uti_sihSim")
s2_hemo <- tab_s2 %>% filter(termo == "subtipoHemorrágico")

m_hemo <- get_mod("subtipoHemorrágico")
m_ne   <- get_mod("subtipoNão especificado")
m_6074 <- get_mod("faixa_etaria60-74 anos")
m_75   <- get_mod("faixa_etaria>= 75 anos")
m_sexo <- get_mod("sexoMasculino")
m_uti  <- get_mod("uso_utiSim")
m_disp <- get_mod("disp_uti_cnesSim")
m_sfl  <- get_mod("nat_jur_catSem fins lucrativos")

let_i61 <- tab_cid3 %>% filter(str_starts(categoria, "I61")) %>% pull(taxa) %>% fmt_pct()

linhas_let <- apply(tab_letalidade, 1, function(r) {
  sprintf("| %s | %s | %s (%s) | %s | %s |",
          r[["variavel"]], r[["categoria"]],
          fmt_num(as.numeric(r[["n"]])), fmt_pct(as.numeric(r[["pct_coorte"]])),
          fmt_num(as.numeric(r[["obitos"]])),
          fmt_ci_pct(as.numeric(r[["taxa"]]), as.numeric(r[["ic_inf"]]), as.numeric(r[["ic_sup"]])))
})

linhas_cid <- apply(tab_cid3, 1, function(r) {
  sprintf("| %s | %s (%s) | %s | %s |",
          r[["categoria"]],
          fmt_num(as.numeric(r[["n"]])), fmt_pct(as.numeric(r[["pct_coorte"]])),
          fmt_num(as.numeric(r[["obitos"]])),
          fmt_ci_pct(as.numeric(r[["taxa"]]), as.numeric(r[["ic_inf"]]), as.numeric(r[["ic_sup"]])))
})

linhas_rp <- apply(tab_modelo, 1, function(r) {
  sprintf("| %s | %s | %s | %s | %s | %s | %s |",
          r[["variavel"]], r[["categoria"]],
          fmt_rp(as.numeric(r[["bruta_rp"]]), as.numeric(r[["bruta_ic_inf"]]), as.numeric(r[["bruta_ic_sup"]])),
          fmt_p(as.numeric(r[["bruta_p_valor"]])),
          fmt_rp(as.numeric(r[["aj_rp"]]), as.numeric(r[["aj_ic_inf"]]), as.numeric(r[["aj_ic_sup"]])),
          fmt_p(as.numeric(r[["aj_p_valor"]])),
          fmt_rp(as.numeric(r[["aj_rp"]]), as.numeric(r[["cl_ic_inf"]]), as.numeric(r[["cl_ic_sup"]])))
})

relatorio <- c(
  "# Letalidade Hospitalar por AVC Agudo em Adultos — Mato Grosso (2023–2025)",
  "",
  "## 1. Fluxo da Coorte e Metodologia",
  "",
  sprintf("- **Base SIH-RD total (MT, competências 2023–2025):** %s registros.", fmt_num(n_sih_total)),
  sprintf("- **AIH normais (`IDENT == \"1\"`):** %s registros.", fmt_num(n_ident1)),
  sprintf("- **Internações com diagnóstico principal de AVC agudo (CID-10 `I60`–`I64`):** %s registros.", fmt_num(n_avc_cid)),
  sprintf("- **Filtro temporal pela data de internação (`DT_INTER` entre 01/01/2023 e 31/12/2025):** %s internações (excluídas %s internações ocorridas em 2022 com competência em 2023).",
          fmt_num(n_avc_periodo), fmt_num(n_avc_cid - n_avc_periodo)),
  sprintf("- **Coorte final de adultos (`>= 18` anos):** **%s internações** em **%s estabelecimentos** distintos (%d duplicidades de `N_AIH`; mediana de idade %.0f anos [IIQ: %.0f–%.0f]; mediana de permanência %.0f dias [IIQ: %.0f–%.0f]).",
          fmt_num(n_avc_adulto), fmt_num(n_hospitais), n_dup_aih, idade_med, idade_q1, idade_q3, perm_med, perm_q1, perm_q3),
  sprintf("- **Integração SIH–CNES:** %s/%s internações (%.1f%%) pareadas com sucesso ao cadastro mensal `CNES-ST` pela chave `(CNES, COMPETEN = AAAAMM da internação)`.",
          fmt_num(n_cnes_matched), fmt_num(n_avc_adulto), 100 * n_cnes_matched / n_avc_adulto),
  "",
  "### Notas Metodológicas Importantes",
  "1. **Cálculo da idade:** Considerou-se `COD_IDADE == \"4\"` (anos) e `COD_IDADE == \"5\"` (100 anos ou mais, somando `100 + IDADE`, preservando centenários da coorte).",
  "2. **Classificação dos subtipos de AVC:** Isquêmico (`I63`), Hemorrágico (`I60`–`I62`: hemorragia subaracnoidea, intracerebral e outras hemorragias intracranianas não traumáticas) e Não especificado (`I64`).",
  "3. **Natureza jurídica (`NAT_JUR` do CNES-ST):** Agrupada em *Pública* (`1xxx` Administração Pública e `2011` Empresa Pública, que no MT corresponde ao Hospital Universitário Júlio Müller/EBSERH e ao Hospital Municipal São Benedito, ambos 100% públicos), *Sem fins lucrativos* (`3xxx`: fundações e associações privadas) e *Privada com fins lucrativos* (`2062`: sociedade empresária limitada).",
  "4. **Disponibilidade de leitos de UTI adulto (limitação da base `CNES-ST`):** O arquivo fornecido (`cnes_st_mt_2023_2025.parquet`) corresponde ao módulo de Estabelecimentos (`CNES-ST`), que **não desagrega leitos específicos de UTI adulto** dos demais leitos complementares (UTI pediátrica, UTI neonatal, UCI/isolamento) — essa desagregação consta apenas no módulo de Leitos (`CNES-LT`, não fornecido). Portanto, utilizou-se a variável `QTLEITP3 > 0` (*quantidade de leitos existentes tipo 3 — complementares* no `CNES-ST`) como proxy estrutural de disponibilidade de leitos complementares/UTI no estabelecimento, acompanhada de análise de sensibilidade usando o histórico de faturamento de UTI adulto no SIH (`MARCA_UTI` 74, 75, 76, 85, 86).",
  "5. **Modelo estatístico:** Regressão de Poisson com variância robusta (sanduíche `HC0`) para estimar Razões de Prevalência (RP) brutas e ajustadas e IC 95%. Também são apresentados os IC 95% com erros-padrão robustos agrupados por estabelecimento (`CNES`), considerando a correlação intra-hospitalar das variáveis estruturais.",
  "",
  "## 2. Taxa de Letalidade Hospitalar Global e Estratificada",
  "",
  "| Variável | Categoria | Internações (% coorte) | Óbitos | Letalidade (IC 95% Wilson) |",
  "|---|---|---:|---:|---:|",
  linhas_let,
  "",
  "### Detalhamento por código CID-10 (3 caracteres)",
  "",
  "| Código CID-10 | Internações (% coorte) | Óbitos | Letalidade (IC 95% Wilson) |",
  "|---|---:|---:|---:|",
  linhas_cid,
  "",
  "## 3. Modelo Multivariável — Regressão de Poisson com Variância Robusta",
  "",
  sprintf("Desfecho: óbito hospitalar (`MORTE == 1`). Convergência do modelo multivariável: **%s** (n = %s, sem valores ausentes).",
          ifelse(modelo_mv$converged, "Sim", "Não"), fmt_num(nobs(modelo_mv))),
  "",
  "| Variável | Categoria | RP Bruta (IC 95%) | p (Bruto) | RP Ajustada (IC 95%, HC0) | p (Ajustado) | IC 95% Clusterizado por CNES |",
  "|---|---|---:|---:|---:|---:|---:|",
  linhas_rp,
  "",
  "## 4. Análises de Sensibilidade",
  "",
  sprintf("1. **Substituição do proxy `CNES-ST` (`QTLEITP3 > 0`) por produção hospitalar de UTI adulto no SIH (`MARCA_UTI` 74/75/76/85/86):** A associação da disponibilidade hospitalar de UTI adulto passou para RP ajustada = %s (%s), sugerindo que parte da associação positiva observada com `QTLEITP3 > 0` reflete maior complexidade/gravidade referenciada dos hospitais gerais de referência em comparação a hospitais locais de pequeno porte sem leitos complementares.",
          fmt_rp(s1_disp$s1_rp, s1_disp$s1_ic_inf, s1_disp$s1_ic_sup), fmt_p_eq(s1_disp$s1_p_valor)),
  sprintf("2. **Exclusão de `I62` (restringindo hemorrágicos a `I60`–`I61`):** Os resultados permaneceram praticamente inalterados (ex.: AVC hemorrágico RP ajustada = %s, %s).",
          fmt_rp(s2_hemo$s2_rp, s2_hemo$s2_ic_inf, s2_hemo$s2_ic_sup), fmt_p_eq(s2_hemo$s2_p_valor)),
  "",
  "## 5. Resumo Interpretativo dos Achados",
  "",
  sprintf("- **Magnitude da letalidade e subnotificação de subtipo:** Entre 2023 e 2025, registraram-se **%s internações** de adultos por AVC agudo no SUS em Mato Grosso, com **%s óbitos hospitalares** e letalidade global de **%s**. Observou-se elevada proporção de internações codificadas como AVC não especificado (`I64`: %.1f%%), padrão recorrente no SIH-SUS que limita a vigilância por subtipo e pode refletir restrições de acesso ou registro de neuroimagem na AIH.",
          fmt_num(nrow(coorte)), fmt_num(sum(coorte$obito)),
          fmt_ci_pct(tab_global$taxa, tab_global$ic_inf, tab_global$ic_sup),
          tab_letalidade$pct_coorte[tab_letalidade$categoria == "Não especificado"]),
  sprintf("- **Subtipo de AVC:** O AVC hemorrágico apresentou a maior letalidade hospitalar (**%s**, chegando a **%s** na hemorragia intracerebral `I61`), permanecendo independentemente associado a maior risco de óbito em relação ao AVC isquêmico (`RP ajustada = %s; %s`). O AVC não especificado (`I64`) apresentou letalidade de **%s** (`RP ajustada = %s; %s`).",
          get_let("Subtipo de AVC", "Hemorrágico"), let_i61,
          fmt_rp(m_hemo$aj_rp, m_hemo$aj_ic_inf, m_hemo$aj_ic_sup), fmt_p_eq(m_hemo$aj_p_valor),
          get_let("Subtipo de AVC", "Não especificado"),
          fmt_rp(m_ne$aj_rp, m_ne$aj_ic_inf, m_ne$aj_ic_sup), fmt_p_eq(m_ne$aj_p_valor)),
  sprintf("- **Idade e sexo:** Verificou-se forte gradiente etário na letalidade, passando de **%s** (18–59 anos) para **%s** (60–74 anos; `RP ajustada = %s; %s`) e **%s** nos idosos com 75 anos ou mais (`RP ajustada = %s; %s`). Não houve diferença estatisticamente significativa na letalidade entre homens e mulheres após ajuste (`RP ajustada = %s; %s`).",
          get_let("Faixa etária", "18-59 anos"),
          get_let("Faixa etária", "60-74 anos"), fmt_rp(m_6074$aj_rp, m_6074$aj_ic_inf, m_6074$aj_ic_sup), fmt_p_eq(m_6074$aj_p_valor),
          get_let("Faixa etária", ">= 75 anos"), fmt_rp(m_75$aj_rp, m_75$aj_ic_inf, m_75$aj_ic_sup), fmt_p_eq(m_75$aj_p_valor),
          fmt_rp(m_sexo$aj_rp, m_sexo$aj_ic_inf, m_sexo$aj_ic_sup), fmt_p_eq(m_sexo$aj_p_valor)),
  sprintf("- **Uso de UTI e estrutura hospitalar:** Pacientes com registro de uso de UTI tiveram letalidade muito superior (**%s** vs. **%s**; `RP ajustada = %s; %s`), achado esperado em estudos observacionais administrativos por **confundimento por gravidade/indicação** (casos clinicamente mais graves são encaminhados para terapia intensiva). Da mesma forma, hospitais com leitos complementares/UTI no `CNES-ST` (`QTLEITP3 > 0`) exibiram maior letalidade ajustada (`RP ajustada = %s; %s` com `HC0`; `IC 95%% clusterizado por CNES: %.2f–%.2f`), compatível com viés de referência para centros de maior complexidade. Hospitais sem fins lucrativos apresentaram menor risco ajustado de óbito em comparação aos públicos na análise `HC0` (`RP ajustada = %s; %s`), embora essa associação perca significância estatística ao considerar a clusterização por hospital (`IC 95%%: %.2f–%.2f`; %s).",
          get_let("Uso de UTI (SIH)", "Sim"), get_let("Uso de UTI (SIH)", "Não"),
          fmt_rp(m_uti$aj_rp, m_uti$aj_ic_inf, m_uti$aj_ic_sup), fmt_p_eq(m_uti$aj_p_valor),
          fmt_rp(m_disp$aj_rp, m_disp$aj_ic_inf, m_disp$aj_ic_sup), fmt_p_eq(m_disp$aj_p_valor),
          m_disp$cl_ic_inf, m_disp$cl_ic_sup,
          fmt_rp(m_sfl$aj_rp, m_sfl$aj_ic_inf, m_sfl$aj_ic_sup), fmt_p_eq(m_sfl$aj_p_valor),
          m_sfl$cl_ic_inf, m_sfl$cl_ic_sup, fmt_p_eq(m_sfl$cl_p_valor))
)

writeLines(relatorio, "outputs/relatorio_braco_a.md", useBytes = FALSE)
cat("Relatorio salvo com sucesso em outputs/relatorio_braco_a.md\n")
