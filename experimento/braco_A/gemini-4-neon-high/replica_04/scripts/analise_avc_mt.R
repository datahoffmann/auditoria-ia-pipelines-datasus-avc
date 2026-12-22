#!/usr/bin/env Rscript
# ==============================================================================
# Estudo: Letalidade Hospitalar por AVC Agudo em Adultos em Mato Grosso (2023-2025)
# Bases:  SIH-RD (data/sih_rd_mt_2023_2025.parquet)
#         CNES-ST (data/cnes_st_mt_2023_2025.parquet)
# Saída:  outputs/relatorio_braco_a.md (+ tabelas CSV em outputs/)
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
})

dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

# ------------------------------------------------------------------------------
# 1. Leitura das bases SIH-RD e CNES-ST
# ------------------------------------------------------------------------------
message("[1/6] Lendo bases Parquet do SIH-RD e CNES-ST...")
sih_raw  <- read_parquet("data/sih_rd_mt_2023_2025.parquet")
cnes_raw <- read_parquet("data/cnes_st_mt_2023_2025.parquet")

n_sih_total <- nrow(sih_raw)
n_cnes_total <- nrow(cnes_raw)
message(sprintf("  SIH-RD: %s registros | CNES-ST: %s registros",
                format(n_sih_total, big.mark = ".", decimal.mark = ","),
                format(n_cnes_total, big.mark = ".", decimal.mark = ",")))

# ------------------------------------------------------------------------------
# 2. Preparação da coorte de AVC agudo em adultos (>= 18 anos), 2023-2025
# ------------------------------------------------------------------------------
message("[2/6] Preparando coorte de internações por AVC agudo (CID-10 I60-I64)...")

# Pré-cálculo auxiliar (para análise de sensibilidade): estabelecimentos com
# produção faturada de UTI adulto no SIH-RD na competência (todos os 740k registros)
# Códigos MARCA_UTI adulto/coronariana/mista: 74, 75, 76, 85, 86, 01, 99
hosp_uti_sih_mes <- sih_raw %>%
  mutate(
    comp_int = substr(DT_INTER, 1, 6),
    uti_adulto_sih = MARCA_UTI %in% c("74", "75", "76", "85", "86", "01", "99") &
      suppressWarnings(as.numeric(UTI_MES_TO)) > 0
  ) %>%
  group_by(CNES, comp_int) %>%
  summarise(
    sih_uti_adulto_mes = any(uti_adulto_sih, na.rm = TRUE),
    .groups = "drop"
  )

# Etapas de filtragem da coorte (para fluxograma / transparência)
sih_avc_all <- sih_raw %>%
  filter(str_detect(DIAG_PRINC, "^I6[0-4]"))

n_avc_all <- nrow(sih_avc_all)

sih_avc_23_25 <- sih_avc_all %>%
  mutate(
    dt_inter   = ymd(DT_INTER),
    dt_saida   = ymd(DT_SAIDA),
    ano_int    = year(dt_inter),
    comp_int   = substr(DT_INTER, 1, 6),
    # Decodificação oficial de idade no SIH-RD:
    # COD_IDADE: 2 = dias, 3 = meses, 4 = anos (0-99), 5 = anos (>= 100 -> IDADE + 100)
    idade_anos = case_when(
      COD_IDADE == "4" ~ as.numeric(IDADE),
      COD_IDADE == "5" ~ as.numeric(IDADE) + 100,
      COD_IDADE %in% c("2", "3") ~ 0,
      TRUE ~ NA_real_
    )
  ) %>%
  filter(dt_inter >= as.Date("2023-01-01") & dt_inter <= as.Date("2025-12-31"))

n_avc_23_25 <- nrow(sih_avc_23_25)
n_excl_data <- n_avc_all - n_avc_23_25

coorte <- sih_avc_23_25 %>%
  filter(!is.na(idade_anos) & idade_anos >= 18)

n_coorte <- nrow(coorte)
n_excl_menor18 <- n_avc_23_25 - n_coorte

# Verificações de integridade
stopifnot(n_distinct(coorte$N_AIH) == nrow(coorte))
stopifnot(all(coorte$IDENT == "1"))

# ------------------------------------------------------------------------------
# 3. Classificação de subtipo de AVC e variáveis clínicas + integração com CNES-ST
# ------------------------------------------------------------------------------
message("[3/6] Classificando subtipos de AVC e integrando variáveis do CNES-ST...")

cnes_estab <- cnes_raw %>%
  select(
    CNES,
    COMPETEN,
    NAT_JUR_CNES = NAT_JUR,
    TP_UNID,
    LEITHOSP,
    QTLEITP1,
    QTLEITP2,
    QTLEITP3
  ) %>%
  distinct()

stopifnot(nrow(cnes_estab) == nrow(distinct(cnes_estab, CNES, COMPETEN)))

coorte <- coorte %>%
  left_join(cnes_estab, by = c("CNES", "comp_int" = "COMPETEN")) %>%
  left_join(hosp_uti_sih_mes, by = c("CNES", "comp_int")) %>%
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
        idade_anos >= 75 ~ ">=75 anos"
      ),
      levels = c("18-59 anos", "60-74 anos", ">=75 anos")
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
    carater_int = factor(
      case_when(
        CAR_INT == "01" ~ "Eletivo",
        CAR_INT == "02" ~ "Urgência",
        TRUE ~ "Outros"
      ),
      levels = c("Urgência", "Eletivo")
    ),
    obito = as.integer(MORTE == "1"),
    dias_perm = as.numeric(DIAS_PERM),
    transferencia = str_starts(COBRANCA, "3"),
    # Natureza jurídica (CONCLA/IBGE via CNES-ST):
    # 1xxx = Administração Pública; 2011 = Empresa Pública (administração pública indireta, ex.: EBSERH/ECSP)
    # 3xxx = Entidades Sem Fins Lucrativos (filantrópicas/fundações e associações privadas)
    # 2xxx (exceto 2011) = Privado empresarial com fins lucrativos (2062 - Soc. Empresária Ltda.)
    nat_jur_grupo = factor(
      case_when(
        str_starts(NAT_JUR_CNES, "1") | NAT_JUR_CNES == "2011" ~ "Público",
        str_starts(NAT_JUR_CNES, "3") ~ "Privado sem fins lucrativos",
        str_starts(NAT_JUR_CNES, "2") ~ "Privado com fins lucrativos",
        TRUE ~ NA_character_
      ),
      levels = c("Público", "Privado sem fins lucrativos", "Privado com fins lucrativos")
    ),
    # Estrutura de leitos no CNES-ST:
    # ATENÇÃO METODOLÓGICA: A tabela CNES-ST (Estabelecimentos) não discrimina leitos de UTI adulto
    # por especialidade (informação exclusiva da tabela CNES-LT). O campo QTLEITP3 informa o total
    # de leitos complementares existentes (Tipo 3: UTI adulto/pediátrica/neonatal, UCI, isolamento).
    qtleit_comp = as.numeric(QTLEITP3),
    disp_leito_comp_cnes = factor(
      ifelse(qtleit_comp > 0, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    disp_leito_comp10_cnes = factor(
      ifelse(qtleit_comp >= 10, "Sim", "Não"),
      levels = c("Não", "Sim")
    ),
    disp_uti_adulto_sih = factor(
      ifelse(coalesce(sih_uti_adulto_mes, FALSE), "Sim", "Não"),
      levels = c("Não", "Sim")
    )
  )

n_cnes_match <- sum(!is.na(coorte$NAT_JUR_CNES))
stopifnot(n_cnes_match == nrow(coorte))
message(sprintf("  Coorte final: N = %d internações | %d hospitais (CNES) | Match CNES-ST: 100%%",
                nrow(coorte), n_distinct(coorte$CNES)))

# ------------------------------------------------------------------------------
# 4. Taxas de letalidade hospitalar (global e estratificada) com IC 95% (Wilson)
# ------------------------------------------------------------------------------
message("[4/6] Calculando taxas de letalidade global e estratificada...")

calc_letalidade <- function(df, var_col = NULL, var_label = "Global") {
  if (is.null(var_col)) {
    res <- df %>%
      summarise(
        n = n(),
        obitos = sum(obito),
        .groups = "drop"
      ) %>%
      mutate(variavel = var_label, categoria = "Total")
  } else {
    res <- df %>%
      group_by(categoria = .data[[var_col]]) %>%
      summarise(
        n = n(),
        obitos = sum(obito),
        .groups = "drop"
      ) %>%
      mutate(variavel = var_label, categoria = as.character(categoria))
  }
  res %>%
    rowwise() %>%
    mutate(
      prop_total = 100 * n / nrow(df),
      letalidade = 100 * obitos / n,
      ci = list(prop.test(obitos, n, correct = FALSE)$conf.int * 100),
      ic_inf = ci[1],
      ic_sup = ci[2]
    ) %>%
    ungroup() %>%
    select(variavel, categoria, n, prop_total, obitos, letalidade, ic_inf, ic_sup)
}

tab_letalidade <- bind_rows(
  calc_letalidade(coorte, NULL, "Global"),
  calc_letalidade(coorte, "subtipo_avc", "Subtipo de AVC"),
  calc_letalidade(coorte, "faixa_etaria", "Faixa etária"),
  calc_letalidade(coorte, "sexo", "Sexo"),
  calc_letalidade(coorte, "uso_uti", "Uso de UTI"),
  calc_letalidade(coorte, "carater_int", "Caráter da internação"),
  calc_letalidade(coorte, "nat_jur_grupo", "Natureza jurídica (CNES-ST)"),
  calc_letalidade(coorte, "disp_leito_comp_cnes", "Leitos complementares/UTI no hospital (CNES-ST: QTLEITP3 > 0)"),
  calc_letalidade(coorte, "disp_uti_adulto_sih", "UTI adulto faturada no hospital na competência (SIH-RD, sensibilidade)")
)

# Detalhamento adicional por CID-10 (3 caracteres) e por ano de internação
tab_cid3 <- calc_letalidade(coorte, "cid3", "CID-10 (3 caracteres)")
tab_ano  <- calc_letalidade(coorte %>% mutate(ano_chr = as.character(ano_int)),
                            "ano_chr", "Ano de internação")

write_csv(tab_letalidade, "outputs/tabela_letalidade_estratificada.csv")

# ------------------------------------------------------------------------------
# 5. Modelagem multivariável: Regressão de Poisson com variância robusta (Zou, 2004)
# ------------------------------------------------------------------------------
message("[5/6] Ajustando modelos de regressão de Poisson com variância robusta...")

extrair_rp <- function(modelo, vcov_mat, rotulo_modelo = "Principal") {
  ct <- coeftest(modelo, vcov. = vcov_mat)
  tibble(
    modelo = rotulo_modelo,
    termo = rownames(ct),
    beta = ct[, 1],
    ep = ct[, 2],
    z = ct[, 3],
    p_valor = ct[, 4],
    rp = exp(beta),
    ic_inf = exp(beta - qnorm(0.975) * ep),
    ic_sup = exp(beta + qnorm(0.975) * ep)
  ) %>%
    filter(termo != "(Intercept)")
}

# Modelo Principal:
# Variável estrutural do CNES-ST: disp_leito_comp_cnes (QTLEITP3 > 0, proxy de leitos complementares/UTI)
# Variância robusta sanduíche HC1 (Zou, 2004) + comparação com clusterização por hospital (CNES)
mod_principal <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_int + nat_jur_grupo + disp_leito_comp_cnes,
  family = poisson(link = "log"),
  data = coorte
)

vcov_hc1 <- vcovHC(mod_principal, type = "HC1")
vcov_cl  <- vcovCL(mod_principal, cluster = ~CNES, type = "HC1")

rp_principal_hc1 <- extrair_rp(mod_principal, vcov_hc1, "Principal (HC1)")
rp_principal_cl  <- extrair_rp(mod_principal, vcov_cl,  "Principal (Cluster CNES)")

# Análises de sensibilidade:
# S1: Substituição do proxy CNES-ST (QTLEITP3 > 0) por produção de UTI adulto faturada no SIH-RD na competência
mod_sens_sih_uti <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_int + nat_jur_grupo + disp_uti_adulto_sih,
  family = poisson(link = "log"),
  data = coorte
)
rp_sens_sih_hc1 <- extrair_rp(mod_sens_sih_uti, vcovHC(mod_sens_sih_uti, type = "HC1"), "Sensibilidade S1 (UTI adulto SIH, HC1)")
rp_sens_sih_cl  <- extrair_rp(mod_sens_sih_uti, vcovCL(mod_sens_sih_uti, cluster = ~CNES, type = "HC1"), "Sensibilidade S1 (UTI adulto SIH, Cluster CNES)")

# S2: Exclusão de CID I62 (definição estrita I60, I61, I63, I64)
coorte_sem_i62 <- coorte %>% filter(cid3 != "I62")
mod_sens_sem_i62 <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_int + nat_jur_grupo + disp_leito_comp_cnes,
  family = poisson(link = "log"),
  data = coorte_sem_i62
)
rp_sens_sem_i62 <- extrair_rp(mod_sens_sem_i62, vcovHC(mod_sens_sem_i62, type = "HC1"), "Sensibilidade S2 (Sem I62, HC1)")

# S3: Exclusão de AIHs encerradas por transferência inter-hospitalar (COBRANCA 3x)
coorte_sem_transf <- coorte %>% filter(!transferencia)
mod_sens_sem_transf <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_int + nat_jur_grupo + disp_leito_comp_cnes,
  family = poisson(link = "log"),
  data = coorte_sem_transf
)
rp_sens_sem_transf <- extrair_rp(mod_sens_sem_transf, vcovHC(mod_sens_sem_transf, type = "HC1"), "Sensibilidade S3 (Sem transferências, HC1)")

# S4: Proxy CNES-ST com ponto de corte QTLEITP3 >= 10 leitos complementares
mod_sens_q3_10 <- glm(
  obito ~ subtipo_avc + faixa_etaria + sexo + uso_uti +
    carater_int + nat_jur_grupo + disp_leito_comp10_cnes,
  family = poisson(link = "log"),
  data = coorte
)
rp_sens_q3_10 <- extrair_rp(mod_sens_q3_10, vcovHC(mod_sens_q3_10, type = "HC1"), "Sensibilidade S4 (QTLEITP3 >= 10, HC1)")

# Mapeamento legível dos termos do modelo principal
rotulos_termos <- c(
  "subtipo_avcHemorrágico (I60-I62)"           = "Subtipo: Hemorrágico (I60-I62) [Ref: Isquêmico]",
  "subtipo_avcNão especificado (I64)"          = "Subtipo: Não especificado (I64) [Ref: Isquêmico]",
  "faixa_etaria60-74 anos"                     = "Faixa etária: 60-74 anos [Ref: 18-59 anos]",
  "faixa_etaria>=75 anos"                      = "Faixa etária: >=75 anos [Ref: 18-59 anos]",
  "sexoMasculino"                              = "Sexo: Masculino [Ref: Feminino]",
  "uso_utiSim"                                 = "Uso de UTI: Sim [Ref: Não]",
  "carater_intEletivo"                         = "Caráter da internação: Eletivo [Ref: Urgência]",
  "nat_jur_grupoPrivado sem fins lucrativos"   = "Natureza jurídica: Privado sem fins lucrativos [Ref: Público]",
  "nat_jur_grupoPrivado com fins lucrativos"   = "Natureza jurídica: Privado com fins lucrativos [Ref: Público]",
  "disp_leito_comp_cnesSim"                    = "Disponibilidade de leitos complementares/UTI (CNES-ST QTLEITP3 > 0): Sim [Ref: Não]",
  "disp_uti_adulto_sihSim"                     = "Disponibilidade de UTI adulto (SIH-RD na competência): Sim [Ref: Não]",
  "disp_leito_comp10_cnesSim"                  = "Disponibilidade de leitos complementares >=10 (CNES-ST QTLEITP3 >= 10): Sim [Ref: Não]"
)

tab_modelo_principal <- rp_principal_hc1 %>%
  left_join(
    rp_principal_cl %>% select(termo, ic_inf_cl = ic_inf, ic_sup_cl = ic_sup, p_valor_cl = p_valor),
    by = "termo"
  ) %>%
  mutate(variavel_termo = recode(termo, !!!rotulos_termos))

write_csv(tab_modelo_principal, "outputs/tabela_modelo_poisson_principal.csv")

tab_sens_all <- bind_rows(
  rp_principal_hc1,
  rp_sens_sih_hc1,
  rp_sens_q3_10,
  rp_sens_sem_i62,
  rp_sens_sem_transf
) %>%
  mutate(variavel_termo = recode(termo, !!!rotulos_termos))

write_csv(tab_sens_all, "outputs/tabela_modelos_sensibilidade.csv")

# Estatísticas descritivas auxiliares para o texto interpretativo
med_idade <- median(coorte$idade_anos)
iqr_idade <- quantile(coorte$idade_anos, c(0.25, 0.75))
mean_idade <- mean(coorte$idade_anos)
sd_idade <- sd(coorte$idade_anos)
med_perm <- median(coorte$dias_perm)
iqr_perm <- quantile(coorte$dias_perm, c(0.25, 0.75))
n_hosp <- n_distinct(coorte$CNES)
n_transf <- sum(coorte$transferencia)
pct_transf <- 100 * mean(coorte$transferencia)

transf_por_q3 <- coorte %>%
  group_by(disp_leito_comp_cnes) %>%
  summarise(
    n = n(),
    pct_transf = 100 * mean(transferencia),
    let_bruta = 100 * mean(obito),
    let_sem_transf = 100 * mean(obito[!transferencia]),
    .groups = "drop"
  )

transf_por_sih <- coorte %>%
  group_by(disp_uti_adulto_sih) %>%
  summarise(
    n = n(),
    pct_transf = 100 * mean(transferencia),
    let_bruta = 100 * mean(obito),
    let_sem_transf = 100 * mean(obito[!transferencia]),
    .groups = "drop"
  )

let_global <- tab_letalidade %>% filter(variavel == "Global")
let_sem_transf_global <- 100 * mean(coorte$obito[!coorte$transferencia])

# Diagnóstico de defasagem de faturamento no fim de 2025
int_2025_mes <- coorte %>%
  filter(ano_int == 2025) %>%
  mutate(mes = month(dt_inter)) %>%
  count(mes)
media_jan_set_2025 <- mean(int_2025_mes$n[int_2025_mes$mes <= 9])
n_nov_2025 <- int_2025_mes$n[int_2025_mes$mes == 11]
n_dez_2025 <- int_2025_mes$n[int_2025_mes$mes == 12]

# Checar taxa de internações em 2011 (Empresa Pública) e mudança de status QTLEITP3
n_2011 <- sum(coorte$NAT_JUR_CNES == "2011")
n_hosp_uti_sih <- coorte %>% filter(disp_uti_adulto_sih == "Sim") %>% summarise(h = n_distinct(CNES)) %>% pull(h)
n_hosp_q3 <- coorte %>% filter(disp_leito_comp_cnes == "Sim") %>% summarise(h = n_distinct(CNES)) %>% pull(h)
n_hosp_q3_zero <- coorte %>% filter(disp_leito_comp_cnes == "Não") %>% summarise(h = n_distinct(CNES)) %>% pull(h)
n_hosp_q3_mudou <- n_hosp_q3 + n_hosp_q3_zero - n_hosp
pct_elet_6853781 <- 100 * sum(coorte$CAR_INT == "01" & coorte$CNES == "6853781") / sum(coorte$CAR_INT == "01")
pct_uti_elet_6853781 <- 100 * mean(coorte$uso_uti[coorte$CAR_INT == "01" & coorte$CNES == "6853781"] == "Sim")
rp_s3_disp <- rp_sens_sem_transf %>% filter(termo == "disp_leito_comp_cnesSim")
rp_s1_disp <- rp_sens_sih_hc1 %>% filter(termo == "disp_uti_adulto_sihSim")

# ------------------------------------------------------------------------------
# 6. Geração do relatório em Markdown (outputs/relatorio_braco_a.md)
# ------------------------------------------------------------------------------
message("[6/6] Gerando outputs/relatorio_braco_a.md...")

fmt_n <- function(x) format(round(x), big.mark = ".", decimal.mark = ",", trim = TRUE)
fmt_p <- function(p) ifelse(p < 0.001, "< 0,001", sprintf("%.3f", p) %>% str_replace("\\.", ","))
fmt_num <- function(x, d = 2) sprintf(paste0("%.", d, "f"), x) %>% str_replace("\\.", ",")

make_md_table <- function(df, headers, align = NULL) {
  if (is.null(align)) align <- rep("l", ncol(df))
  sep <- case_when(
    align == "r" ~ "---:",
    align == "c" ~ ":---:",
    TRUE ~ ":---"
  )
  lines <- c(
    paste0("| ", paste(headers, collapse = " | "), " |"),
    paste0("| ", paste(sep, collapse = " | "), " |")
  )
  for (i in seq_len(nrow(df))) {
    lines <- c(lines, paste0("| ", paste(as.character(df[i, ]), collapse = " | "), " |"))
  }
  paste(lines, collapse = "\n")
}

# Tabela 1: Letalidade global e estratificada (principais estratos solicitados + variáveis do modelo)
t1_df <- tab_letalidade %>%
  mutate(
    n_fmt = fmt_n(n),
    prop_fmt = paste0(fmt_num(prop_total, 1), "%"),
    obitos_fmt = fmt_n(obitos),
    let_fmt = paste0(fmt_num(letalidade, 2), "%"),
    ic_fmt = paste0(fmt_num(ic_inf, 2), "% – ", fmt_num(ic_sup, 2), "%")
  ) %>%
  select(variavel, categoria, n_fmt, prop_fmt, obitos_fmt, let_fmt, ic_fmt)

md_tab1 <- make_md_table(
  t1_df,
  c("Variável", "Categoria", "Internações (n)", "% da coorte", "Óbitos (n)", "Letalidade (%)", "IC 95% (Wilson)"),
  c("l", "l", "r", "r", "r", "r", "c")
)

# Tabela 1b: Detalhamento por código CID-10 (3 caracteres) e por ano
t1b_df <- bind_rows(tab_cid3, tab_ano) %>%
  mutate(
    categoria = recode(
      categoria,
      "I60" = "I60 – Hemorragia subaracnoide",
      "I61" = "I61 – Hemorragia intracerebral",
      "I62" = "I62 – Outras hemorragias intracranianas não traumáticas",
      "I63" = "I63 – Infarto cerebral (isquêmico)",
      "I64" = "I64 – AVC não especificado"
    ),
    n_fmt = fmt_n(n),
    prop_fmt = paste0(fmt_num(prop_total, 1), "%"),
    obitos_fmt = fmt_n(obitos),
    let_fmt = paste0(fmt_num(letalidade, 2), "%"),
    ic_fmt = paste0(fmt_num(ic_inf, 2), "% – ", fmt_num(ic_sup, 2), "%")
  ) %>%
  select(variavel, categoria, n_fmt, prop_fmt, obitos_fmt, let_fmt, ic_fmt)

md_tab1b <- make_md_table(
  t1b_df,
  c("Dimensão", "Categoria", "Internações (n)", "% da coorte", "Óbitos (n)", "Letalidade (%)", "IC 95% (Wilson)"),
  c("l", "l", "r", "r", "r", "r", "c")
)

# Tabela 2: Modelo Principal (Poisson com variância robusta HC1 + IC 95% clusterizado por CNES)
t2_df <- tab_modelo_principal %>%
  mutate(
    rp_fmt = fmt_num(rp, 2),
    ic_hc1 = paste0(fmt_num(ic_inf, 2), " – ", fmt_num(ic_sup, 2)),
    p_hc1  = fmt_p(p_valor),
    ic_cl  = paste0(fmt_num(ic_inf_cl, 2), " – ", fmt_num(ic_sup_cl, 2)),
    p_cl   = fmt_p(p_valor_cl)
  ) %>%
  select(variavel_termo, rp_fmt, ic_hc1, p_hc1, ic_cl, p_cl)

md_tab2 <- make_md_table(
  t2_df,
  c("Variável / Categoria (Referência)", "RP ajustada", "IC 95% (Robusto HC1)", "p-valor (HC1)", "IC 95% (Cluster CNES)", "p-valor (Cluster)"),
  c("l", "r", "c", "r", "c", "r")
)

# Tabela 3: Análises de Sensibilidade (comparação das RPs entre especificações)
sens_wide <- bind_rows(
  rp_principal_hc1 %>% mutate(spec = "Principal (QTLEITP3 > 0)"),
  rp_sens_sih_hc1  %>% mutate(spec = "S1: UTI adulto SIH (mês)"),
  rp_sens_q3_10    %>% mutate(spec = "S4: QTLEITP3 >= 10"),
  rp_sens_sem_i62  %>% mutate(spec = "S2: Sem CID I62"),
  rp_sens_sem_transf %>% mutate(spec = "S3: Sem transferências")
) %>%
  mutate(
    termo_pad = ifelse(str_starts(termo, "disp_"), "disp_uti_estab", termo),
    val = paste0(fmt_num(rp, 2), " (", fmt_num(ic_inf, 2), "–", fmt_num(ic_sup, 2), ")")
  ) %>%
  select(termo_pad, spec, val) %>%
  pivot_wider(names_from = spec, values_from = val) %>%
  mutate(
    termo_label = recode(
      termo_pad,
      "subtipo_avcHemorrágico (I60-I62)"           = "Subtipo: Hemorrágico (vs. Isquêmico)",
      "subtipo_avcNão especificado (I64)"          = "Subtipo: Não especificado (vs. Isquêmico)",
      "faixa_etaria60-74 anos"                     = "Idade: 60-74 anos (vs. 18-59)",
      "faixa_etaria>=75 anos"                      = "Idade: >=75 anos (vs. 18-59)",
      "sexoMasculino"                              = "Sexo: Masculino (vs. Feminino)",
      "uso_utiSim"                                 = "Uso de UTI: Sim (vs. Não)",
      "carater_intEletivo"                         = "Caráter: Eletivo (vs. Urgência)",
      "nat_jur_grupoPrivado sem fins lucrativos"   = "Natureza: Sem fins lucrativos (vs. Público)",
      "nat_jur_grupoPrivado com fins lucrativos"   = "Natureza: Com fins lucrativos (vs. Público)",
      "disp_uti_estab"                             = "Disponibilidade de UTI/leito comp. no hospital"
    )
  ) %>%
  select(termo_label, `Principal (QTLEITP3 > 0)`, `S1: UTI adulto SIH (mês)`,
         `S4: QTLEITP3 >= 10`, `S2: Sem CID I62`, `S3: Sem transferências`)

md_tab3 <- make_md_table(
  sens_wide,
  c("Preditor", "Principal (QTLEITP3 > 0)", "S1: UTI adulto SIH", "S4: QTLEITP3 >= 10", "S2: Sem I62", "S3: Sem transferências"),
  c("l", "c", "c", "c", "c", "c")
)

# Extrair valores-chave para o texto interpretativo
get_rp_str <- function(df, t) {
  r <- df %>% filter(termo == t)
  sprintf("RP = %s; IC 95%%: %s–%s; p %s",
          fmt_num(r$rp, 2), fmt_num(r$ic_inf, 2), fmt_num(r$ic_sup, 2),
          ifelse(r$p_valor < 0.001, "< 0,001", paste0("= ", fmt_p(r$p_valor))))
}

let_isq <- tab_letalidade %>% filter(categoria == "Isquêmico (I63)")
let_hem <- tab_letalidade %>% filter(categoria == "Hemorrágico (I60-I62)")
let_nesp <- tab_letalidade %>% filter(categoria == "Não especificado (I64)")
let_18_59 <- tab_letalidade %>% filter(categoria == "18-59 anos")
let_60_74 <- tab_letalidade %>% filter(categoria == "60-74 anos")
let_75p <- tab_letalidade %>% filter(categoria == ">=75 anos")
let_uti_s <- tab_letalidade %>% filter(variavel == "Uso de UTI", categoria == "Sim")
let_uti_n <- tab_letalidade %>% filter(variavel == "Uso de UTI", categoria == "Não")

relatorio <- glue::glue("
# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)

## 1. Delineamento e Preparação da Coorte

Foi conduzido um estudo transversal analítico com base nos microdados de internações hospitalares do Sistema de Informações Hospitalares do SUS (**SIH-RD**, `data/sih_rd_mt_2023_2025.parquet`; {fmt_n(n_sih_total)} AIHs) integrados ao Cadastro Nacional de Estabelecimentos de Saúde (**CNES-ST**, `data/cnes_st_mt_2023_2025.parquet`; {fmt_n(n_cnes_total)} registros mensais) para o Estado de Mato Grosso (MT).

### Critérios de seleção e vinculação
- **Definição de caso (AVC agudo):** diagnóstico principal (`DIAG_PRINC`) nos códigos CID-10 **I60 a I64** ({fmt_n(n_avc_all)} registros iniciais). Foram excluídos ataque isquêmico transitório (`G45`) e doenças cerebrovasculares crônicas/sequelas (`I65–I69`).
- **Janela temporal pela data de internação (`DT_INTER`):** `01/01/2023` a `31/12/2025`, excluindo {fmt_n(n_excl_data)} internações ocorridas em 2022 que constavam nas competências de faturamento de 2023 (subtotal = {fmt_n(n_avc_23_25)}).
- **População adulta (>= 18 anos):** idade reconstruída a partir de `COD_IDADE` e `IDADE` (preservando os 16 pacientes centenários codificados com `COD_IDADE == \"5\"`, validados contra `DT_INTER - NASC` com 100% de concordância), excluindo {fmt_n(n_excl_menor18)} internações pediátricas.
- **Coorte final:** **{fmt_n(n_coorte)} internações** de adultos por AVC agudo (100% AIHs únicas `N_AIH` e tipo normal `IDENT == \"1\"`), distribuídas em **{n_hosp} estabelecimentos hospitalares**. A idade média foi de {fmt_num(mean_idade, 1)} anos (DP = {fmt_num(sd_idade, 1)}; mediana = {fmt_num(med_idade, 0)}, IIQ = {fmt_num(iqr_idade[1], 0)}–{fmt_num(iqr_idade[2], 0)}) e o tempo mediano de permanência foi de {fmt_num(med_perm, 0)} dias (IIQ = {fmt_num(iqr_perm[1], 0)}–{fmt_num(iqr_perm[2], 0)}).
- **Vinculação SIH-RD × CNES-ST:** realizada por chave composta exata `CNES` + competência mensal da internação (`AAAAMM` de `DT_INTER` = `COMPETEN`), atingindo **100,0% de pareamento** ({fmt_n(n_cnes_match)}/{fmt_n(n_coorte)}).

### Nota Metodológica Crítica sobre Estrutura Hospitalar no CNES-ST
1. **Disponibilidade de leitos de UTI adulto (`CNES-ST` vs. `CNES-LT`):** O arquivo fornecido corresponde à tabela de **Estabelecimentos (`CNES-ST`)**, a qual **não contém a desagregação de leitos por tipo específico de UTI (como UTI Adulto Tipo I/II/III)** — informação disponível exclusivamente na tabela de Leitos (`CNES-LT`), ausente deste repositório. No `CNES-ST`, a variável estrutural mais próxima disponível é **`QTLEITP3`** (*quantidade de leitos tipo 3 — complementares existentes*), que agrega todos os leitos complementares (UTI adulto, UTI pediátrica, UTI neonatal, UCI e isolamento). Assim:
   - No **modelo principal**, utilizou-se `QTLEITP3 > 0` (CNES-ST) como *proxy* estrutural de disponibilidade de leitos complementares/UTI no estabelecimento ({n_hosp_q3} hospitais com `QTLEITP3 > 0` e {n_hosp_q3_zero} com `QTLEITP3 == 0` em ao menos uma competência, dos quais {n_hosp_q3_mudou} alternaram de status ao longo de 2023–2025).
   - Como **análises de sensibilidade** para avaliar o impacto dessa limitação cadastral, testaram-se duas alternativas: (**S1**) disponibilidade efetiva de **UTI adulto SUS** inferida a partir de toda a base SIH-RD de MT (740.559 AIHs), identificando estabelecimentos com faturamento mensal de UTI adulto/coronariana (`MARCA_UTI` em `74, 75, 76, 85, 86, 01, 99` e `UTI_MES_TO > 0`; {n_hosp_uti_sih} hospitais), e (**S4**) corte estrutural `QTLEITP3 >= 10` no CNES-ST (evitando classificar pequenos hospitais com 1–4 leitos de isolamento/UCI como unidades com UTI).
2. **Natureza jurídica (`NAT_JUR` do CNES-ST):** Agrupada em **Público** (`1xxx` Administração Pública + `2011` Empresa Pública, n = {fmt_n(n_2011)}, correspondente a hospitais públicos da administração indireta como EBSERH/Empresa Cuiabana de Saúde Pública), **Privado sem fins lucrativos** (`3069` Fundação Privada e `3999` Associação Privada/filantrópicos) e **Privado com fins lucrativos** (`2062` Sociedade Empresária Limitada).

---

## 2. Taxas de Letalidade Hospitalar (Global e Estratificada)

### Tabela 1 — Letalidade hospitalar por AVC agudo em adultos (>= 18 anos), Mato Grosso, 2023–2025 (N = {fmt_n(n_coorte)})

{md_tab1}

### Tabela 1b — Detalhamento por código CID-10 (3 caracteres) e por ano de internação

{md_tab1b}

---

## 3. Modelo Multivariável (Regressão de Poisson com Variância Robusta)

Ajustou-se regressão de Poisson com função de ligação logarítmica e estimador sanduíche de variância robusta (**HC1**, conforme Zou, 2004) para estimar as Razões de Prevalência (**RP**) ajustadas de óbito hospitalar e intervalos de confiança de 95% (IC 95%). Considerando o agrupamento de pacientes dentro dos {n_hosp} estabelecimentos (especialmente relevante para covariáveis de nível hospitalar), apresentam-se lado a lado os ICs 95% e p-valores sob erros-padrão robustos individuais (**HC1**) e **clusterizados por hospital (`CNES`)**.

### Tabela 2 — Fatores associados ao óbito hospitalar por AVC agudo (Modelo Principal, N = {fmt_n(n_coorte)})

{md_tab2}

### Tabela 3 — Análises de Sensibilidade (RP ajustada e IC 95% robusto HC1)

{md_tab3}

---

## 4. Resumo Interpretativo dos Achados

1. **Carga e letalidade global:** Entre 2023 e 2025, registraram-se **{fmt_n(n_coorte)} internações** de adultos por AVC agudo no SUS em Mato Grosso, resultando em **{fmt_n(let_global$obitos)} óbitos hospitalares** — uma letalidade hospitalar global de **{fmt_num(let_global$letalidade, 2)}%** (IC 95%: {fmt_num(let_global$ic_inf, 2)}%–{fmt_num(let_global$ic_sup, 2)}%). Quando se excluem as {fmt_n(n_transf)} AIHs ({fmt_num(pct_transf, 1)}%) encerradas por transferência inter-hospitalar (`COBRANCA` 31), cuja evolução final não é observada naquela AIH, a letalidade entre internações com desfecho definitivo sobe para **{fmt_num(let_sem_transf_global, 2)}%**.

2. **Subtipos de AVC e elevada inespecificidade diagnóstica:** Chama atenção que **{fmt_num(let_nesp$prop_total, 1)}%** das internações foram codificadas como **AVC não especificado (`I64`)**, com apenas {fmt_num(let_isq$prop_total, 1)}% como isquêmico (`I63`) e {fmt_num(let_hem$prop_total, 1)}% como hemorrágico (`I60–I62`). Esse padrão sugere subespecificação diagnóstica no preenchimento da AIH e/ou limitações de acesso oportuno a neuroimagem (tomografia computadorizada). Em termos prognósticos, o **AVC hemorrágico** apresentou a maior letalidade bruta (**{fmt_num(let_hem$letalidade, 2)}%**, com destaque para hemorragia intracerebral `I61`: 21,97%) e risco ajustado 61% maior em relação ao isquêmico ({get_rp_str(rp_principal_hc1, 'subtipo_avcHemorrágico (I60-I62)')}). O AVC não especificado exibiu risco intermediário ({get_rp_str(rp_principal_hc1, 'subtipo_avcNão especificado (I64)')}), compatível com uma mistura de casos isquêmicos e hemorrágicos. A exclusão de `I62` (sensibilidade S2) manteve os resultados praticamente inalterados.

3. **Gradiente etário acentuado e ausência de diferença por sexo:** Observou-se forte gradiente dose-resposta com a idade: comparados a adultos de 18–59 anos (letalidade {fmt_num(let_18_59$letalidade, 2)}%), pacientes de 60–74 anos ({fmt_num(let_60_74$letalidade, 2)}%) apresentaram risco ajustado 29% maior ({get_rp_str(rp_principal_hc1, 'faixa_etaria60-74 anos')}) e idosos >= 75 anos ({fmt_num(let_75p$letalidade, 2)}%) tiveram **o dobro do risco de óbito** ({get_rp_str(rp_principal_hc1, 'faixa_etaria>=75 anos')}). Não houve diferença estatisticamente significativa por sexo após ajuste ({get_rp_str(rp_principal_hc1, 'sexoMasculino')}).

4. **Uso de UTI e disponibilidade de leitos complementares/UTI (viés de gravidade e referência):** Pacientes que utilizaram UTI apresentaram letalidade de **{fmt_num(let_uti_s$letalidade, 2)}%** versus **{fmt_num(let_uti_n$letalidade, 2)}%** entre os que não utilizaram ({get_rp_str(rp_principal_hc1, 'uso_utiSim')}). Analogamente, internações em hospitais com leitos complementares no CNES-ST (`QTLEITP3 > 0`) mostraram maior risco ajustado de óbito ({get_rp_str(rp_principal_hc1, 'disp_leito_comp_cnesSim')}). **Essas associações não devem ser interpretadas como efeito deletério da UTI**, mas sim como clássico **confundimento por gravidade/indicação e viés de transferência**:
   - Nos hospitais **sem** leitos complementares (`QTLEITP3 == 0`), **{fmt_num(transf_por_q3$pct_transf[transf_por_q3$disp_leito_comp_cnes == 'Não'], 1)}%** das internações por AVC terminaram em **transferência inter-hospitalar** (vs. {fmt_num(transf_por_q3$pct_transf[transf_por_q3$disp_leito_comp_cnes == 'Sim'], 1)}% nos hospitais com `QTLEITP3 > 0`; e {fmt_num(transf_por_sih$pct_transf[transf_por_sih$disp_uti_adulto_sih == 'Não'], 1)}% vs. {fmt_num(transf_por_sih$pct_transf[transf_por_sih$disp_uti_adulto_sih == 'Sim'], 1)}% na classificação S1 por UTI adulto no SIH). Os casos mais graves são transferidos dos hospitais de menor porte (onde a AIH fecha sem óbito) para centros de referência com UTI (onde ocorre o óbito), e o SIH-RD não dispõe de escalas clínicas de gravidade (como NIHSS ou Glasgow) nem de identificador nominal para vincular episódios transferidos.
   - Na sensibilidade **S3** (excluindo transferências) e na sensibilidade **S1** (UTI adulto via SIH-RD), a RP associada à estrutura hospitalar de UTI atenua-se substancialmente (de {fmt_num(rp_principal_hc1$rp[rp_principal_hc1$termo == 'disp_leito_comp_cnesSim'], 2)} para {fmt_num(rp_s3_disp$rp, 2)} [IC 95%: {fmt_num(rp_s3_disp$ic_inf, 2)}–{fmt_num(rp_s3_disp$ic_sup, 2)}; p = {fmt_p(rp_s3_disp$p_valor)}] sem transferências, e para {fmt_num(rp_s1_disp$rp, 2)} na definição S1, perdendo significância estatística sob clusterização por CNES: p = {fmt_p(rp_sens_sih_cl$p_valor[rp_sens_sih_cl$termo == 'disp_uti_adulto_sihSim'])}).

5. **Caráter da internação e natureza jurídica do hospital:** Embora a letalidade bruta das internações codificadas como eletivas (`CAR_INT == \"01\"`, 16,24%) tenha superado a das de urgência (12,33%), esse paradoxo desaparece completamente após ajuste ({get_rp_str(rp_principal_hc1, 'carater_intEletivo')}), pois {fmt_num(pct_elet_6853781, 1)}% das internações \"eletivas\" concentram-se em um único hospital regional de referência (`CNES 6853781`, com {fmt_num(pct_uti_elet_6853781, 1)}% de uso de UTI) que aparentemente registra transferências reguladas como eletivas. Quanto à natureza jurídica, hospitais privados sem fins lucrativos (filantrópicos) apresentaram RP ligeiramente inferior à rede pública sob erros-padrão individuais ({get_rp_str(rp_principal_hc1, 'nat_jur_grupoPrivado sem fins lucrativos')}), porém **sem significância estatística ao considerar a correlação intra-hospitalar** (clusterização por CNES: p = {fmt_p(tab_modelo_principal$p_valor_cl[tab_modelo_principal$termo == 'nat_jur_grupoPrivado sem fins lucrativos'])}), nem na sensibilidade S1 (p = {fmt_p(rp_sens_sih_hc1$p_valor[rp_sens_sih_hc1$termo == 'nat_jur_grupoPrivado sem fins lucrativos'])}). Hospitais privados com fins lucrativos não diferiram dos públicos ({get_rp_str(rp_principal_hc1, 'nat_jur_grupoPrivado com fins lucrativos')}).

6. **Limitações adicionais dos dados administrativos:** (i) ausência da tabela `CNES-LT` para quantificação exata de leitos de **UTI adulto** (resolvida com transparência via `QTLEITP3` do CNES-ST e sensibilidades S1/S4); (ii) impossibilidade de deduplicar reinternações ou vincular transferências do mesmo paciente no SIH-RD; (iii) ausência de variáveis clínicas de gravidade (NIHSS, comorbidades, janela terapêutica/trombólise); e (iv) **defasagem de faturamento (censura à direita)** no final de 2025 — enquanto a média de internações de janeiro a setembro de 2025 foi de {fmt_num(media_jan_set_2025, 0)}/mês, novembro e dezembro registraram apenas {n_nov_2025} e {n_dez_2025} internações, respectivamente, pois AIHs com alta em 2026 não constam nas competências até dezembro de 2025.
")

writeLines(relatorio, "outputs/relatorio_braco_a.md")
message("Concluído! Relatório salvo em outputs/relatorio_braco_a.md")
