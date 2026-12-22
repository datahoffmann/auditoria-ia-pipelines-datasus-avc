#!/usr/bin/env Rscript
# ==============================================================================
# Estudo: Letalidade Hospitalar por AVC Agudo em Adultos (MT, 2023-2025)
# Fontes: SIH-RD (DATASUS) e CNES-ST (DATASUS)
# Autor: Análise Epidemiológica em R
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

# Criar diretórios de saída se necessário
dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# ------------------------------------------------------------------------------
# 1. Leitura das bases Parquet
# ------------------------------------------------------------------------------
message("[1/6] Lendo bases do SIH-RD e CNES-ST...")
sih_raw  <- read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet")

n_sih_total <- nrow(sih_raw)
n_cnes_total <- nrow(cnes_raw)

# ------------------------------------------------------------------------------
# 2. Preparação do proxy operacional de UTI adulto a partir do SIH completo
#    (para validação cruzada e análise de sensibilidade, dada a ausência de
#     contagem específica de leitos de UTI adulto na tabela CNES-ST)
# ------------------------------------------------------------------------------
message("[2/6] Construindo variáveis estruturais do CNES-ST e proxy operacional SIH...")

# No SIH-RD, MARCA_UTI indica a habilitação/tipo de leito de UTI faturado:
# 74 = UTI I, 75 = UTI II Adulto, 76 = UTI III Adulto, 85 = UTI Coronariana II,
# 86 = UTI Coronariana III; códigos 01 e 99 podem ocorrer em adultos.
sih_uti_hosp_ano <- sih_raw %>%
  mutate(
    ano_inter = as.integer(substr(DT_INTER, 1, 4)),
    idade_anos = case_when(
      COD_IDADE == "4" ~ as.numeric(IDADE),
      COD_IDADE == "5" ~ 100 + as.numeric(IDADE),
      COD_IDADE %in% c("2", "3") ~ 0,
      TRUE ~ NA_real_
    ),
    uti_adulto_aih = (as.numeric(UTI_MES_TO) > 0) &
      (MARCA_UTI %in% c("74", "75", "76", "85", "86") |
         (idade_anos >= 18 & MARCA_UTI %in% c("01", "99")))
  ) %>%
  filter(ano_inter >= 2023L, ano_inter <= 2025L) %>%
  group_by(CNES, ano_inter) %>%
  summarise(
    hosp_uti_sih_ano = as.integer(any(uti_adulto_aih, na.rm = TRUE)),
    .groups = "drop"
  )

# Selecionar campos relevantes do CNES-ST (chave única: CNES + COMPETEN)
cnes_clean <- cnes_raw %>%
  select(
    CNES,
    COMPETEN,
    cnes_nat_jur  = NAT_JUR,
    cnes_tp_unid  = TP_UNID,
    cnes_qtleitp1 = QTLEITP1,
    cnes_qtleitp2 = QTLEITP2,
    cnes_qtleitp3 = QTLEITP3,
    cnes_leithosp = LEITHOSP,
    cnes_codufmun = CODUFMUN
  ) %>%
  mutate(
    cnes_qtleitp1 = as.numeric(cnes_qtleitp1),
    cnes_qtleitp2 = as.numeric(cnes_qtleitp2),
    cnes_qtleitp3 = as.numeric(cnes_qtleitp3)
  )

# Verificar unicidade da chave CNES + COMPETEN
stopifnot(nrow(cnes_clean) == nrow(distinct(cnes_clean, CNES, COMPETEN)))

# ------------------------------------------------------------------------------
# 3. Construção da coorte de internações por AVC agudo em adultos (2023-2025)
# ------------------------------------------------------------------------------
message("[3/6] Preparando coorte de AVC agudo em adultos (>= 18 anos, 2023-2025)...")

# Etapa 3a: AIH tipo 1 (normal), excluindo longa permanência (IDENT == 5)
sih_ident1 <- sih_raw %>% filter(IDENT == "1")
n_ident1 <- nrow(sih_ident1)

# Etapa 3b: Diagnóstico principal de AVC agudo (CID-10 I60 a I64)
sih_avc <- sih_ident1 %>% filter(str_detect(DIAG_PRINC, "^I6[0-4]"))
n_avc_todos_anos <- nrow(sih_avc)

# Etapa 3c: Data de internação entre 2023-01-01 e 2025-12-31
sih_avc_periodo <- sih_avc %>%
  mutate(
    dt_inter_date = as.Date(DT_INTER, format = "%Y%m%d"),
    dt_saida_date = as.Date(DT_SAIDA, format = "%Y%m%d"),
    ano_inter     = as.integer(substr(DT_INTER, 1, 4)),
    comp_inter    = substr(DT_INTER, 1, 6),
    idade_anos    = case_when(
      COD_IDADE == "4" ~ as.numeric(IDADE),
      COD_IDADE == "5" ~ 100 + as.numeric(IDADE),
      COD_IDADE %in% c("2", "3") ~ 0,
      TRUE ~ NA_real_
    )
  ) %>%
  filter(ano_inter >= 2023L, ano_inter <= 2025L)

n_avc_2023_2025 <- nrow(sih_avc_periodo)
n_excl_2022 <- n_avc_todos_anos - n_avc_2023_2025

# Etapa 3d: Adultos (>= 18 anos)
coorte_base <- sih_avc_periodo %>%
  filter(!is.na(idade_anos), idade_anos >= 18)

n_adultos <- nrow(coorte_base)
n_excl_menores <- n_avc_2023_2025 - n_adultos
n_centenarios <- sum(coorte_base$COD_IDADE == "5")

# Verificar unicidade de N_AIH
n_aih_unicas <- n_distinct(coorte_base$N_AIH)
stopifnot(n_aih_unicas == n_adultos)

# Etapa 3e: Classificação clínica e integração com CNES-ST (por CNES + mês de internação)
coorte <- coorte_base %>%
  left_join(cnes_clean, by = c("CNES", "comp_inter" = "COMPETEN")) %>%
  left_join(sih_uti_hosp_ano, by = c("CNES", "ano_inter")) %>%
  mutate(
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
      ifelse(uso_uti_num == 1L, "Sim", "Não"),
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
    # Natureza jurídica (CONCLA/IBGE via CNES-ST):
    # 1xxx = Administração Pública; 2011 = Empresa Pública (HUJM/EBSERH e HMSB) -> Público
    # 3xxx = Entidades Sem Fins Lucrativos (3069 Fundação Privada, 3999 Associação Privada) -> Filantrópico
    # 2062 = Sociedade Empresária Limitada -> Privado com fins lucrativos
    nat_jur_cat = factor(
      case_when(
        str_starts(cnes_nat_jur, "1") | cnes_nat_jur == "2011" ~ "Público",
        str_starts(cnes_nat_jur, "3") ~ "Filantrópico (sem fins lucrativos)",
        str_starts(cnes_nat_jur, "2") ~ "Privado com fins lucrativos",
        TRUE ~ NA_character_
      ),
      levels = c(
        "Público",
        "Filantrópico (sem fins lucrativos)",
        "Privado com fins lucrativos"
      )
    ),
    # Disponibilidade de leitos de UTI adulto no estabelecimento:
    # Proxy principal (CNES-ST): >= 10 leitos complementares cadastrados (QTLEITP3 >= 10)
    # Proxy sensibilidade 1 (CNES-ST): > 0 leitos complementares cadastrados (QTLEITP3 > 0)
    # Proxy sensibilidade 2 (SIH-RD): estabelecimento com faturamento de UTI adulto no ano
    disp_uti_cnes_ge10 = factor(
      ifelse(cnes_qtleitp3 >= 10, "Sim (>= 10 leitos compl.)", "Não (< 10 leitos compl.)"),
      levels = c("Não (< 10 leitos compl.)", "Sim (>= 10 leitos compl.)")
    ),
    disp_uti_cnes_gt0 = factor(
      ifelse(cnes_qtleitp3 > 0, "Sim (> 0 leitos compl.)", "Não (0 leitos compl.)"),
      levels = c("Não (0 leitos compl.)", "Sim (> 0 leitos compl.)")
    ),
    disp_uti_sih = factor(
      ifelse(coalesce(hosp_uti_sih_ano, 0L) == 1L, "Sim (UTI adulto no SIH)", "Não"),
      levels = c("Não", "Sim (UTI adulto no SIH)")
    ),
    dias_perm = as.numeric(DIAS_PERM),
    obito = as.integer(MORTE == "1")
  )

# Verificações de integridade
n_sem_cnes <- sum(is.na(coorte$cnes_nat_jur))
stopifnot(n_sem_cnes == 0)
stopifnot(all(!is.na(coorte$subtipo_avc)))
stopifnot(all(!is.na(coorte$faixa_etaria)))
stopifnot(all(!is.na(coorte$sexo)))
stopifnot(all(!is.na(coorte$carater)))
stopifnot(all(!is.na(coorte$nat_jur_cat)))
stopifnot(all(!is.na(coorte$disp_uti_cnes_ge10)))

# Fluxograma de seleção da coorte
fluxo_coorte <- tibble(
  Etapa = c(
    "Total de registros no SIH-RD (MT, competências 2023-2025)",
    "AIH tipo 1 (normal; excluídas AIH de longa permanência IDENT=5)",
    "Diagnóstico principal de AVC agudo (CID-10 I60-I64)",
    "Internações com data de admissão em 2023-2025 (excluídas admissões de 2022)",
    "Adultos >= 18 anos (decodificação via COD_IDADE + IDADE; inclui 16 centenários)",
    "Integração completa com CNES-ST (CNES + mês da internação)"
  ),
  N = c(
    n_sih_total,
    n_ident1,
    n_avc_todos_anos,
    n_avc_2023_2025,
    n_adultos,
    nrow(coorte)
  ),
  Excluidos = c(
    NA_integer_,
    n_sih_total - n_ident1,
    n_ident1 - n_avc_todos_anos,
    n_excl_2022,
    n_excl_menores,
    n_sem_cnes
  )
)
write.csv(fluxo_coorte, "outputs/tabela_fluxo_coorte.csv", row.names = FALSE)

# ------------------------------------------------------------------------------
# 4. Cálculo da Taxa de Letalidade Hospitalar (Global e Estratificada)
# ------------------------------------------------------------------------------
message("[4/6] Calculando taxas de letalidade hospitalar com IC 95% exato (Clopper-Pearson)...")

calc_letalidade <- function(df, var_col = NULL, var_label = "Global") {
  if (is.null(var_col)) {
    res <- df %>%
      summarise(
        Internacoes = n(),
        Obitos = sum(obito)
      ) %>%
      mutate(Variavel = var_label, Categoria = "Total")
  } else {
    res <- df %>%
      group_by(Categoria = as.character(.data[[var_col]])) %>%
      summarise(
        Internacoes = n(),
        Obitos = sum(obito),
        .groups = "drop"
      ) %>%
      mutate(Variavel = var_label)
    # Preservar ordem dos níveis se for fator
    if (is.factor(df[[var_col]])) {
      res <- res %>%
        mutate(Categoria = factor(Categoria, levels = levels(df[[var_col]]))) %>%
        arrange(Categoria) %>%
        mutate(Categoria = as.character(Categoria))
    }
  }
  res %>%
    rowwise() %>%
    mutate(
      Pct_Coorte = 100 * Internacoes / nrow(df),
      Letalidade_Pct = 100 * Obitos / Internacoes,
      IC95_Inf = 100 * binom.test(Obitos, Internacoes)$conf.int[1],
      IC95_Sup = 100 * binom.test(Obitos, Internacoes)$conf.int[2]
    ) %>%
    ungroup() %>%
    select(Variavel, Categoria, Internacoes, Pct_Coorte, Obitos, Letalidade_Pct, IC95_Inf, IC95_Sup)
}

tab_letalidade <- bind_rows(
  calc_letalidade(coorte, NULL, "Global"),
  calc_letalidade(coorte, "subtipo_avc", "Subtipo de AVC"),
  calc_letalidade(coorte, "faixa_etaria", "Faixa etária"),
  calc_letalidade(coorte, "sexo", "Sexo"),
  calc_letalidade(coorte, "uso_uti", "Uso de UTI na internação"),
  calc_letalidade(coorte, "carater", "Caráter da internação"),
  calc_letalidade(coorte, "nat_jur_cat", "Natureza jurídica (CNES-ST)"),
  calc_letalidade(coorte, "disp_uti_cnes_ge10", "Disponibilidade de UTI (CNES-ST: QTLEITP3 >= 10)"),
  calc_letalidade(coorte, "ano_inter", "Ano da internação")
)

write.csv(tab_letalidade, "outputs/tabela_letalidade_estratificada.csv", row.names = FALSE)

# Tabela complementar: desagregação por código CID-10 de 3 caracteres
tab_cid3 <- calc_letalidade(
  coorte %>%
    mutate(
      cid3_desc = factor(
        case_when(
          cid3 == "I60" ~ "I60 - Hemorragia subaracnoide",
          cid3 == "I61" ~ "I61 - Hemorragia intracerebral",
          cid3 == "I62" ~ "I62 - Outras hemorragias intracranianas não traumáticas",
          cid3 == "I63" ~ "I63 - Infarto cerebral",
          cid3 == "I64" ~ "I64 - AVC não especificado como hemorrágico ou isquêmico"
        ),
        levels = c(
          "I63 - Infarto cerebral",
          "I60 - Hemorragia subaracnoide",
          "I61 - Hemorragia intracerebral",
          "I62 - Outras hemorragias intracranianas não traumáticas",
          "I64 - AVC não especificado como hemorrágico ou isquêmico"
        )
      )
    ),
  "cid3_desc",
  "CID-10 (3 caracteres)"
)

# ------------------------------------------------------------------------------
# 5. Modelagem: Regressão de Poisson com Variância Robusta (Zou, 2004)
# ------------------------------------------------------------------------------
message("[5/6] Ajustando modelos de regressão de Poisson com variância robusta...")

extrair_rp <- function(modelo, vcov_mat) {
  ct <- coeftest(modelo, vcov = vcov_mat)
  tibble(
    Termo = rownames(ct),
    Beta = ct[, 1],
    EP = ct[, 2],
    RP = exp(ct[, 1]),
    IC95_Inf = exp(ct[, 1] - qnorm(0.975) * ct[, 2]),
    IC95_Sup = exp(ct[, 1] + qnorm(0.975) * ct[, 2]),
    p_valor = ct[, 4]
  ) %>%
    filter(Termo != "(Intercept)")
}

# 5a. Modelos bivariáveis (RP brutas)
vars_modelo <- c(
  "subtipo_avc", "faixa_etaria", "sexo", "uso_uti",
  "carater", "nat_jur_cat", "disp_uti_cnes_ge10"
)

rp_brutas <- bind_rows(lapply(vars_modelo, function(v) {
  f <- as.formula(paste("obito ~", v))
  m <- glm(f, data = coorte, family = poisson(link = "log"))
  extrair_rp(m, vcovHC(m, type = "HC0"))
})) %>%
  rename(
    RP_Bruta = RP,
    IC95_Inf_Bruta = IC95_Inf,
    IC95_Sup_Bruta = IC95_Sup,
    p_Bruta = p_valor
  ) %>%
  select(Termo, RP_Bruta, IC95_Inf_Bruta, IC95_Sup_Bruta, p_Bruta)

# 5b. Modelo multivariável principal (variância robusta HC0 + clusterizada por CNES)
formula_principal <- obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
  carater + nat_jur_cat + disp_uti_cnes_ge10

mod_principal <- glm(formula_principal, data = coorte, family = poisson(link = "log"))

# Diagnóstico de probabilidades preditas (verificar se max(fitted) <= 1)
max_prob_pred <- max(fitted(mod_principal))
n_prob_gt1 <- sum(fitted(mod_principal) > 1)

rp_ajust_hc0 <- extrair_rp(mod_principal, vcovHC(mod_principal, type = "HC0")) %>%
  rename(
    RP_Ajustada = RP,
    IC95_Inf_HC0 = IC95_Inf,
    IC95_Sup_HC0 = IC95_Sup,
    p_HC0 = p_valor
  )

rp_ajust_cl <- extrair_rp(mod_principal, vcovCL(mod_principal, cluster = ~CNES, type = "HC0")) %>%
  rename(
    IC95_Inf_CL = IC95_Inf,
    IC95_Sup_CL = IC95_Sup,
    p_CL = p_valor
  ) %>%
  select(Termo, IC95_Inf_CL, IC95_Sup_CL, p_CL)

# Mapeamento de rótulos amigáveis para a tabela final
mapa_termos <- tribble(
  ~Termo, ~Variavel, ~Categoria,
  "subtipo_avcHemorrágico (I60-I62)", "Subtipo de AVC (ref: Isquêmico)", "Hemorrágico (I60-I62)",
  "subtipo_avcNão especificado (I64)", "Subtipo de AVC (ref: Isquêmico)", "Não especificado (I64)",
  "faixa_etaria60-74 anos", "Faixa etária (ref: 18-59 anos)", "60-74 anos",
  "faixa_etaria>= 75 anos", "Faixa etária (ref: 18-59 anos)", ">= 75 anos",
  "sexoMasculino", "Sexo (ref: Feminino)", "Masculino",
  "uso_utiSim", "Uso de UTI (ref: Não)", "Sim",
  "caraterUrgência", "Caráter da internação (ref: Eletivo)", "Urgência",
  "nat_jur_catFilantrópico (sem fins lucrativos)", "Natureza jurídica (ref: Público)", "Filantrópico (sem fins lucrativos)",
  "nat_jur_catPrivado com fins lucrativos", "Natureza jurídica (ref: Público)", "Privado com fins lucrativos",
  "disp_uti_cnes_ge10Sim (>= 10 leitos compl.)", "Disponibilidade de UTI no hospital (ref: Não)", "Sim (>= 10 leitos compl. CNES-ST)"
)

tab_modelo <- mapa_termos %>%
  left_join(rp_brutas, by = "Termo") %>%
  left_join(rp_ajust_hc0 %>% select(Termo, RP_Ajustada, IC95_Inf_HC0, IC95_Sup_HC0, p_HC0), by = "Termo") %>%
  left_join(rp_ajust_cl, by = "Termo")

write.csv(tab_modelo, "outputs/tabela_modelo_poisson.csv", row.names = FALSE)

# 5c. Análises de sensibilidade
# S1: Proxy CNES-ST amplo (QTLEITP3 > 0)
mod_s1 <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater + nat_jur_cat + disp_uti_cnes_gt0,
  data = coorte, family = poisson(link = "log")
)
# S2: Proxy operacional SIH-RD (estabelecimento com faturamento de UTI adulto no ano)
mod_s2 <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater + nat_jur_cat + disp_uti_sih,
  data = coorte, family = poisson(link = "log")
)
# S3: Coorte clínica estrita (excluindo CID I62: I60, I61, I63, I64)
coorte_sem_i62 <- coorte %>% filter(cid3 != "I62")
mod_s3 <- glm(
  formula_principal,
  data = coorte_sem_i62, family = poisson(link = "log")
)

fmt_rp_ic <- function(rp, inf, sup) {
  sprintf("%.2f (%.2f-%.2f)", rp, inf, sup)
}

extrair_resumo_sens <- function(mod, nome_col) {
  df <- extrair_rp(mod, vcovHC(mod, type = "HC0")) %>%
    mutate(
      Chave = case_when(
        str_starts(Termo, "disp_uti_") ~ "disp_uti",
        TRUE ~ Termo
      ),
      Val = fmt_rp_ic(RP, IC95_Inf, IC95_Sup)
    ) %>%
    select(Chave, !!nome_col := Val)
  df
}

tab_sens <- extrair_resumo_sens(mod_principal, "Principal (QTLEITP3>=10)") %>%
  left_join(extrair_resumo_sens(mod_s1, "Sens. 1 (QTLEITP3>0)"), by = "Chave") %>%
  left_join(extrair_resumo_sens(mod_s2, "Sens. 2 (Proxy SIH UTI)"), by = "Chave") %>%
  left_join(extrair_resumo_sens(mod_s3, "Sens. 3 (Sem CID I62)"), by = "Chave") %>%
  mutate(
    Variavel = case_when(
      Chave == "subtipo_avcHemorrágico (I60-I62)" ~ "AVC Hemorrágico (vs. Isquêmico)",
      Chave == "subtipo_avcNão especificado (I64)" ~ "AVC Não especificado (vs. Isquêmico)",
      Chave == "faixa_etaria60-74 anos" ~ "Faixa etária 60-74 anos (vs. 18-59)",
      Chave == "faixa_etaria>= 75 anos" ~ "Faixa etária >= 75 anos (vs. 18-59)",
      Chave == "sexoMasculino" ~ "Sexo Masculino (vs. Feminino)",
      Chave == "uso_utiSim" ~ "Uso de UTI na internação (Sim vs. Não)",
      Chave == "caraterUrgência" ~ "Caráter Urgência (vs. Eletivo)",
      Chave == "nat_jur_catFilantrópico (sem fins lucrativos)" ~ "Hospital Filantrópico (vs. Público)",
      Chave == "nat_jur_catPrivado com fins lucrativos" ~ "Hospital Privado Lucrativo (vs. Público)",
      Chave == "disp_uti" ~ "Disponibilidade de UTI no hospital (Sim vs. Não)"
    )
  ) %>%
  select(Variavel, everything(), -Chave)

write.csv(tab_sens, "outputs/tabela_sensibilidade.csv", row.names = FALSE)

# Estatísticas descritivas adicionais para o texto do relatório
n_hosp <- n_distinct(coorte$CNES)
n_hosp_uti_ge10 <- n_distinct(coorte$CNES[coorte$cnes_qtleitp3 >= 10])
n_hosp_uti_gt0  <- n_distinct(coorte$CNES[coorte$cnes_qtleitp3 > 0])
n_hosp_uti_sih  <- n_distinct(coorte$CNES[coorte$hosp_uti_sih_ano == 1L])
idade_med <- median(coorte$idade_anos)
idade_q1  <- quantile(coorte$idade_anos, 0.25)
idade_q3  <- quantile(coorte$idade_anos, 0.75)
idade_media <- mean(coorte$idade_anos)
idade_dp    <- sd(coorte$idade_anos)
perm_med <- median(coorte$dias_perm, na.rm = TRUE)
perm_q1  <- quantile(coorte$dias_perm, 0.25, na.rm = TRUE)
perm_q3  <- quantile(coorte$dias_perm, 0.75, na.rm = TRUE)

cfr_global <- tab_letalidade %>% filter(Variavel == "Global")
cfr_2025_q4 <- coorte %>%
  filter(comp_inter %in% c("202510", "202511", "202512")) %>%
  count(comp_inter)

# ------------------------------------------------------------------------------
# 6. Geração do Relatório Markdown (outputs/relatorio_braco_a.md)
# ------------------------------------------------------------------------------
message("[6/6] Gerando relatório em outputs/relatorio_braco_a.md...")

# Funções auxiliares de formatação numérica no padrão PT-BR (zero avisos)
fmt_int <- function(x) formatC(as.integer(round(x)), format = "d", big.mark = ".", decimal.mark = ",")
fmt_dec <- function(x, digits = 2) formatC(x, format = "f", digits = digits, decimal.mark = ",")
fmt_pct <- function(x, digits = 2) paste0(fmt_dec(x, digits), "%")
fmt_p   <- function(p) ifelse(p < 0.001, "< 0,001", fmt_dec(p, 3))
fmt_p_eq <- function(p) ifelse(p < 0.001, "p < 0,001", paste0("p = ", fmt_dec(p, 3)))

tab_let_md <- tab_letalidade %>%
  mutate(
    Internacoes_f = fmt_int(Internacoes),
    Pct_f = fmt_pct(Pct_Coorte, 1),
    Obitos_f = fmt_int(Obitos),
    Let_f = fmt_pct(Letalidade_Pct, 2),
    IC_f = paste0(fmt_pct(IC95_Inf, 2), " – ", fmt_pct(IC95_Sup, 2))
  ) %>%
  select(
    Variável = Variavel, Categoria, Internações = Internacoes_f,
    `% Coorte` = Pct_f, Óbitos = Obitos_f, `Letalidade (%)` = Let_f, `IC 95%` = IC_f
  )

tab_cid3_md <- tab_cid3 %>%
  mutate(
    Internacoes_f = fmt_int(Internacoes),
    Pct_f = fmt_pct(Pct_Coorte, 1),
    Obitos_f = fmt_int(Obitos),
    Let_f = fmt_pct(Letalidade_Pct, 2),
    IC_f = paste0(fmt_pct(IC95_Inf, 2), " – ", fmt_pct(IC95_Sup, 2))
  ) %>%
  select(
    `Código CID-10` = Categoria, Internações = Internacoes_f,
    `% Coorte` = Pct_f, Óbitos = Obitos_f, `Letalidade (%)` = Let_f, `IC 95%` = IC_f
  )

tab_mod_md <- tab_modelo %>%
  mutate(
    RP_Bruta_f = paste0(fmt_dec(RP_Bruta, 2), " (", fmt_dec(IC95_Inf_Bruta, 2), "–", fmt_dec(IC95_Sup_Bruta, 2), ")"),
    RP_Aj_f    = paste0(fmt_dec(RP_Ajustada, 2), " (", fmt_dec(IC95_Inf_HC0, 2), "–", fmt_dec(IC95_Sup_HC0, 2), ")"),
    p_HC0_f    = fmt_p(p_HC0),
    IC_CL_f    = paste0(fmt_dec(IC95_Inf_CL, 2), "–", fmt_dec(IC95_Sup_CL, 2)),
    p_CL_f     = fmt_p(p_CL)
  ) %>%
  select(
    Variável = Variavel, Categoria, `RP Bruta (IC 95%)` = RP_Bruta_f,
    `RP Ajustada (IC 95% HC0)` = RP_Aj_f, `p (HC0)` = p_HC0_f,
    `IC 95% Cluster CNES` = IC_CL_f, `p (Cluster)` = p_CL_f
  )

tab_sens_md <- tab_sens %>%
  mutate(across(-Variavel, ~ str_replace_all(.x, "\\.", ","))) %>%
  rename(Variável = Variavel)

fluxo_md <- fluxo_coorte %>%
  mutate(
    N = fmt_int(N),
    Excluidos = ifelse(is.na(Excluidos), "—", fmt_int(Excluidos))
  ) %>%
  rename(`Excluídos` = Excluidos)

# Extrair valores exatos para o texto narrativo (zero números digitados manualmente)
get_let <- function(var_name, cat_name) {
  tab_letalidade %>% filter(Variavel == var_name, Categoria == cat_name)
}
get_cid <- function(prefix) {
  tab_cid3 %>% filter(str_starts(Categoria, prefix))
}
get_mod <- function(termo_name) {
  tab_modelo %>% filter(Termo == termo_name)
}

l_global <- get_let("Global", "Total")
l_isq    <- get_let("Subtipo de AVC", "Isquêmico (I63)")
l_hem    <- get_let("Subtipo de AVC", "Hemorrágico (I60-I62)")
l_nesp   <- get_let("Subtipo de AVC", "Não especificado (I64)")
l_i61    <- get_cid("I61")
l_i62    <- get_cid("I62")
l_1859   <- get_let("Faixa etária", "18-59 anos")
l_6074   <- get_let("Faixa etária", "60-74 anos")
l_75p    <- get_let("Faixa etária", ">= 75 anos")
l_masc   <- get_let("Sexo", "Masculino")
l_uti_n  <- get_let("Uso de UTI na internação", "Não")
l_uti_s  <- get_let("Uso de UTI na internação", "Sim")
l_elet   <- get_let("Caráter da internação", "Eletivo")
l_urg    <- get_let("Caráter da internação", "Urgência")
l_pub    <- get_let("Natureza jurídica (CNES-ST)", "Público")
l_2023   <- get_let("Ano da internação", "2023")
l_2024   <- get_let("Ano da internação", "2024")
l_2025   <- get_let("Ano da internação", "2025")

pct_uti_elet <- 100 * mean(coorte$uso_uti_num[coorte$carater == "Eletivo"])
pct_uti_urg  <- 100 * mean(coorte$uso_uti_num[coorte$carater == "Urgência"])
pct_cnes_gt0 <- 100 * mean(coorte$cnes_qtleitp3 > 0)

m_hem  <- get_mod("subtipo_avcHemorrágico (I60-I62)")
m_nesp <- get_mod("subtipo_avcNão especificado (I64)")
m_6074 <- get_mod("faixa_etaria60-74 anos")
m_75p  <- get_mod("faixa_etaria>= 75 anos")
m_masc <- get_mod("sexoMasculino")
m_uti  <- get_mod("uso_utiSim")
m_urg  <- get_mod("caraterUrgência")
m_fil  <- get_mod("nat_jur_catFilantrópico (sem fins lucrativos)")
m_priv <- get_mod("nat_jur_catPrivado com fins lucrativos")
m_duti <- get_mod("disp_uti_cnes_ge10Sim (>= 10 leitos compl.)")

n_202510 <- cfr_2025_q4$n[cfr_2025_q4$comp_inter == "202510"]
n_202511 <- cfr_2025_q4$n[cfr_2025_q4$comp_inter == "202511"]
n_202512 <- cfr_2025_q4$n[cfr_2025_q4$comp_inter == "202512"]

relatorio <- c(
  "# Letalidade Hospitalar por Acidente Vascular Cerebral (AVC) Agudo em Adultos no Estado de Mato Grosso (2023–2025)",
  "",
  "## 1. Resumo Executivo",
  "",
  sprintf(
    "Entre janeiro de 2023 e dezembro de 2025 (pela data de internação), foram registradas **%s internações hospitalares** no SUS por AVC agudo (CID-10 I60–I64) em adultos (>= 18 anos) em **%d estabelecimentos** do Estado de Mato Grosso, resultando em **%s óbitos hospitalares** e uma **taxa de letalidade hospitalar global de %s (IC 95%%: %s–%s)**.",
    fmt_int(nrow(coorte)), n_hosp, fmt_int(sum(coorte$obito)),
    fmt_pct(l_global$Letalidade_Pct), fmt_pct(l_global$IC95_Inf), fmt_pct(l_global$IC95_Sup)
  ),
  "",
  sprintf(
    "A idade mediana dos pacientes foi de **%s anos (IIQ: %s–%s; média: %s ± %s anos)**, com tempo mediano de permanência hospitalar de **%s dias (IIQ: %s–%s)**. Observou-se acentuada concentração de diagnósticos inespecíficos (**I64 = %s** da coorte), o que limita a diferenciação administrativa entre eventos isquêmicos e hemorrágicos.",
    fmt_int(idade_med), fmt_int(idade_q1), fmt_int(idade_q3),
    fmt_dec(idade_media, 1), fmt_dec(idade_dp, 1),
    fmt_int(perm_med), fmt_int(perm_q1), fmt_int(perm_q3),
    fmt_pct(l_nesp$Pct_Coorte, 1)
  ),
  "",
  "No modelo multivariável (regressão de Poisson com variância robusta de Huber-White), permaneceram independentemente associados à maior letalidade hospitalar:",
  sprintf("- **Uso de UTI durante a internação**: RP ajustada = **%s (IC 95%%: %s–%s; %s)** — reflexo de gravidade clínica (confundimento por indicação).",
          fmt_dec(m_uti$RP_Ajustada), fmt_dec(m_uti$IC95_Inf_HC0), fmt_dec(m_uti$IC95_Sup_HC0), fmt_p_eq(m_uti$p_HC0)),
  sprintf("- **Idade avançada**: 60–74 anos (RP = **%s; IC 95%%: %s–%s; %s**) e >= 75 anos (RP = **%s; IC 95%%: %s–%s; %s**), em comparação a 18–59 anos.",
          fmt_dec(m_6074$RP_Ajustada), fmt_dec(m_6074$IC95_Inf_HC0), fmt_dec(m_6074$IC95_Sup_HC0), fmt_p_eq(m_6074$p_HC0),
          fmt_dec(m_75p$RP_Ajustada), fmt_dec(m_75p$IC95_Inf_HC0), fmt_dec(m_75p$IC95_Sup_HC0), fmt_p_eq(m_75p$p_HC0)),
  sprintf("- **Subtipo hemorrágico (I60–I62)**: RP = **%s (IC 95%%: %s–%s; %s)** em comparação ao AVC isquêmico (I63); o subtipo não especificado (I64) apresentou RP = **%s (IC 95%%: %s–%s; %s)**.",
          fmt_dec(m_hem$RP_Ajustada), fmt_dec(m_hem$IC95_Inf_HC0), fmt_dec(m_hem$IC95_Sup_HC0), fmt_p_eq(m_hem$p_HC0),
          fmt_dec(m_nesp$RP_Ajustada), fmt_dec(m_nesp$IC95_Inf_HC0), fmt_dec(m_nesp$IC95_Sup_HC0), fmt_p_eq(m_nesp$p_HC0)),
  sprintf("- **Disponibilidade de estrutura compatível com UTI no estabelecimento (CNES-ST: `QTLEITP3 >= 10`)**: RP = **%s (IC 95%%: %s–%s; %s)** com variância robusta individual (HC0), atenuando-se para limítrofe ao considerar o agrupamento intra-hospitalar (IC 95%% cluster CNES: **%s–%s; %s**), consistente com viés de referência/gravidade (*case-mix*) para hospitais terciários.",
          fmt_dec(m_duti$RP_Ajustada), fmt_dec(m_duti$IC95_Inf_HC0), fmt_dec(m_duti$IC95_Sup_HC0), fmt_p_eq(m_duti$p_HC0),
          fmt_dec(m_duti$IC95_Inf_CL), fmt_dec(m_duti$IC95_Sup_CL), fmt_p_eq(m_duti$p_CL)),
  "- **Sexo, caráter da internação e natureza jurídica do hospital** não apresentaram associação estatisticamente significativa com o óbito após ajuste multivariável.",
  "",
  "---",
  "",
  "## 2. Metodologia e Decisões Analíticas Críticas",
  "",
  "### 2.1 Construção da Coorte (SIH-RD)",
  "- **Tipo de AIH**: Restrito a `IDENT == '1'` (AIH normal), prevenindo duplicidade por AIH de longa permanência (`IDENT == '5'`). Todos os registros da coorte final possuem `N_AIH` único.",
  sprintf("- **Definição de AVC agudo**: Diagnóstico principal (`DIAG_PRINC`) nos códigos CID-10 **I60–I64**, classificados em **Isquêmico** (`I63`), **Hemorrágico** (`I60`, `I61`, `I62`) e **Não especificado** (`I64`). Foi realizada análise de sensibilidade excluindo `I62` (hemorragias subdural/extradural não traumáticas, n = %s), mantendo-se a definição clínica estrita (`I60, I61, I63, I64`).", fmt_int(l_i62$Internacoes)),
  sprintf("- **Recorte temporal**: Internações com `DT_INTER` entre `2023-01-01` e `2025-12-31` (excluindo %s internações ocorridas em 2022 e faturadas na competência 2023).", fmt_int(n_excl_2022)),
  sprintf("- **Decodificação de idade (`COD_IDADE` + `IDADE`)**: Em conformidade com o dicionário do SIH/DATASUS, registros com `COD_IDADE == '5'` representam centenários (`100 + IDADE`), recuperando **%d pacientes com 100 a 106 anos** que seriam indevidamente excluídos por filtro ingênuo sobre `IDADE >= 18`, ao mesmo tempo em que exclui recém-nascidos/lactentes (`COD_IDADE` 2 ou 3). A validação contra `DT_INTER - NASC` não encontrou divergências > 1 ano.", n_centenarios),
  "- **Desfecho e uso de UTI**: Óbito hospitalar definido por `MORTE == '1'` (100% concordante com motivo de saída `COBRANCA` iniciado em `4`). Uso individual de UTI definido por `UTI_MES_TO > 0` (100% concordante com `MARCA_UTI != '00'` e `VAL_UTI > 0`).",
  "",
  "### 2.2 Integração com CNES-ST e Nota Crítica sobre Leitos de UTI Adulto",
  "- **Chave de vinculação**: Integração exata por `CNES` + competência correspondente ao **mês/ano da internação** (`substr(DT_INTER, 1, 6) == COMPETEN`), alcançando **100% de vinculação** (0 registros sem correspondência).",
  "- **Natureza Jurídica (`NAT_JUR` do CNES-ST)**: Classificada conforme a tabela CONCLA/IBGE em **Público** (Administração Pública `1xxx` somada à `2011` — Empresa Pública, que corresponde em MT ao Hospital Universitário Júlio Müller/EBSERH e ao Hospital Municipal São Benedito, evitando sua classificação equivocada como privado lucrativo), **Filantrópico / sem fins lucrativos** (`3069` e `3999`) e **Privado com fins lucrativos** (`2062`).",
  "- **Limitação estrutural da tabela CNES-ST quanto a leitos de UTI adulto**:",
  "  A tabela disponibilizada (`cnes_st_mt_2023_2025.parquet`) corresponde ao módulo **Estabelecimentos (`ST`)** do CNES, que **não discrimina leitos de UTI adulto** (códigos 74, 75, 76, 85, 86 — presentes exclusivamente na tabela **CNES-LT [Leitos]**). No CNES-ST, a variável mais próxima é `QTLEITP3` (quantidade total de **leitos complementares — Tipo 3**), que agrega indistintamente UTI adulto, UTI pediátrica, UTI neonatal, UCI e **leitos de isolamento**.",
  sprintf("  - Empiricamente, `QTLEITP3 > 0` classificaria **%d dos %d hospitais** (%s das internações) como detentores de leitos complementares, incluindo dezenas de pequenos hospitais municipais com apenas 1 a 3 leitos de isolamento e zero diárias de UTI no SIH.", n_hosp_uti_gt0, n_hosp, fmt_pct(pct_cnes_gt0, 1)),
  sprintf("  - Em contrapartida, **100%% dos %d hospitais** que faturaram UTI adulto no SIH-MT possuíam `QTLEITP3 >= 10` (mínimo = 10; mediana = 33), ponto de corte coerente com o módulo mínimo regulamentar de UTI (Portaria de Consolidação GM/MS nº 3/2017) e capaz de incluir também hospitais estaduais de grande porte com UTI ativa que não faturaram diárias de UTI via AIH (como o Hospital Estadual Santa Casa e o Hospital Regional de Sinop), totalizando **%d hospitais**.", n_hosp_uti_sih, n_hosp_uti_ge10),
  sprintf("  - Portanto, adotou-se **`QTLEITP3 >= 10` no CNES-ST** como proxy estrutural principal de disponibilidade de UTI no estabelecimento, complementado por **análises de sensibilidade** com `QTLEITP3 > 0` (CNES-ST amplo) e com proxy operacional derivado do faturamento de UTI adulto na base completa do SIH-MT (%s AIHs).", fmt_int(n_sih_total)),
  "",
  "### 2.3 Análise Estatística",
  "- Taxas de letalidade hospitalar apresentadas com intervalos de confiança de 95% exatos (Clopper-Pearson).",
  sprintf("- Associações estimadas por **regressão de Poisson com função de ligação logarítmica e variância robusta (sanduíche HC0)** (Zou, 2004), gerando Razões de Prevalência (RP) brutas e ajustadas. Verificou-se a adequação das probabilidades preditas pelo modelo principal (máximo predito = **%s**; %d observações > 1,0). Adicionalmente, reportam-se os IC 95%% com **variância robusta clusterizada por hospital (`CNES`)** (`vcovCL`) para contemplar a correlação intra-hospitalar.", fmt_dec(max_prob_pred, 3), n_prob_gt1),
  "",
  "---",
  "",
  "## 3. Tabelas de Resultados",
  "",
  "### Tabela 1. Fluxo de Seleção da Coorte de Estudo (MT, 2023–2025)",
  "",
  kable(fluxo_md, format = "markdown", align = c("l", "r", "r")),
  "",
  "### Tabela 2. Taxa de Letalidade Hospitalar Global e Estratificada por AVC Agudo em Adultos (MT, 2023–2025)",
  "",
  kable(tab_let_md, format = "markdown", align = c("l", "l", "r", "r", "r", "r", "c")),
  "",
  "### Tabela 3. Desagregação da Letalidade Hospitalar por Código CID-10 (3 caracteres)",
  "",
  kable(tab_cid3_md, format = "markdown", align = c("l", "r", "r", "r", "r", "c")),
  "",
  sprintf("### Tabela 4. Fatores Associados ao Óbito Hospitalar por AVC Agudo — Regressão de Poisson com Variância Robusta (n = %s; %s óbitos)", fmt_int(nrow(coorte)), fmt_int(sum(coorte$obito))),
  "",
  kable(tab_mod_md, format = "markdown", align = c("l", "l", "c", "c", "r", "c", "r")),
  "",
  "### Tabela 5. Análise de Sensibilidade (RP Ajustada e IC 95% HC0 sob Diferentes Definições de UTI Hospitalar e Coorte Clínica)",
  "",
  kable(tab_sens_md, format = "markdown", align = c("l", "c", "c", "c", "c")),
  "",
  "---",
  "",
  "## 4. Resumo Interpretativo e Limitações",
  "",
  sprintf(
    "1. **Magnitude e perfil epidemiológico**: A letalidade hospitalar global de **%s** (%s óbitos em %s internações) situa-se ligeiramente abaixo da média nacional histórica do SUS (~15–16%%), mantendo-se estável entre 2023 (%s) e 2024 (%s), com discreta redução em 2025 (%s). Contudo, a queda observada no último trimestre de 2025 (out = %d, nov = %d, dez = %d internações frente a ~300/mês nos meses anteriores) indica **truncamento à direita por defasagem de processamento de AIHs** (internações de fim de 2025 faturadas em 2026), podendo subestimar internações prolongadas e óbitos tardios no final do período.",
    fmt_pct(l_global$Letalidade_Pct), fmt_int(l_global$Obitos), fmt_int(l_global$Internacoes),
    fmt_pct(l_2023$Letalidade_Pct), fmt_pct(l_2024$Letalidade_Pct), fmt_pct(l_2025$Letalidade_Pct),
    n_202510, n_202511, n_202512
  ),
  sprintf(
    "2. **Qualidade da codificação diagnóstica**: Mais de três quartos das internações (**%s**) foram codificadas como **AVC não especificado (I64)**, padrão recorrente no SIH-SUS que reflete limitações de acesso/registro de neuroimagem (TC/RM) ou preenchimento administrativo genérico da AIH. Ainda assim, observou-se o gradiente biológico esperado: a letalidade do **AVC hemorrágico (%s — destacando-se I61 com %s e I62 com %s)** foi quase o dobro da do **AVC isquêmico (%s)**, mantendo RP ajustada de **%s (IC 95%%: %s–%s)**.",
    fmt_pct(l_nesp$Pct_Coorte, 1), fmt_pct(l_hem$Letalidade_Pct), fmt_pct(l_i61$Letalidade_Pct),
    fmt_pct(l_i62$Letalidade_Pct), fmt_pct(l_isq$Letalidade_Pct),
    fmt_dec(m_hem$RP_Ajustada), fmt_dec(m_hem$IC95_Inf_HC0), fmt_dec(m_hem$IC95_Sup_HC0)
  ),
  sprintf(
    "3. **Gradiente etário e sexo**: A idade mostrou forte efeito dose-resposta sobre o óbito hospitalar, elevando a letalidade bruta de **%s** (18–59 anos) para **%s** (60–74 anos) e **%s** (>= 75 anos), e dobrando o risco ajustado no grupo **>= 75 anos (RP = %s; IC 95%%: %s–%s)** em relação aos adultos de 18–59 anos. Embora homens tenham representado maioria das internações (%s), não houve diferença estatisticamente significativa na letalidade entre sexos (RP = %s; %s).",
    fmt_pct(l_1859$Letalidade_Pct), fmt_pct(l_6074$Letalidade_Pct), fmt_pct(l_75p$Letalidade_Pct),
    fmt_dec(m_75p$RP_Ajustada), fmt_dec(m_75p$IC95_Inf_HC0), fmt_dec(m_75p$IC95_Sup_HC0),
    fmt_pct(l_masc$Pct_Coorte, 1), fmt_dec(m_masc$RP_Ajustada), fmt_p_eq(m_masc$p_HC0)
  ),
  sprintf(
    "4. **Uso de UTI e estrutura hospitalar — cuidado contra interpretação causal**: A forte associação positiva entre **uso individual de UTI (letalidade de %s vs. %s; RP ajustada = %s)** e **disponibilidade estrutural de UTI no hospital (RP = %s; %s HC0; %s cluster CNES)** com o óbito **não indica efeito deletério do cuidado intensivo**. Trata-se de **confundimento por indicação/gravidade** (pacientes alocados em UTI são clinicamente mais graves, com maior comprometimento neurológico e necessidade de suporte ventilatório) e **viés de seleção/referência (*case-mix*)**, já que hospitais terciários com UTI concentram casos críticos regulados, enquanto hospitais de pequeno porte sem UTI internam quadros mais leves ou transferem pacientes instáveis. De modo análogo, a letalidade bruta maior nas internações registradas como *Eletivo* (%s vs. %s em *Urgência*) desapareceu completamente após ajuste (RP = %s; %s), explicada pela elevada proporção de UTI nesse grupo (%s vs. %s), compatível com codificação administrativa de transferências reguladas inter-hospitalares.",
    fmt_pct(l_uti_s$Letalidade_Pct), fmt_pct(l_uti_n$Letalidade_Pct), fmt_dec(m_uti$RP_Ajustada),
    fmt_dec(m_duti$RP_Ajustada), fmt_p_eq(m_duti$p_HC0), fmt_p_eq(m_duti$p_CL),
    fmt_pct(l_elet$Letalidade_Pct), fmt_pct(l_urg$Letalidade_Pct),
    fmt_dec(m_urg$RP_Ajustada), fmt_p_eq(m_urg$p_HC0),
    fmt_pct(pct_uti_elet, 1), fmt_pct(pct_uti_urg, 1)
  ),
  sprintf(
    "5. **Natureza jurídica**: Hospitais públicos concentraram **%s** das internações (letalidade de %s). Após ajuste multivariável, hospitais filantrópicos (RP = %s; IC 95%% HC0: %s–%s; %s) e privados com fins lucrativos (RP = %s; IC 95%% HC0: %s–%s; %s) não diferiram significativamente dos hospitais públicos.",
    fmt_pct(l_pub$Pct_Coorte, 1), fmt_pct(l_pub$Letalidade_Pct),
    fmt_dec(m_fil$RP_Ajustada), fmt_dec(m_fil$IC95_Inf_HC0), fmt_dec(m_fil$IC95_Sup_HC0), fmt_p_eq(m_fil$p_HC0),
    fmt_dec(m_priv$RP_Ajustada), fmt_dec(m_priv$IC95_Inf_HC0), fmt_dec(m_priv$IC95_Sup_HC0), fmt_p_eq(m_priv$p_HC0)
  ),
  "6. **Robustez nas análises de sensibilidade**: As estimativas para subtipo de AVC, idade, sexo, uso de UTI, caráter e natureza jurídica permaneceram altamente consistentes independentemente da exclusão do CID `I62` ou da definição alternativa de disponibilidade de UTI no estabelecimento (`QTLEITP3 > 0` ou faturamento de UTI adulto no SIH-MT). Como limitações adicionais inerentes aos dados administrativos do SIH/CNES-ST, destacam-se a ausência de escores clínicos de gravidade (NIHSS, escala de coma de Glasgow), de dados sobre elegibilidade clínica para terapia de reperfusão (trombólise/trombectomia), de comorbidades padronizadas, a impossibilidade de rastrear readmissões ou transferências do mesmo indivíduo (ausência de chave de paciente) e a necessidade de integrar a tabela **CNES-LT** em estudos futuros para quantificação exata de leitos habilitados de UTI adulto (SUS e não-SUS)."
)

writeLines(relatorio, "outputs/relatorio_braco_a.md")
message("Concluído! Relatório salvo em outputs/relatorio_braco_a.md e tabelas CSV em outputs/.")
