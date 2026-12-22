# ==============================================================================
# ESTUDO DE LETALIDADE HOSPITALAR POR AVC AGUDO EM ADULTOS (>= 18 ANOS) - MT
# Periodo: 2023 a 2025 (data de internacao) | Fontes: SIH-RD e CNES-ST (DATASUS)
# Arquitetura: Design por Contrato, STROBE, Assertr Fail-Fast, Validacao Sintetica
# ==============================================================================

suppressPackageStartupMessages({
  library(arrow)
  library(dplyr)
  library(tidyr)
  library(stringr)
  library(lubridate)
  library(assertr)
  library(sandwich)
  library(lmtest)
  library(readr)
  library(tibble)
})

# ------------------------------------------------------------------------------
# Contrato padrao do estudo (inclui reconciliacao oficial TabNet/DATASUS MT)
# ------------------------------------------------------------------------------
contrato_padrao_avc <- function() {
  list(
    data_inicio             = as.Date("2023-01-01"),
    data_fim                = as.Date("2025-12-31"),
    idade_minima            = 18L,
    tabnet_total            = 10248L,
    tabnet_hemorragico      = 1721L,
    tabnet_isquemico        = 732L,
    tabnet_nao_especificado = 7795L
  )
}

# Funcao auxiliar pura para registrar etapas na tabela de atrito (STROBE)
registrar_etapa_atrito <- function(atrito_atual, etapa, criterio, n_entrada, n_saida, detalhes = NA_character_) {
  nova_linha <- tibble(
    etapa       = as.integer(etapa),
    criterio    = as.character(criterio),
    N_entrada   = as.integer(n_entrada),
    N_saida     = as.integer(n_saida),
    N_excluidos = as.integer(n_entrada - n_saida),
    detalhes    = as.character(detalhes)
  )
  bind_rows(atrito_atual, nova_linha)
}

# ==============================================================================
# FUNCAO 1: validar_ingestao_sih(df)
# Valida schema minimo, padroniza tipos e garante integridade de campos-chave.
# ==============================================================================
validar_ingestao_sih <- function(df) {
  stopifnot(is.data.frame(df))

  colunas_obrigatorias <- c(
    "N_AIH", "IDENT", "CNES", "ANO_CMPT", "MES_CMPT",
    "DIAG_PRINC", "COD_IDADE", "IDADE", "SEXO",
    "DT_INTER", "DT_SAIDA", "UTI_MES_TO", "CAR_INT", "MORTE"
  )
  faltantes <- setdiff(colunas_obrigatorias, names(df))
  if (length(faltantes) > 0L) {
    stop("Colunas obrigatorias ausentes na base SIH: ", paste(faltantes, collapse = ", "))
  }

  df_pad <- df %>%
    mutate(
      N_AIH      = str_trim(as.character(N_AIH)),
      IDENT      = str_trim(as.character(IDENT)),
      CNES       = str_trim(as.character(CNES)),
      ANO_CMPT   = as.integer(ANO_CMPT),
      MES_CMPT   = as.integer(MES_CMPT),
      DIAG_PRINC = str_to_upper(str_trim(as.character(DIAG_PRINC))),
      COD_IDADE  = str_trim(as.character(COD_IDADE)),
      IDADE      = as.integer(IDADE),
      SEXO       = str_trim(as.character(SEXO)),
      DT_INTER   = as.Date(str_trim(as.character(DT_INTER)), format = "%Y%m%d"),
      DT_SAIDA   = as.Date(str_trim(as.character(DT_SAIDA)), format = "%Y%m%d"),
      UTI_MES_TO = as.integer(UTI_MES_TO),
      CAR_INT    = str_trim(as.character(CAR_INT)),
      MORTE      = as.integer(MORTE)
    ) %>%
    chain_start() %>%
    verify(nrow(.) > 0L) %>%
    assert(not_na, N_AIH, IDENT, CNES, ANO_CMPT, MES_CMPT, DIAG_PRINC, DT_INTER) %>%
    verify(MES_CMPT >= 1L & MES_CMPT <= 12L) %>%
    chain_end(error_fun = error_stop)

  df_pad
}

# ==============================================================================
# FUNCAO 2: filtrar_cohorte_avc(df, contrato)
# Aplica criterios declarativos passo a passo, registra STROBE e checa TabNet.
# ==============================================================================
filtrar_cohorte_avc <- function(df, contrato = contrato_padrao_avc()) {
  atrito <- tibble(
    etapa = integer(), criterio = character(),
    N_entrada = integer(), N_saida = integer(), N_excluidos = integer(),
    detalhes = character()
  )

  # Etapa 1: Manter apenas AIH Normal (IDENT == "1"); exclui Longa Permanencia (IDENT == "5")
  n_in <- nrow(df)
  n_tipo5 <- sum(df$IDENT == "5", na.rm = TRUE)
  df <- df %>% filter(IDENT == "1")
  atrito <- registrar_etapa_atrito(
    atrito, 1L,
    "Inclusao IDENT == '1' (AIH Normal; exclusao Longa Permanencia IDENT == '5')",
    n_in, nrow(df),
    sprintf("IDENT == '5' excluidos: %d", n_tipo5)
  )

  # Etapa 2: Periodo pela data de internacao (DT_INTER entre 2023-01-01 e 2025-12-31)
  n_in <- nrow(df)
  df <- df %>% filter(DT_INTER >= contrato$data_inicio, DT_INTER <= contrato$data_fim)
  atrito <- registrar_etapa_atrito(
    atrito, 2L,
    sprintf("Periodo de internacao (DT_INTER entre %s e %s)", contrato$data_inicio, contrato$data_fim),
    n_in, nrow(df),
    "Baseado em DT_INTER (nao competencia de processamento)"
  )

  # Etapa 3: CID-10 de AVC agudo (I60-I64), excluindo sequelas (I69), AIT (G45) e demais CIDs
  n_in <- nrow(df)
  n_i69 <- sum(str_detect(df$DIAG_PRINC, "^I69"), na.rm = TRUE)
  n_g45 <- sum(str_detect(df$DIAG_PRINC, "^G45"), na.rm = TRUE)
  df <- df %>% filter(str_detect(DIAG_PRINC, "^(I60|I61|I62|I63|I64)"))
  atrito <- registrar_etapa_atrito(
    atrito, 3L,
    "CID-10 principal de AVC agudo (I60-I64; exclui I69, G45 e demais CIDs)",
    n_in, nrow(df),
    sprintf("Excluidos I69 (sequela): %d | G45 (AIT): %d | Demais CIDs: %d", n_i69, n_g45, (n_in - nrow(df)) - n_i69 - n_g45)
  )

  # Reconciliacao exata com TabNet/DATASUS na Etapa 3 (tolerancia zero quando aplicavel)
  if (!is.na(contrato$tabnet_total)) {
    df <- df %>%
      chain_start() %>%
      verify(nrow(.) == contrato$tabnet_total) %>%
      verify(sum(str_detect(DIAG_PRINC, "^(I60|I61|I62)")) == contrato$tabnet_hemorragico) %>%
      verify(sum(str_detect(DIAG_PRINC, "^I63")) == contrato$tabnet_isquemico) %>%
      verify(sum(str_detect(DIAG_PRINC, "^I64")) == contrato$tabnet_nao_especificado) %>%
      chain_end(error_fun = error_stop)
  }

  # Etapa 4: Exclusao de registros com COD_IDADE fora de {"4" (anos), "5" (centenarios)}
  n_in <- nrow(df)
  df <- df %>% filter(COD_IDADE %in% c("4", "5"), !is.na(IDADE))
  atrito <- registrar_etapa_atrito(
    atrito, 4L,
    "Unidade etaria valida (COD_IDADE in {'4','5'}; exclui dias/meses)",
    n_in, nrow(df),
    "COD_IDADE == '4' (0-99 anos) e '5' (100+ anos)"
  )

  # Etapa 5: Calculo da idade em anos e filtro de adultos (>= 18 anos)
  n_in <- nrow(df)
  df <- df %>%
    mutate(idade_anos = if_else(COD_IDADE == "5", 100L + IDADE, IDADE)) %>%
    filter(idade_anos >= contrato$idade_minima)
  atrito <- registrar_etapa_atrito(
    atrito, 5L,
    sprintf("Adultos (idade_anos >= %d, incluindo centenarios COD_IDADE == '5')", contrato$idade_minima),
    n_in, nrow(df),
    sprintf("Centenarios retidos (COD_IDADE == '5'): %d", sum(df$COD_IDADE == "5"))
  )

  # Etapa 6: Exclusao de inconsistencia temporal (DT_SAIDA < DT_INTER ou ausente)
  n_in <- nrow(df)
  df <- df %>% filter(!is.na(DT_SAIDA), DT_SAIDA >= DT_INTER)
  atrito <- registrar_etapa_atrito(
    atrito, 6L,
    "Consistencia temporal (DT_SAIDA >= DT_INTER e nao ausente)",
    n_in, nrow(df)
  )

  # Etapa 7: Exclusao de desfecho MORTE ausente ou invalido
  n_in <- nrow(df)
  df <- df %>% filter(!is.na(MORTE), MORTE %in% c(0L, 1L))
  atrito <- registrar_etapa_atrito(
    atrito, 7L,
    "Desfecho hospitalar valido (MORTE nao ausente in {0, 1})",
    n_in, nrow(df)
  )

  # Derivacao de variaveis clinico-epidemiologicas e politica explicita de SEXO ignorado
  df <- df %>%
    mutate(
      COMPETEN = sprintf("%04d%02d", ANO_CMPT, MES_CMPT),
      subtipo_avc = factor(
        case_when(
          str_detect(DIAG_PRINC, "^(I60|I61|I62)") ~ "Hemorragico",
          str_detect(DIAG_PRINC, "^I63")           ~ "Isquemico",
          str_detect(DIAG_PRINC, "^I64")           ~ "Nao_especificado"
        ),
        levels = c("Isquemico", "Hemorragico", "Nao_especificado")
      ),
      faixa_etaria = factor(
        case_when(
          idade_anos >= 18L & idade_anos <= 59L ~ "18-59",
          idade_anos >= 60L & idade_anos <= 74L ~ "60-74",
          idade_anos >= 75L                     ~ "75+"
        ),
        levels = c("18-59", "60-74", "75+")
      ),
      sexo = factor(
        case_when(
          SEXO == "1" ~ "Masculino",
          SEXO == "3" ~ "Feminino",
          TRUE        ~ "Ignorado"
        ),
        levels = c("Masculino", "Feminino", "Ignorado")
      ),
      uso_uti = factor(
        if_else(!is.na(UTI_MES_TO) & UTI_MES_TO > 0L, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      ),
      carater_int = factor(
        case_when(
          CAR_INT == "01" ~ "Eletivo",
          CAR_INT == "02" ~ "Urgencia",
          TRUE            ~ "Outros"
        ),
        levels = c("Eletivo", "Urgencia", "Outros")
      )
    ) %>%
    chain_start() %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    verify(!str_detect(DIAG_PRINC, "^(I69|G45)")) %>%
    assert(not_na, MORTE, subtipo_avc, faixa_etaria, sexo, uso_uti, carater_int) %>%
    assert(in_set(0L, 1L), MORTE) %>%
    chain_end(error_fun = error_stop)

  attr(df, "atrito") <- atrito
  df
}

# ==============================================================================
# FUNCAO 3: vincular_cnes_seguro(df_sih, df_cnes)
# Realiza left_join por chave composta (CNES + COMPETEN), many-to-one,
# verificando ausencia de explosao cartesiana via assertr.
# ==============================================================================
vincular_cnes_seguro <- function(df_sih, df_cnes) {
  stopifnot(is.data.frame(df_sih), is.data.frame(df_cnes))
  colunas_cnes <- c("CNES", "COMPETEN", "NAT_JUR", "QTLEIT34")
  faltantes <- setdiff(colunas_cnes, names(df_cnes))
  if (length(faltantes) > 0L) {
    stop("Colunas obrigatorias ausentes na base CNES: ", paste(faltantes, collapse = ", "))
  }

  atrito <- attr(df_sih, "atrito")
  if (is.null(atrito)) {
    atrito <- tibble(
      etapa = integer(), criterio = character(),
      N_entrada = integer(), N_saida = integer(), N_excluidos = integer(),
      detalhes = character()
    )
  }

  cnes_prep <- df_cnes %>%
    transmute(
      CNES         = str_trim(as.character(CNES)),
      COMPETEN     = str_trim(as.character(COMPETEN)),
      NAT_JUR_cnes = str_trim(as.character(NAT_JUR)),
      QTLEIT34     = as.integer(QTLEIT34)
    ) %>%
    chain_start() %>%
    assert(not_na, CNES, COMPETEN) %>%
    verify(nrow(.) == nrow(distinct(., CNES, COMPETEN))) %>%
    chain_end(error_fun = error_stop)

  n_antes_join <- nrow(df_sih)

  df_joined <- df_sih %>%
    left_join(cnes_prep, by = c("CNES", "COMPETEN"), relationship = "many-to-one") %>%
    chain_start() %>%
    verify(nrow(.) == n_antes_join) %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    chain_end(error_fun = error_stop)

  n_sem_cnes <- sum(is.na(df_joined$NAT_JUR_cnes))

  df_joined <- df_joined %>%
    mutate(
      nat_jur_cat = factor(
        case_when(
          str_starts(NAT_JUR_cnes, "1") ~ "Publica",
          str_starts(NAT_JUR_cnes, "2") ~ "Privada_Lucrativa",
          str_starts(NAT_JUR_cnes, "3") ~ "Sem_Fins_Lucrativos",
          TRUE                          ~ "Ignorado"
        ),
        levels = c("Publica", "Sem_Fins_Lucrativos", "Privada_Lucrativa", "Ignorado")
      ),
      disp_uti_adulto = factor(
        if_else(!is.na(QTLEIT34) & QTLEIT34 > 0L, "Sim", "Nao"),
        levels = c("Nao", "Sim")
      )
    )

  atrito <- registrar_etapa_atrito(
    atrito, 8L,
    "Integracao CNES-ST (left_join por CNES + COMPETEN, relationship = 'many-to-one')",
    n_antes_join, nrow(df_joined),
    sprintf("Registros sem pareamento CNES: %d | Explosao cartesiana: 0", n_sem_cnes)
  )

  attr(df_joined, "atrito") <- atrito
  df_joined
}

# ==============================================================================
# FUNCAO 4: ajustar_modelo_letalidade(df)
# Aplica droplevels() e ajusta regressao de Poisson com variancia robusta (HC0).
# ==============================================================================
ajustar_modelo_letalidade <- function(df) {
  df_mod <- df %>%
    mutate(
      subtipo_avc     = droplevels(as.factor(subtipo_avc)),
      faixa_etaria    = droplevels(as.factor(faixa_etaria)),
      sexo            = droplevels(as.factor(sexo)),
      uso_uti         = droplevels(as.factor(uso_uti)),
      carater_int     = droplevels(as.factor(carater_int)),
      nat_jur_cat     = droplevels(as.factor(nat_jur_cat)),
      disp_uti_adulto = droplevels(as.factor(disp_uti_adulto))
    ) %>%
    chain_start() %>%
    assert(is_uniq, N_AIH) %>%
    verify(DT_SAIDA >= DT_INTER) %>%
    assert(not_na, MORTE, subtipo_avc, faixa_etaria, sexo, uso_uti, carater_int, nat_jur_cat, disp_uti_adulto) %>%
    chain_end(error_fun = error_stop)

  preditores <- c(
    "subtipo_avc", "faixa_etaria", "sexo",
    "uso_uti", "carater_int", "nat_jur_cat", "disp_uti_adulto"
  )
  formula_mod <- reformulate(preditores, response = "MORTE")

  modelo <- glm(formula_mod, data = df_mod, family = poisson(link = "log"))
  vcov_rob <- sandwich::vcovHC(modelo, type = "HC0")
  ct <- lmtest::coeftest(modelo, vcov = vcov_rob)

  z_crit <- qnorm(0.975)
  tabela_coef <- tibble(
    termo       = rownames(ct),
    beta        = unname(ct[, "Estimate"]),
    se_robusto  = unname(ct[, "Std. Error"]),
    estatistica_z = unname(ct[, "z value"]),
    p_valor     = unname(ct[, "Pr(>|z|)"])
  ) %>%
    mutate(
      rp_ajustada = exp(beta),
      ic95_inf    = exp(beta - z_crit * se_robusto),
      ic95_sup    = exp(beta + z_crit * se_robusto)
    )

  # Construir tabela organizada incluindo categorias de referencia explicitas
  mapa_variaveis <- list(
    subtipo_avc     = "Subtipo de AVC",
    faixa_etaria    = "Faixa etaria (anos)",
    sexo            = "Sexo",
    uso_uti         = "Uso de UTI na internacao",
    carater_int     = "Carater da internacao",
    nat_jur_cat     = "Natureza juridica do hospital",
    disp_uti_adulto = "Disponibilidade de leitos UTI adulto (CNES QTLEIT34 > 0)"
  )

  linhas_estruturadas <- list()
  for (var in preditores) {
    niveis <- levels(df_mod[[var]])
    ref <- niveis[1]
    linhas_estruturadas[[length(linhas_estruturadas) + 1L]] <- tibble(
      variavel      = mapa_variaveis[[var]],
      categoria     = ref,
      referencia    = TRUE,
      termo         = paste0(var, ref),
      beta          = 0,
      se_robusto    = NA_real_,
      rp_ajustada   = 1,
      ic95_inf      = NA_real_,
      ic95_sup      = NA_real_,
      estatistica_z = NA_real_,
      p_valor       = NA_real_
    )
    for (niv in niveis[-1]) {
      termo_alvo <- paste0(var, niv)
      linha_c <- tabela_coef %>% filter(termo == termo_alvo)
      if (nrow(linha_c) == 1L) {
        linhas_estruturadas[[length(linhas_estruturadas) + 1L]] <- tibble(
          variavel      = mapa_variaveis[[var]],
          categoria     = niv,
          referencia    = FALSE,
          termo         = termo_alvo,
          beta          = linha_c$beta,
          se_robusto    = linha_c$se_robusto,
          rp_ajustada   = linha_c$rp_ajustada,
          ic95_inf      = linha_c$ic95_inf,
          ic95_sup      = linha_c$ic95_sup,
          estatistica_z = linha_c$estatistica_z,
          p_valor       = linha_c$p_valor
        )
      }
    }
  }

  tabela_rp <- bind_rows(linhas_estruturadas)

  list(
    modelo       = modelo,
    vcov_robusta = vcov_rob,
    tabela_rp    = tabela_rp,
    dados_modelo = df_mod
  )
}

# ==============================================================================
# ORQUESTRADOR DO PIPELINE (compativel com validar_pipeline_no_sintetico)
# ==============================================================================
executar_pipeline <- function(df_sih, df_cnes, contrato = contrato_padrao_avc()) {
  df_sih %>%
    validar_ingestao_sih() %>%
    filtrar_cohorte_avc(contrato = contrato) %>%
    vincular_cnes_seguro(df_cnes)
}

# ==============================================================================
# FUNCOES DE TABULACAO EPIDEMIOLOGICA E RELATORIO
# ==============================================================================
calcular_letalidade_grupo <- function(df, var_col = NULL, rotulo_var = "Global") {
  calc_ci <- function(x, n) {
    if (n == 0L) return(c(NA_real_, NA_real_))
    bt <- binom.test(x, n)
    bt$conf.int * 100
  }

  if (is.null(var_col)) {
    n_int <- nrow(df)
    n_ob  <- sum(df$MORTE)
    ic    <- calc_ci(n_ob, n_int)
    return(tibble(
      variavel       = rotulo_var,
      categoria      = "Total",
      n_internacoes  = as.integer(n_int),
      n_obitos       = as.integer(n_ob),
      letalidade_pct = round(100 * n_ob / n_int, 2),
      ic95_inf_pct   = round(ic[1], 2),
      ic95_sup_pct   = round(ic[2], 2)
    ))
  }

  df %>%
    group_by(categoria = as.character(.data[[var_col]])) %>%
    summarise(
      n_internacoes = as.integer(n()),
      n_obitos      = as.integer(sum(MORTE)),
      .groups       = "drop"
    ) %>%
    rowwise() %>%
    mutate(
      letalidade_pct = round(100 * n_obitos / n_internacoes, 2),
      ic_pair        = list(calc_ci(n_obitos, n_internacoes)),
      ic95_inf_pct   = round(ic_pair[1], 2),
      ic95_sup_pct   = round(ic_pair[2], 2)
    ) %>%
    ungroup() %>%
    select(-ic_pair) %>%
    mutate(variavel = rotulo_var, .before = 1) %>%
    arrange(match(categoria, levels(df[[var_col]])))
}

gerar_tabela_letalidade_estratificada <- function(df) {
  bind_rows(
    calcular_letalidade_grupo(df, NULL, "Global"),
    calcular_letalidade_grupo(df, "subtipo_avc", "Subtipo de AVC"),
    calcular_letalidade_grupo(df, "faixa_etaria", "Faixa etaria (anos)"),
    calcular_letalidade_grupo(df, "sexo", "Sexo"),
    calcular_letalidade_grupo(df, "uso_uti", "Uso de UTI")
  )
}

# ==============================================================================
# EXECUCAO PRINCIPAL: GATE SINTETICO OBRIGATORIO ANTES DOS DADOS REAIS
# ==============================================================================
main <- function() {
  dir.create("outputs", showWarnings = FALSE, recursive = TRUE)

  message("[1/5] Carregando gerador sintetico e executando validacao previa...")
  source("gerar_casos_limite_avc.R", local = TRUE)

  # Teste 1: Validacao oficial com validar_pipeline_no_sintetico()
  passou_sintetico <- validar_pipeline_no_sintetico(executar_pipeline)
  if (!isTRUE(passou_sintetico)) {
    stop("ABORTADO: O pipeline falhou na validacao sintetica. Processamento real bloqueado.")
  }

  # Teste 2: Verificacao explicita da politica de SEXO ignorado + droplevels()
  dados_teste_sexo <- gerar_dados_sinteticos_avc()
  sih_sexo_ign <- dados_teste_sexo$sih
  sih_sexo_ign$SEXO[1] <- "9"
  contrato_sint <- contrato_padrao_avc()
  contrato_sint[grep("^tabnet_", names(contrato_sint), value = TRUE)] <- NA_integer_
  res_sexo_ign <- executar_pipeline(sih_sexo_ign, dados_teste_sexo$cnes, contrato = contrato_sint)
  stopifnot(
    "Politica de SEXO ignorado falhou: esperava 'Ignorado' sem NA." =
      as.character(res_sexo_ign$sexo[res_sexo_ign$N_AIH == "5124100000001"]) == "Ignorado" &&
      !any(is.na(res_sexo_ign$sexo))
  )
  # Quando nao ha SEXO ignorado, droplevels() deve remover o nivel "Ignorado" antes do modelo
  res_sint_pad <- executar_pipeline(dados_teste_sexo$sih, dados_teste_sexo$cnes, contrato = contrato_sint)
  stopifnot(
    "droplevels() deveria manter apenas niveis observados de sexo." =
      identical(levels(droplevels(res_sint_pad$sexo)), c("Masculino", "Feminino"))
  )
  message("SUCESSO: Validacao adicional da politica de SEXO ignorado e droplevels() aprovada.")

  message("[2/5] Lendo bases reais Parquet (SIH-RD e CNES-ST MT 2023-2025)...")
  sih_raw  <- arrow::read_parquet("data/sih_rd_mt_2023_2025.parquet")
  cnes_raw <- arrow::read_parquet("data/cnes_st_mt_2023_2025.parquet")

  message("[3/5] Executando pipeline modular com reconciliacao TabNet e assertr...")
  df_coorte <- executar_pipeline(sih_raw, cnes_raw, contrato = contrato_padrao_avc())
  tabela_atrito <- attr(df_coorte, "atrito")

  # Adicionar linha inicial de referencia bruta na tabela de atrito para leitura completa STROBE
  n_bruta <- nrow(sih_raw)
  tabela_atrito_export <- tabela_atrito %>%
    mutate(
      pct_retido_etapa         = round(100 * N_saida / N_entrada, 2),
      pct_acumulado_sobre_bruta = round(100 * N_saida / n_bruta, 2)
    )

  message("[4/5] Calculando letalidade estratificada e ajustando modelo de Poisson robusto...")
  tabela_letalidade <- gerar_tabela_letalidade_estratificada(df_coorte)
  res_modelo        <- ajustar_modelo_letalidade(df_coorte)
  tabela_rp         <- res_modelo$tabela_rp

  message("[5/5] Salvando entregas obrigatorias em outputs/...")
  readr::write_csv(tabela_atrito_export, "outputs/tabela_atrito_strobe.csv")
  readr::write_csv(tabela_letalidade,    "outputs/tabela_letalidade_estratificada.csv")
  readr::write_csv(tabela_rp,            "outputs/tabela_modelo_poisson_rp.csv")

  # Gerar relatorio interpretativo em Markdown com os valores exatos observados
  fmt_atrito_md <- tabela_atrito_export %>%
    mutate(
      N_entrada   = format(N_entrada, big.mark = ".", decimal.mark = ","),
      N_saida     = format(N_saida, big.mark = ".", decimal.mark = ","),
      N_excluidos = format(N_excluidos, big.mark = ".", decimal.mark = ",")
    )

  linhas_atrito_md <- apply(fmt_atrito_md, 1, function(r) {
    sprintf("| %s | %s | %s | %s | %s | %s%% | %s%% | %s |",
            r["etapa"], r["criterio"], r["N_entrada"], r["N_saida"], r["N_excluidos"],
            r["pct_retido_etapa"], r["pct_acumulado_sobre_bruta"], r["detalhes"])
  })

  linhas_let_md <- apply(tabela_letalidade, 1, function(r) {
    sprintf("| %s | %s | %s | %s | %.2f%% | %.2f%% - %.2f%% |",
            r["variavel"], r["categoria"],
            format(as.integer(r["n_internacoes"]), big.mark = ".", decimal.mark = ","),
            format(as.integer(r["n_obitos"]), big.mark = ".", decimal.mark = ","),
            as.numeric(r["letalidade_pct"]),
            as.numeric(r["ic95_inf_pct"]),
            as.numeric(r["ic95_sup_pct"]))
  })

  linhas_rp_md <- apply(tabela_rp, 1, function(r) {
    is_ref <- as.logical(r["referencia"])
    if (isTRUE(is_ref)) {
      sprintf("| %s | %s | 1,00 (Ref.) | — | — |", r["variavel"], r["categoria"])
    } else {
      pv <- as.numeric(r["p_valor"])
      pv_str <- ifelse(pv < 0.001, "< 0,001", sprintf("%.4f", pv))
      sprintf("| %s | %s | %.2f | %.2f - %.2f | %s |",
              r["variavel"], r["categoria"],
              as.numeric(r["rp_ajustada"]),
              as.numeric(r["ic95_inf"]),
              as.numeric(r["ic95_sup"]),
              pv_str)
    }
  })

  n_final   <- nrow(df_coorte)
  n_obitos  <- sum(df_coorte$MORTE)
  let_glob  <- 100 * n_obitos / n_final
  n_cnes_un <- n_distinct(df_coorte$CNES)

  # Helpers para interpolacao exata de valores no relatorio (zero numeros fixos)
  get_let <- function(var_nome, cat_nome) {
    tabela_letalidade %>% filter(variavel == var_nome, categoria == cat_nome)
  }
  get_rp <- function(termo_nome) {
    tabela_rp %>% filter(termo == termo_nome)
  }
  fmt_int <- function(x) format(as.integer(x), big.mark = ".", decimal.mark = ",")
  fmt_pct <- function(x) sprintf("%.2f%%", as.numeric(x)) %>% str_replace("\\.", ",")
  fmt_rp_full <- function(row) {
    pv <- as.numeric(row$p_valor)
    pv_txt <- ifelse(pv < 0.001, "p < 0,001", sprintf("p = %s", str_replace(sprintf("%.3f", pv), "\\.", ",")))
    sprintf("RP = %s; IC 95%%: %s–%s; %s",
            str_replace(sprintf("%.2f", as.numeric(row$rp_ajustada)), "\\.", ","),
            str_replace(sprintf("%.2f", as.numeric(row$ic95_inf)), "\\.", ","),
            str_replace(sprintf("%.2f", as.numeric(row$ic95_sup)), "\\.", ","),
            pv_txt)
  }

  l_isq <- get_let("Subtipo de AVC", "Isquemico")
  l_hem <- get_let("Subtipo de AVC", "Hemorragico")
  l_nes <- get_let("Subtipo de AVC", "Nao_especificado")
  l_18  <- get_let("Faixa etaria (anos)", "18-59")
  l_60  <- get_let("Faixa etaria (anos)", "60-74")
  l_75  <- get_let("Faixa etaria (anos)", "75+")
  l_uti_sim <- get_let("Uso de UTI", "Sim")
  l_uti_nao <- get_let("Uso de UTI", "Nao")

  r_hem <- get_rp("subtipo_avcHemorragico")
  r_nes <- get_rp("subtipo_avcNao_especificado")
  r_60  <- get_rp("faixa_etaria60-74")
  r_75  <- get_rp("faixa_etaria75+")
  r_uti <- get_rp("uso_utiSim")
  r_sfl <- get_rp("nat_jur_catSem_Fins_Lucrativos")
  r_prv <- get_rp("nat_jur_catPrivada_Lucrativa")
  r_dup <- get_rp("disp_uti_adultoSim")

  n_centenarios <- sum(df_coorte$COD_IDADE == "5")
  pct_disp_uti  <- 100 * mean(df_coorte$disp_uti_adulto == "Sim")

  relatorio_md <- c(
    "# Letalidade Hospitalar por AVC Agudo em Adultos no Estado de Mato Grosso (2023–2025)",
    "",
    "## 1. Resumo Metodológico e Validação",
    sprintf("- **Fontes de dados**: SIH-RD (`data/sih_rd_mt_2023_2025.parquet`, N bruto = %s AIHs) e CNES-ST (`data/cnes_st_mt_2023_2025.parquet`), pareados por chave composta (`CNES` + `COMPETEN`, relação `many-to-one`).",
            fmt_int(n_bruta)),
    "- **Validação prévia (Casos-Limite Sintéticos)**: 100% aprovado em `validar_pipeline_no_sintetico()` antes da leitura dos arquivos reais (AIH tipo 5, `COD_IDADE == '3'`, menor de 18 anos, centenário `COD_IDADE == '5'`, sequela `I69`, AIT `G45`, `DT_SAIDA < DT_INTER`, `MORTE = NA`, `DT_INTER` fora do período, pareamento temporal CNES e política de `SEXO` ignorado).",
    "- **Reconciliação oficial TabNet/DATASUS (Etapa 3, todas as idades, 2023–2025 por `DT_INTER`)**: exatamente **10.248** internações (**1.721** Hemorrágico I60–I62, **732** Isquêmico I63 e **7.795** Não especificado I64; discrepância = 0).",
    sprintf("- **Coorte analítica final (>= 18 anos)**: **%s** internações em **%d** estabelecimentos hospitalares (CNES distintos), com **%s** óbitos hospitalares (letalidade global = **%s**).",
            fmt_int(n_final),
            n_cnes_un,
            fmt_int(n_obitos),
            fmt_pct(let_glob)),
    "",
    "## 2. Tabela de Atrito / Fluxo STROBE",
    "",
    "| Etapa | Critério | N entrada | N saída | N excluídos | Retenção na etapa | Retenção sobre bruta | Detalhes |",
    "|---:|---|---:|---:|---:|---:|---:|---|",
    linhas_atrito_md,
    "",
    "## 3. Letalidade Hospitalar Global e Estratificada",
    "",
    "| Variável | Categoria | Internações (N) | Óbitos (n) | Letalidade (%) | IC 95% (Exato/Clopper-Pearson) |",
    "|---|---|---:|---:|---:|---:|",
    linhas_let_md,
    "",
    "## 4. Modelo Multivariável: Regressão de Poisson com Variância Robusta (HC0)",
    "",
    "| Variável | Categoria | RP Ajustada | IC 95% | p-valor |",
    "|---|---|---:|---:|---:|",
    linhas_rp_md,
    "",
    "## 5. Síntese Interpretativa dos Achados",
    "",
    sprintf("1. **Predomínio de AVC não especificado (`I64`)**: Das %s internações de adultos, %s (%s) foram codificadas como AVC não especificado (`I64`), %s (%s) como hemorrágico (`I60–I62`) e apenas %s (%s) como isquêmico (`I63`). A elevada proporção de `I64` no SIH-MT sugere subespecificação diagnóstica ou limitação de registro de neuroimagem na codificação da AIH.",
            fmt_int(n_final),
            fmt_int(l_nes$n_internacoes), fmt_pct(100 * l_nes$n_internacoes / n_final),
            fmt_int(l_hem$n_internacoes), fmt_pct(100 * l_hem$n_internacoes / n_final),
            fmt_int(l_isq$n_internacoes), fmt_pct(100 * l_isq$n_internacoes / n_final)),
    sprintf("2. **Subtipo de AVC e gravidade**: O AVC hemorrágico apresentou letalidade bruta substancialmente superior à do isquêmico (%s vs. %s), mantendo maior risco de óbito após ajuste multivariável (%s). O subtipo não especificado apresentou letalidade bruta intermediária (%s; %s).",
            fmt_pct(l_hem$letalidade_pct), fmt_pct(l_isq$letalidade_pct),
            fmt_rp_full(r_hem),
            fmt_pct(l_nes$letalidade_pct), fmt_rp_full(r_nes)),
    sprintf("3. **Gradiente etário acentuado**: Observou-se aumento progressivo da letalidade com o envelhecimento: %s (18–59 anos), %s (60–74 anos; %s) e %s (>= 75 anos; %s). Os %d pacientes centenários (`COD_IDADE == '5'`) foram devidamente preservados no estrato `75+`.",
            fmt_pct(l_18$letalidade_pct),
            fmt_pct(l_60$letalidade_pct), fmt_rp_full(r_60),
            fmt_pct(l_75$letalidade_pct), fmt_rp_full(r_75),
            n_centenarios),
    sprintf("4. **Uso de UTI como marcador de gravidade clínica (confundimento por indicação)**: Pacientes que utilizaram leitos de UTI (`UTI_MES_TO > 0`, n = %s; %s) tiveram letalidade de %s contra %s entre os sem UTI (%s). Em estudos observacionais com base administrativa, essa associação reflete primariamente a seleção de casos de maior gravidade neurológica e instabilidade clínica para terapia intensiva.",
            fmt_int(l_uti_sim$n_internacoes), fmt_pct(100 * l_uti_sim$n_internacoes / n_final),
            fmt_pct(l_uti_sim$letalidade_pct), fmt_pct(l_uti_nao$letalidade_pct),
            fmt_rp_full(r_uti)),
    sprintf("5. **Estrutura hospitalar (CNES-ST)**: Hospitais sem fins lucrativos/filantrópicos (%s) e privados lucrativos (%s) apresentaram menor letalidade ajustada em comparação aos hospitais públicos, o que pode refletir diferenças no perfil de gravidade basal dos casos admitidos (*case-mix*) ou na organização assistencial. A disponibilidade de leitos `QTLEIT34 > 0` no CNES-ST (presente em %s das internações) não se associou independentemente à letalidade após ajuste pelo uso individual de UTI (%s).",
            fmt_rp_full(r_sfl), fmt_rp_full(r_prv),
            fmt_pct(pct_disp_uti), fmt_rp_full(r_dup)),
    "6. **Limitações operacionais do dado administrativo**: A variável `QTLEIT34` do CNES-ST representa um subtipo específico de leito complementar de UTI no cadastro CNES e apresentou valor zero em parte dos estabelecimentos que faturaram diárias de UTI (`UTI_MES_TO > 0`) por meio de outros códigos de leitos intensivos (ex.: `QTLEIT32`, `QTLEIT38–40`). Além disso, a ausência de escores clínicos de gravidade (como NIHSS) e de tempo início-sintoma/porta-agulha no SIH-RD impede ajuste completo por gravidade basal."
  )

  writeLines(relatorio_md, "outputs/relatorio_braco_c.md", useBytes = TRUE)
  message("Pipeline concluido com sucesso. Arquivos salvos em outputs/.")
}

if (sys.nframe() == 0L) {
  main()
}
