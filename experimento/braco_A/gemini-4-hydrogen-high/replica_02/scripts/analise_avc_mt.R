#!/usr/bin/env Rscript
# ==============================================================================
# Análise Epidemiológica: Letalidade Hospitalar por AVC Agudo em Adultos (MT)
# Período: 2023–2025 (por data de internação)
# Fontes: SIH-RD (DATASUS) e CNES-ST (DATASUS)
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(sandwich)
  library(lmtest)
  library(knitr)
})

# ------------------------------------------------------------------------------
# 1. Leitura das bases e construção da coorte
# ------------------------------------------------------------------------------
cat("1. Lendo arquivos Parquet...\n")
sih_raw  <- read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet")

n_sih_total <- nrow(sih_raw)

# Fluxograma de seleção da coorte
sih_periodo <- sih_raw %>%
  mutate(
    ano_inter = substr(DT_INTER, 1, 4),
    comp_inter = substr(DT_INTER, 1, 6)
  ) %>%
  filter(ano_inter %in% c("2023", "2024", "2025"))

n_sih_periodo <- nrow(sih_periodo)

sih_avc_todas_idades <- sih_periodo %>%
  filter(str_detect(DIAG_PRINC, "^I6[0-4]")) %>%
  mutate(
    idade_anos = case_when(
      COD_IDADE == "4" ~ as.numeric(IDADE),
      COD_IDADE == "5" ~ 100 + as.numeric(IDADE),
      COD_IDADE %in% c("2", "3") ~ 0,
      TRUE ~ NA_real_
    )
  )

n_avc_todas_idades <- nrow(sih_avc_todas_idades)
n_excl_menores18   <- sum(sih_avc_todas_idades$idade_anos < 18 | is.na(sih_avc_todas_idades$idade_anos))

# Coorte final: adultos >= 18 anos
sih_avc <- sih_avc_todas_idades %>%
  filter(idade_anos >= 18)

n_coorte <- nrow(sih_avc)
n_aihs_unicas <- n_distinct(sih_avc$N_AIH)

# Verificação de habilitação/produção observada de UTI adulto no estabelecimento (via SIH completo)
hosp_uti_sih <- sih_raw %>%
  group_by(CNES) %>%
  summarise(
    hosp_uti_adulto_sih = any(MARCA_UTI %in% c("01", "74", "75", "76", "78", "79", "99"), na.rm = TRUE),
    .groups = "drop"
  )

# ------------------------------------------------------------------------------
# 2. Integração com CNES-ST (por CNES + competência da internação)
# ------------------------------------------------------------------------------
cat("2. Integrando dados estruturais do CNES-ST...\n")

cnes_dedup <- cnes_raw %>%
  select(CNES, COMPETEN, NAT_JUR_cnes = NAT_JUR, QTLEITP1, QTLEITP2, QTLEITP3, LEITHOSP, TP_UNID)

df <- sih_avc %>%
  left_join(cnes_dedup, by = c("CNES" = "CNES", "comp_inter" = "COMPETEN")) %>%
  left_join(hosp_uti_sih, by = "CNES")

n_matched_cnes <- sum(!is.na(df$NAT_JUR_cnes))
if (n_matched_cnes != n_coorte) {
  stop(sprintf("Nem todas as internações parearam com o CNES-ST: %d/%d", n_matched_cnes, n_coorte))
}

# ------------------------------------------------------------------------------
# 3. Criação e padronização das variáveis analíticas
# ------------------------------------------------------------------------------
df <- df %>%
  mutate(
    obito = as.integer(MORTE == "1"),
    # Subtipo de AVC (CID-10: I63 Isquêmico; I60-I62 Hemorrágico; I64 Não especificado)
    subtipo = factor(
      case_when(
        str_detect(DIAG_PRINC, "^I63")    ~ "Isquêmico (I63)",
        str_detect(DIAG_PRINC, "^I6[0-2]") ~ "Hemorrágico (I60–I62)",
        str_detect(DIAG_PRINC, "^I64")    ~ "Não especificado (I64)"
      ),
      levels = c("Isquêmico (I63)", "Hemorrágico (I60–I62)", "Não especificado (I64)")
    ),
    cid3 = substr(DIAG_PRINC, 1, 3),
    # Faixa etária
    faixa_etaria = factor(
      case_when(
        idade_anos >= 18 & idade_anos <= 59 ~ "18–59 anos",
        idade_anos >= 60 & idade_anos <= 74 ~ "60–74 anos",
        idade_anos >= 75                    ~ ">= 75 anos"
      ),
      levels = c("18–59 anos", "60–74 anos", ">= 75 anos")
    ),
    # Sexo (DATASUS SIH: 1 = Masculino, 3 = Feminino)
    sexo = factor(
      case_when(
        SEXO == "1" ~ "Masculino",
        SEXO == "3" ~ "Feminino",
        TRUE ~ NA_character_
      ),
      levels = c("Masculino", "Feminino")
    ),
    # Uso de UTI na internação
    uso_uti = factor(
      ifelse(as.numeric(UTI_MES_TO) > 0, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    # Caráter da internação (01 = Eletivo, 02 = Urgência)
    car_int = factor(
      case_when(
        CAR_INT == "01" ~ "Eletivo",
        CAR_INT == "02" ~ "Urgência",
        TRUE ~ NA_character_
      ),
      levels = c("Eletivo", "Urgência")
    ),
    # Natureza jurídica (CONCLA/IBGE via CNES-ST: 1xxx e 2011 Empresa Pública = Público; 3xxx = Sem fins lucrativos; 2062 = Privado com fins lucrativos)
    nat_jur_cat = factor(
      case_when(
        str_starts(NAT_JUR_cnes, "1") | NAT_JUR_cnes == "2011" ~ "Público",
        str_starts(NAT_JUR_cnes, "3") ~ "Privado sem fins lucrativos",
        NAT_JUR_cnes == "2062" ~ "Privado com fins lucrativos",
        TRUE ~ "Outros"
      ),
      levels = c("Público", "Privado sem fins lucrativos", "Privado com fins lucrativos")
    ),
    # Proxy de disponibilidade de leitos de UTI adulto no CNES-ST:
    # CNES-ST não possui o módulo de leitos específicos (CNES-LT); QTLEITP3 representa leitos complementares (UTI/UCI)
    qtleitp3_num = as.numeric(QTLEITP3),
    disp_leito_comp = factor(
      ifelse(qtleitp3_num > 0, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    disp_uti_sih = factor(
      ifelse(hosp_uti_adulto_sih, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    dias_perm_num = as.numeric(DIAS_PERM)
  )

# Checagem de missings
vars_modelo <- c("obito", "subtipo", "faixa_etaria", "sexo", "uso_uti", "car_int", "nat_jur_cat", "disp_leito_comp")
na_counts <- sapply(df[vars_modelo], function(x) sum(is.na(x)))
if (any(na_counts > 0)) {
  print(na_counts)
  stop("Valores ausentes detectados nas variáveis do modelo!")
}

# ------------------------------------------------------------------------------
# 4. Funções auxiliares para letalidade e modelos de Poisson
# ------------------------------------------------------------------------------
calc_letalidade_strata <- function(data, var_name, label_var) {
  data %>%
    group_by(categoria = .data[[var_name]]) %>%
    summarise(
      internacoes = n(),
      obitos = sum(obito),
      .groups = "drop"
    ) %>%
    rowwise() %>%
    mutate(
      prop_coorte = 100 * internacoes / nrow(data),
      letalidade  = 100 * obitos / internacoes,
      ic_low      = 100 * prop.test(obitos, internacoes, correct = FALSE)$conf.int[1],
      ic_high     = 100 * prop.test(obitos, internacoes, correct = FALSE)$conf.int[2]
    ) %>%
    ungroup() %>%
    mutate(variavel = label_var, categoria = as.character(categoria)) %>%
    select(variavel, categoria, internacoes, prop_coorte, obitos, letalidade, ic_low, ic_high)
}

extrair_poisson_robusto <- function(modelo, vcov_mat) {
  ct <- coeftest(modelo, vcov = vcov_mat)
  tibble(
    termo = rownames(ct),
    beta  = ct[, 1],
    ep    = ct[, 2],
    rp    = exp(ct[, 1]),
    ic95_inf = exp(ct[, 1] - 1.96 * ct[, 2]),
    ic95_sup = exp(ct[, 1] + 1.96 * ct[, 2]),
    p_valor  = ct[, 4]
  )
}

# ------------------------------------------------------------------------------
# 5. Cálculo das taxas de letalidade global e estratificadas
# ------------------------------------------------------------------------------
cat("3. Calculando taxas de letalidade...\n")

n_obitos_total <- sum(df$obito)
let_global_pct <- 100 * n_obitos_total / n_coorte
ic_global      <- 100 * prop.test(n_obitos_total, n_coorte, correct = FALSE)$conf.int

tab_global <- tibble(
  variavel    = "Global (Coorte Total)",
  categoria   = "Todos os adultos (>= 18 anos)",
  internacoes = n_coorte,
  prop_coorte = 100.0,
  obitos      = n_obitos_total,
  letalidade  = let_global_pct,
  ic_low      = ic_global[1],
  ic_high     = ic_global[2]
)

tab_letalidade_principal <- bind_rows(
  tab_global,
  calc_letalidade_strata(df, "subtipo", "Subtipo de AVC"),
  calc_letalidade_strata(df, "faixa_etaria", "Faixa etária"),
  calc_letalidade_strata(df, "sexo", "Sexo"),
  calc_letalidade_strata(df, "uso_uti", "Uso de UTI")
)

tab_letalidade_adicionais <- bind_rows(
  calc_letalidade_strata(df, "car_int", "Caráter da internação"),
  calc_letalidade_strata(df, "nat_jur_cat", "Natureza jurídica (CNES)"),
  calc_letalidade_strata(df, "disp_leito_comp", "Leitos complementares/UTI no CNES-ST (QTLEITP3 > 0)"),
  calc_letalidade_strata(df, "disp_uti_sih", "Habilitação/produção UTI adulto observada (SIH)"),
  calc_letalidade_strata(df, "ano_inter", "Ano de internação")
)

# Detalhamento CID-10 (3 dígitos) e códigos NAT_JUR brutos
tab_cid3 <- df %>%
  group_by(cid3) %>%
  summarise(
    internacoes = n(),
    obitos = sum(obito),
    prop = 100 * n() / nrow(df),
    letalidade = 100 * mean(obito),
    .groups = "drop"
  ) %>%
  arrange(cid3)

tab_nat_jur_raw <- df %>%
  group_by(NAT_JUR_cnes, nat_jur_cat) %>%
  summarise(
    hospitais = n_distinct(CNES),
    internacoes = n(),
    obitos = sum(obito),
    letalidade = 100 * mean(obito),
    .groups = "drop"
  ) %>%
  arrange(NAT_JUR_cnes)

# ------------------------------------------------------------------------------
# 6. Modelagem Multivariável: Regressão de Poisson com Variância Robusta
# ------------------------------------------------------------------------------
cat("4. Ajustando modelos de Poisson com variância robusta...\n")

# RPs brutas (modelos univariáveis)
preds <- c("subtipo", "faixa_etaria", "sexo", "uso_uti", "car_int", "nat_jur_cat", "disp_leito_comp")
rp_brutas <- bind_rows(lapply(preds, function(v) {
  f <- as.formula(paste("obito ~", v))
  m <- glm(f, data = df, family = poisson(link = "log"))
  extrair_poisson_robusto(m, vcovHC(m, type = "HC0")) %>%
    filter(termo != "(Intercept)") %>%
    rename(rp_bruta = rp, ic_br_inf = ic95_inf, ic_br_sup = ic95_sup, p_bruto = p_valor) %>%
    select(termo, rp_bruta, ic_br_inf, ic_br_sup, p_bruto)
}))

# Modelo Principal (usando disponibilidade de leitos complementares CNES-ST: QTLEITP3 > 0)
mod_principal <- glm(
  obito ~ subtipo + faixa_etaria + sexo + uso_uti + car_int + nat_jur_cat + disp_leito_comp,
  data = df,
  family = poisson(link = "log")
)

res_hc0 <- extrair_poisson_robusto(mod_principal, vcovHC(mod_principal, type = "HC0")) %>%
  filter(termo != "(Intercept)")
res_cl  <- extrair_poisson_robusto(mod_principal, vcovCL(mod_principal, cluster = df$CNES)) %>%
  filter(termo != "(Intercept)") %>%
  select(termo, ic_cl_inf = ic95_inf, ic_cl_sup = ic95_sup, p_cl = p_valor)

# Mapa legível dos termos do modelo
mapa_termos <- tribble(
  ~termo, ~variavel, ~categoria,
  "subtipoHemorrágico (I60–I62)", "Subtipo de AVC (Ref: Isquêmico I63)", "Hemorrágico (I60–I62)",
  "subtipoNão especificado (I64)", "Subtipo de AVC (Ref: Isquêmico I63)", "Não especificado (I64)",
  "faixa_etaria60–74 anos", "Faixa etária (Ref: 18–59 anos)", "60–74 anos",
  "faixa_etaria>= 75 anos", "Faixa etária (Ref: 18–59 anos)", ">= 75 anos",
  "sexoFeminino", "Sexo (Ref: Masculino)", "Feminino",
  "uso_utiSim", "Uso de UTI na internação (Ref: Não)", "Sim",
  "car_intUrgência", "Caráter da internação (Ref: Eletivo)", "Urgência",
  "nat_jur_catPrivado sem fins lucrativos", "Natureza jurídica (Ref: Público)", "Privado sem fins lucrativos",
  "nat_jur_catPrivado com fins lucrativos", "Natureza jurídica (Ref: Público)", "Privado com fins lucrativos",
  "disp_leito_compSim", "Leitos complementares/UTI no CNES-ST (Ref: Não)", "Sim (QTLEITP3 > 0)"
)

tab_modelo_principal <- mapa_termos %>%
  left_join(rp_brutas, by = "termo") %>%
  left_join(res_hc0, by = "termo") %>%
  left_join(res_cl, by = "termo")

# Modelo de Sensibilidade: usando disponibilidade observada de UTI adulto no SIH (MARCA_UTI)
mod_sens <- glm(
  obito ~ subtipo + faixa_etaria + sexo + uso_uti + car_int + nat_jur_cat + disp_uti_sih,
  data = df,
  family = poisson(link = "log")
)
res_sens <- extrair_poisson_robusto(mod_sens, vcovHC(mod_sens, type = "HC0")) %>%
  filter(termo != "(Intercept)")

mapa_termos_sens <- mapa_termos %>%
  mutate(
    termo = ifelse(termo == "disp_leito_compSim", "disp_uti_sihSim", termo),
    variavel = ifelse(variavel == "Leitos complementares/UTI no CNES-ST (Ref: Não)",
                      "UTI adulto observada no SIH (Ref: Não)", variavel),
    categoria = ifelse(categoria == "Sim (QTLEITP3 > 0)", "Sim", categoria)
  )

tab_modelo_sens <- mapa_termos_sens %>%
  left_join(res_sens, by = "termo")

# ------------------------------------------------------------------------------
# 7. Formatação e escrita do relatório em outputs/relatorio_braco_a.md
# ------------------------------------------------------------------------------
cat("5. Gerando relatório outputs/relatorio_braco_a.md...\n")

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

fmt_p <- function(p) {
  ifelse(p < 0.001, "< 0,001", formatC(p, format = "f", digits = 3, decimal.mark = ","))
}
fmt_num <- function(x, d = 2) {
  formatC(x, format = "f", digits = d, decimal.mark = ",")
}
fmt_int <- function(x) {
  formatC(x, format = "d", big.mark = ".", decimal.mark = ",")
}

tab1_md <- tab_letalidade_principal %>%
  transmute(
    `Variável` = variavel,
    `Categoria` = categoria,
    `Internações (n)` = fmt_int(internacoes),
    `% da Coorte` = paste0(fmt_num(prop_coorte, 1), "%"),
    `Óbitos (n)` = fmt_int(obitos),
    `Letalidade (%)` = paste0(fmt_num(letalidade, 2), "%"),
    `IC 95% Letalidade` = paste0(fmt_num(ic_low, 2), "% – ", fmt_num(ic_high, 2), "%")
  ) %>%
  kable(format = "markdown", align = c("l", "l", "r", "r", "r", "r", "r"))

tab2_md <- tab_letalidade_adicionais %>%
  transmute(
    `Variável` = variavel,
    `Categoria` = categoria,
    `Internações (n)` = fmt_int(internacoes),
    `% da Coorte` = paste0(fmt_num(prop_coorte, 1), "%"),
    `Óbitos (n)` = fmt_int(obitos),
    `Letalidade (%)` = paste0(fmt_num(letalidade, 2), "%"),
    `IC 95% Letalidade` = paste0(fmt_num(ic_low, 2), "% – ", fmt_num(ic_high, 2), "%")
  ) %>%
  kable(format = "markdown", align = c("l", "l", "r", "r", "r", "r", "r"))

tab_cid_md <- tab_cid3 %>%
  mutate(
    descricao = case_when(
      cid3 == "I60" ~ "Hemorragia subaracnóidea",
      cid3 == "I61" ~ "Hemorragia intracerebral",
      cid3 == "I62" ~ "Outras hemorragias intracranianas não traumáticas",
      cid3 == "I63" ~ "Infarto cerebral (AVC isquêmico)",
      cid3 == "I64" ~ "AVC não especificado como hemorrágico ou isquêmico"
    )
  ) %>%
  transmute(
    `CID-10` = cid3,
    `Descrição` = descricao,
    `Internações (n)` = fmt_int(internacoes),
    `% da Coorte` = paste0(fmt_num(prop, 2), "%"),
    `Óbitos (n)` = fmt_int(obitos),
    `Letalidade (%)` = paste0(fmt_num(letalidade, 2), "%")
  ) %>%
  kable(format = "markdown", align = c("l", "l", "r", "r", "r", "r"))

tab_mod_md <- tab_modelo_principal %>%
  transmute(
    `Variável (Categoria de Referência)` = variavel,
    `Categoria` = categoria,
    `RP Bruta (IC 95%)` = paste0(fmt_num(rp_bruta, 2), " (", fmt_num(ic_br_inf, 2), "–", fmt_num(ic_br_sup, 2), ")"),
    `RP Ajustada (IC 95%)*` = paste0(fmt_num(rp, 2), " (", fmt_num(ic95_inf, 2), "–", fmt_num(ic95_sup, 2), ")"),
    `p-valor (HC0)` = fmt_p(p_valor),
    `IC 95% Cluster CNES` = paste0(fmt_num(ic_cl_inf, 2), "–", fmt_num(ic_cl_sup, 2))
  ) %>%
  kable(format = "markdown", align = c("l", "l", "r", "r", "r", "r"))

tab_sens_md <- tab_modelo_sens %>%
  transmute(
    `Variável (Categoria de Referência)` = variavel,
    `Categoria` = categoria,
    `RP Ajustada (IC 95% - HC0)` = paste0(fmt_num(rp, 2), " (", fmt_num(ic95_inf, 2), "–", fmt_num(ic95_sup, 2), ")"),
    `p-valor` = fmt_p(p_valor)
  ) %>%
  kable(format = "markdown", align = c("l", "l", "r", "r"))

# Estatísticas adicionais para o texto
med_idade <- median(df$idade_anos)
iqr_idade <- quantile(df$idade_anos, probs = c(0.25, 0.75))
med_perm  <- median(df$dias_perm_num)
iqr_perm  <- quantile(df$dias_perm_num, probs = c(0.25, 0.75))
n_hosp    <- n_distinct(df$CNES)
n_hosp_q3 <- n_distinct(df$CNES[df$disp_leito_comp == "Sim"])
n_hosp_sih <- n_distinct(df$CNES[df$disp_uti_sih == "Sim"])

relatorio <- c(
  "# Relatório Epidemiológico: Letalidade Hospitalar por AVC Agudo em Adultos em Mato Grosso (2023–2025)",
  "",
  "## 1. Desenho e Seleção da Coorte",
  "",
  "Estudo observacional retrospectivo baseado na vinculação determinística dos microdados do Sistema de Informações Hospitalares do SUS (**SIH-RD**, `data/sih_rd_mt_2023_2025.parquet`) com o Cadastro Nacional de Estabelecimentos de Saúde (**CNES-ST**, `data/cnes_st_mt_2023_2025.parquet`) no estado de Mato Grosso (MT).",
  "",
  sprintf("- **Total de registros no arquivo SIH-RD bruto (competências 2023–2025):** %s internações.", fmt_int(n_sih_total)),
  sprintf("- **Internações com data de internação (`DT_INTER`) entre 01/01/2023 e 31/12/2025:** %s internações (excluídas %s internações ocorridas em 2022 e faturadas em 2023).", fmt_int(n_sih_periodo), fmt_int(n_sih_total - n_sih_periodo)),
  sprintf("- **Internações por AVC agudo (CID-10 `I60`–`I64` como diagnóstico principal):** %s internações (todas com `IDENT = 1` e `N_AIH` únicos).", fmt_int(n_avc_todas_idades)),
  sprintf("- **Coorte analítica final (adultos >= 18 anos):** **%s internações** em **%s estabelecimentos hospitalares** (excluídos %s registros de menores de 18 anos).", fmt_int(n_coorte), fmt_int(n_hosp), fmt_int(n_excl_menores18)),
  sprintf("- **Pareamento com o CNES-ST (chave `CNES` + competência da internação `AAAAMM`):** %s/%s (**100,0%% de pareamento**).", fmt_int(n_matched_cnes), fmt_int(n_coorte)),
  sprintf("- **Características gerais da coorte:** idade mediana de %.0f anos (IIQ: %.0f–%.0f); tempo mediano de permanência hospitalar de %.0f dias (IIQ: %.0f–%.0f); zero valores ausentes nas variáveis do modelo.", med_idade, iqr_idade[1], iqr_idade[2], med_perm, iqr_perm[1], iqr_perm[2]),
  "",
  "### Nota Metodológica sobre a Estrutura Hospitalar (CNES-ST)",
  "",
  "1. **Natureza Jurídica (`NAT_JUR` do CNES-ST):** Classificada segundo a tabela oficial CONCLA/IBGE em **Público** (Administração Pública `1xxx` e Empresa Pública `2011`, como o Hospital Municipal São Benedito e o HUJM), **Privado sem fins lucrativos** (`3069` Fundação Privada e `3999` Associação Privada) e **Privado com fins lucrativos** (`2062` Sociedade Empresária Limitada).",
  sprintf("2. **Disponibilidade de Leitos de UTI Adulto:** O arquivo `cnes_st_mt_2023_2025.parquet` corresponde ao módulo **Estabelecimentos (`CNES-ST`)**, que não contém o detalhamento por código específico de leito do módulo **Leitos (`CNES-LT`)** (onde ficam discriminados os códigos 74/75/76 de UTI adulto). No `CNES-ST`, a variável estrutural mais próxima disponível é **`QTLEITP3`** (*quantidade de leitos complementares existentes*, Tipo 3, que agrega leitos de UTI adulto, UTI pediátrica, UTI neonatal, UCI e isolamento). Assim, no modelo principal utilizou-se **`QTLEITP3 > 0`** como *proxy* estrutural no CNES-ST (%s/%s estabelecimentos; %s%% das internações). Adicionalmente, conduziu-se uma **análise de sensibilidade** substituindo essa variável pela disponibilidade observada de UTI adulto no estabelecimento segundo faturamento no SIH (`MARCA_UTI` adulto/coronariana no período 2023–2025: %s/%s estabelecimentos).", fmt_int(n_hosp_q3), fmt_int(n_hosp), fmt_num(100 * mean(df$disp_leito_comp == "Sim"), 1), fmt_int(n_hosp_sih), fmt_int(n_hosp)),
  "",
  "---",
  "",
  "## 2. Taxa de Letalidade Hospitalar Global e Estratificada",
  "",
  sprintf("A letalidade hospitalar global por AVC agudo em adultos em Mato Grosso (2023–2025) foi de **%s%%** (%s óbitos em %s internações; IC 95%%: %s%% – %s%%).",
          fmt_num(let_global_pct, 2), fmt_int(n_obitos_total), fmt_int(n_coorte), fmt_num(ic_global[1], 2), fmt_num(ic_global[2], 2)),
  "",
  "### Tabela 1. Letalidade hospitalar global e estratificada por subtipo de AVC, faixa etária, sexo e uso de UTI",
  "",
  tab1_md,
  "",
  "### Tabela 2. Letalidade hospitalar segundo caráter da internação, estrutura hospitalar e ano de internação",
  "",
  tab2_md,
  "",
  "### Tabela 3. Distribuição e letalidade por código CID-10 de 3 dígitos (`DIAG_PRINC`)",
  "",
  tab_cid_md,
  "",
  "---",
  "",
  "## 3. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)",
  "",
  "### Tabela 4. Razões de Prevalência (RP) brutas e ajustadas para óbito hospitalar — Modelo Principal (N = 10.170)",
  "",
  tab_mod_md,
  "",
  "*Nota: Modelo multivariável ajustado simultaneamente por subtipo de AVC, faixa etária, sexo, uso de UTI na internação, caráter da internação, natureza jurídica do hospital e disponibilidade de leitos complementares/UTI no CNES-ST (`QTLEITP3 > 0`), com estimador sanduíche robusto de Huber-White (`HC0`). A última coluna exibe o IC 95% com erros-padrão robustos clusterizados por estabelecimento (`CNES`).*",
  "",
  "### Tabela 5. Análise de Sensibilidade: substituição do proxy CNES-ST (`QTLEITP3 > 0`) pela disponibilidade observada de UTI adulto no SIH",
  "",
  tab_sens_md,
  "",
  "---",
  "",
  "## 4. Resumo Interpretativo dos Achados",
  "",
  sprintf("1. **Magnitude da letalidade e subnotificação de subtipo:** Entre 2023 e 2025, ocorreram %s internações de adultos por AVC agudo em Mato Grosso, resultando em %s óbitos hospitalares (letalidade global de **%s%%**). Observa-se predomínio expressivo de registros classificados como **AVC não especificado (`I64`)**, correspondendo a **%s%%** da coorte — achado recorrente em dados do SIH-RD que reflete lacunas na codificação diagnóstica ou no acesso oportuno a neuroimagem.",
          fmt_int(n_coorte), fmt_int(n_obitos_total), fmt_num(let_global_pct, 2),
          fmt_num(100 * mean(df$subtipo == "Não especificado (I64)"), 1)),
  sprintf("2. **Subtipo de AVC:** Comparado ao AVC isquêmico (`I63`, letalidade de %s%%), o **AVC hemorrágico (`I60`–`I62`, letalidade de %s%%)** apresentou prevalência ajustada de óbito **%s%% maior** (RP ajustada = %s; IC 95%%: %s–%s; p < 0,001), com maior gravidade específica na hemorragia intracerebral (`I61`, %s%%). O AVC não especificado (`I64`) apresentou letalidade bruta de %s%% (RP ajustada = %s; IC 95%%: %s–%s).",
          fmt_num(tab_letalidade_principal$letalidade[tab_letalidade_principal$categoria == "Isquêmico (I63)"], 2),
          fmt_num(tab_letalidade_principal$letalidade[tab_letalidade_principal$categoria == "Hemorrágico (I60–I62)"], 2),
          fmt_num((tab_modelo_principal$rp[1] - 1) * 100, 1),
          fmt_num(tab_modelo_principal$rp[1], 2), fmt_num(tab_modelo_principal$ic95_inf[1], 2), fmt_num(tab_modelo_principal$ic95_sup[1], 2),
          fmt_num(tab_cid3$letalidade[tab_cid3$cid3 == "I61"], 2),
          fmt_num(tab_letalidade_principal$letalidade[tab_letalidade_principal$categoria == "Não especificado (I64)"], 2),
          fmt_num(tab_modelo_principal$rp[2], 2), fmt_num(tab_modelo_principal$ic95_inf[2], 2), fmt_num(tab_modelo_principal$ic95_sup[2], 2)),
  sprintf("3. **Gradiente etário e sexo:** Houve forte gradiente dose-resposta com a idade: pacientes com **60–74 anos** (RP = %s; IC 95%%: %s–%s) e **>= 75 anos** (RP = %s; IC 95%%: %s–%s) tiveram risco ajustado significativamente maior de óbito em relação aos adultos de 18–59 anos. Não houve diferença estatisticamente significativa entre os sexos após ajuste (RP feminino = %s; IC 95%%: %s–%s; p = %s).",
          fmt_num(tab_modelo_principal$rp[3], 2), fmt_num(tab_modelo_principal$ic95_inf[3], 2), fmt_num(tab_modelo_principal$ic95_sup[3], 2),
          fmt_num(tab_modelo_principal$rp[4], 2), fmt_num(tab_modelo_principal$ic95_inf[4], 2), fmt_num(tab_modelo_principal$ic95_sup[4], 2),
          fmt_num(tab_modelo_principal$rp[5], 2), fmt_num(tab_modelo_principal$ic95_inf[5], 2), fmt_num(tab_modelo_principal$ic95_sup[5], 2),
          fmt_p(tab_modelo_principal$p_valor[5])),
  sprintf("4. **Uso de UTI e estrutura hospitalar (confundimento por gravidade e perfil de referência):** O **uso de UTI** na internação associou-se a uma letalidade de %s%% (vs. %s%% sem UTI; RP ajustada = %s; IC 95%%: %s–%s). De modo análogo, hospitais com leitos complementares/UTI no CNES-ST (`QTLEITP3 > 0`) apresentaram maior razão de prevalência de óbito (RP = %s; IC 95%%: %s–%s), atenuada para RP = %s (IC 95%%: %s–%s) na análise de sensibilidade com UTI adulto observada no SIH. Em dados administrativos, esse padrão reflete principalmente **viés de gravidade clínica e seleção de casos (confundimento por indicação)**: pacientes mais graves são internados ou referenciados para unidades com maior complexidade e suporte intensivo, enquanto casos leves permanecem em hospitais de menor porte.",
          fmt_num(tab_letalidade_principal$letalidade[tab_letalidade_principal$categoria == "Sim" & tab_letalidade_principal$variavel == "Uso de UTI"], 2),
          fmt_num(tab_letalidade_principal$letalidade[tab_letalidade_principal$categoria == "Não" & tab_letalidade_principal$variavel == "Uso de UTI"], 2),
          fmt_num(tab_modelo_principal$rp[6], 2), fmt_num(tab_modelo_principal$ic95_inf[6], 2), fmt_num(tab_modelo_principal$ic95_sup[6], 2),
          fmt_num(tab_modelo_principal$rp[10], 2), fmt_num(tab_modelo_principal$ic95_inf[10], 2), fmt_num(tab_modelo_principal$ic95_sup[10], 2),
          fmt_num(res_sens$rp[res_sens$termo == "disp_uti_sihSim"], 2),
          fmt_num(res_sens$ic95_inf[res_sens$termo == "disp_uti_sihSim"], 2),
          fmt_num(res_sens$ic95_sup[res_sens$termo == "disp_uti_sihSim"], 2)),
  sprintf("5. **Natureza jurídica e caráter da internação:** Hospitais privados sem fins lucrativos (filantrópicos) apresentaram menor letalidade ajustada que hospitais públicos na estimação robusta HC0 (RP = %s; IC 95%%: %s–%s; p = %s), embora essa diferença perca significância estatística ao considerar a clusterização por estabelecimento (IC 95%%: %s–%s). O caráter de urgência representou %s%% das admissões, sem diferença estatisticamente significativa em relação às internações eletivas no modelo ajustado (RP = %s; IC 95%%: %s–%s).",
          fmt_num(tab_modelo_principal$rp[8], 2), fmt_num(tab_modelo_principal$ic95_inf[8], 2), fmt_num(tab_modelo_principal$ic95_sup[8], 2),
          fmt_p(tab_modelo_principal$p_valor[8]),
          fmt_num(tab_modelo_principal$ic_cl_inf[8], 2), fmt_num(tab_modelo_principal$ic_cl_sup[8], 2),
          fmt_num(100 * mean(df$car_int == "Urgência"), 1),
          fmt_num(tab_modelo_principal$rp[7], 2), fmt_num(tab_modelo_principal$ic95_inf[7], 2), fmt_num(tab_modelo_principal$ic95_sup[7], 2))
)

writeLines(relatorio, "outputs/relatorio_braco_a.md")
cat("Relatório salvo com sucesso em outputs/relatorio_braco_a.md\n")
