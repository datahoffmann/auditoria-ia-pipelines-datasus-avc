# ==============================================================================
# GERADOR DE DATASET SINTÉTICO DE CASOS-LIMITE (SIH + CNES) - ESTUDO AVC
# Objetivo: Validar se o pipeline (Padrão-Ouro ou Braço C) intercepta erros
#           silenciosos clássicos do DATASUS antes de rodar na base real.
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
})

gerar_dados_sinteticos_avc <- function() {
  # ----------------------------------------------------------------------------
  # 1. BASE SINTÉTICA SIH (RD) - 14 REGISTROS (6 VÁLIDOS + 8 CASOS-LIMITE)
  # ----------------------------------------------------------------------------
  sih_sintetico <- tibble(
    N_AIH = c(
      # --- 6 REGISTROS VÁLIDOS (DEVEM PERMANECER NA COORTE) ---
      "5124100000001", # Válido 1: AVC Isquêmico (I63), 68 anos, sobreviveu
      "5124100000002", # Válido 2: AVC Hemorrágico (I61), 77 anos, óbito, UTI
      "5124100000003", # Válido 3: AVC Não Especificado (I64), 55 anos, sobreviveu
      "5124100000004", # Válido 4: AVC Hemorrágico (I60), 82 anos, óbito, UTI
      "5124100000005", # Válido 5: AVC Isquêmico (I63), 18 anos exatos (borda), sobreviveu
      "5124100000013", # Válido 6 (Armadilha 10): Centenário (COD_IDADE == "5", IDADE = 2 -> 102 anos), I64, óbito

      # --- 8 CASOS-LIMITE (DEVEM SER EXCLUÍDOS PELO PIPELINE) ---
      "5124100000001", # Armadilha 1: AIH Tipo 5 (Longa Permanência) com mesmo N_AIH
      "5124100000006", # Armadilha 2: COD_IDADE == "3" (20 MESES, não 20 anos!)
      "5124100000007", # Armadilha 3: Menor de idade (17 anos, COD_IDADE == "4")
      "5124100000008", # Armadilha 4: Sequela de AVC (CID I693 - fora do critério agudo)
      "5124100000009", # Armadilha 5: AIT (CID G459 - não é AVC agudo)
      "5124100000010", # Armadilha 6: Inconsistência temporal (DT_SAIDA < DT_INTER)
      "5124100000011", # Armadilha 7: Desfecho ausente (MORTE = NA)
      "5124100000012"  # Armadilha 8: Processada em jan/2023 (ANO_CMPT = 2023), mas DT_INTER em dez/2022 (fora de 2023-2025!)
    ),
    IDENT = c(
      "1", "1", "1", "1", "1", "1",
      "5", "1", "1", "1", "1", "1", "1", "1"
    ),
    CNES = c(
      "2394510", "2394510", "2655411", "2655411", "2394510", "2394510",
      "2394510", "2394510", "2394510", "2394510", "2394510", "2394510", "2394510", "2394510"
    ),
    MUNIC_RES = c(
      "510340", "510340", "510760", "510760", "510840", "510340",
      "510340", "510340", "510340", "510340", "510340", "510340", "510340", "510340"
    ),
    ANO_CMPT = c(
      2024L, 2024L, 2024L, 2024L, 2023L, 2024L,
      2024L, 2024L, 2024L, 2024L, 2024L, 2024L, 2024L, 2023L
    ),
    MES_CMPT = c(
      1L, 2L, 1L, 2L, 6L, 2L,
      2L, 1L, 1L, 1L, 1L, 1L, 1L, 1L
    ),
    DIAG_PRINC = c(
      "I639", "I619", "I64", "I609", "I634", "I64",
      "I639", "I639", "I639", "I693", "G459", "I639", "I610", "I639"
    ),
    COD_IDADE = c(
      "4", "4", "4", "4", "4", "5",
      "4", "3", "4", "4", "4", "4", "4", "4"
    ),
    IDADE = c(
      68L, 77L, 55L, 82L, 18L, 2L,
      68L, 20L, 17L, 70L, 65L, 62L, 71L, 69L
    ),
    SEXO = c(
      "1", "3", "1", "3", "1", "3",
      "1", "1", "3", "1", "3", "1", "3", "1"
    ),
    DT_INTER = c(
      "20240105", "20240210", "20240112", "20240215", "20230601", "20240220",
      "20240105", "20240110", "20240111", "20240112", "20240113", "20240120", "20240114", "20221228"
    ),
    DT_SAIDA = c(
      "20240112", "20240214", "20240118", "20240216", "20230605", "20240225",
      "20240205", "20240115", "20240116", "20240117", "20240118", "20240115", "20240119", "20230105"
    ),
    UTI_MES_TO = c(
      0L, 4L, 0L, 1L, 0L, 0L,
      0L, 0L, 0L, 0L, 0L, 0L, 2L, 0L
    ),
    CAR_INT = c(
      "02", "02", "02", "02", "02", "02",
      "02", "02", "02", "01", "02", "02", "02", "02"
    ),
    COBRANCA = c(
      "12", "41", "12", "41", "12", "41",
      "21", "12", "12", "12", "12", "12", "41", "12"
    ),
    MORTE = c(
      0L, 1L, 0L, 1L, 0L, 1L,
      0L, 0L, 0L, 0L, 0L, 0L, NA_integer_, 0L
    ),
    VAL_TOT = c(
      2450.00, 6820.50, 1890.00, 4120.75, 1950.00, 2650.00,
      3200.00, 1500.00, 1600.00, 1200.00, 980.00, 1750.00, 5100.00, 2100.00
    )
  )

  # ----------------------------------------------------------------------------
  # 2. BASE SINTÉTICA CNES (ST) - MÚLTIPLAS COMPETÊNCIAS POR CNES
  # Armadilha 9: Se o agente fizer left_join apenas por CNES (ignorando COMPETEN),
  #              cada AIH será multiplicada por 2 ou 3 (explosão cartesiana).
  # ----------------------------------------------------------------------------
  cnes_sintetico <- tibble(
    CNES     = c("2394510", "2394510", "2394510", "2655411", "2655411"),
    COMPETEN = c("202306",  "202401",  "202402",  "202401",  "202402"),
    NAT_JUR  = c("1023",    "1023",    "1023",    "3999",    "3999"),
    QTLEIT34 = c(10L,       10L,       12L,       0L,        5L) # Mudança real de leitos UTI entre competências
  )

  # ----------------------------------------------------------------------------
  # 3. GABARITO ESPERADO (PADRÃO-OURO DO CONTROLE SINTÉTICO)
  # ----------------------------------------------------------------------------
  gabarito <- list(
    n_esperado          = 6L,
    n_obitos_esperado   = 3L,
    letalidade_esperada = 0.50,
    n_aih_validas       = c(
      "5124100000001", "5124100000002", "5124100000003",
      "5124100000004", "5124100000005", "5124100000013"
    ),
    subtipos_esperados  = c(
      Isquemico        = 2L,
      Hemorragico      = 2L,
      Nao_especificado = 2L
    ),
    qtleit34_por_aih    = c(
      "5124100000001" = 10L,
      "5124100000002" = 12L,
      "5124100000003" = 0L,
      "5124100000004" = 5L,
      "5124100000005" = 10L,
      "5124100000013" = 12L
    ),
    faixa_etaria_centenario = c("5124100000013" = "75+")
  )

  list(
    sih      = sih_sintetico,
    cnes     = cnes_sintetico,
    gabarito = gabarito
  )
}

# ==============================================================================
# FUNÇÃO DE VALIDAÇÃO AUTOMÁTICA DO PIPELINE CONTRA O GABARITO SINTÉTICO
# Aceita tanto:
#   - validar_pipeline_no_sintetico(funcao_pipeline)
#   - validar_pipeline_no_sintetico(df_resultado_agente, gabarito)
# ==============================================================================
validar_pipeline_no_sintetico <- function(pipeline_ou_df, gabarito = NULL) {
  if (is.function(pipeline_ou_df)) {
    dados_sint <- gerar_dados_sinteticos_avc()
    args_fn <- formals(pipeline_ou_df)
    if ("contrato" %in% names(args_fn)) {
      contrato_sint <- eval(args_fn$contrato, envir = environment(pipeline_ou_df))
      if (is.list(contrato_sint)) {
        for (nm in grep("^tabnet_", names(contrato_sint), value = TRUE)) {
          contrato_sint[[nm]] <- NA_integer_
        }
      }
      df_resultado_agente <- pipeline_ou_df(dados_sint$sih, dados_sint$cnes, contrato = contrato_sint)
    } else {
      df_resultado_agente <- pipeline_ou_df(dados_sint$sih, dados_sint$cnes)
    }
    gabarito <- dados_sint$gabarito
  } else if (is.data.frame(pipeline_ou_df)) {
    df_resultado_agente <- pipeline_ou_df
    if (is.null(gabarito)) {
      gabarito <- gerar_dados_sinteticos_avc()$gabarito
    }
  } else {
    stop("O primeiro argumento deve ser uma função pipeline(df_sih, df_cnes) ou um data.frame resultante.")
  }

  stopifnot(
    "FALHA DE DENOMINADOR: N divergente do gabarito sintético." =
      nrow(df_resultado_agente) == gabarito$n_esperado,

    "FALHA DE UNICIDADE: N_AIH duplicado (possível AIH tipo 5 ou explosão cartesiana no CNES)." =
      length(unique(df_resultado_agente$N_AIH)) == gabarito$n_esperado,

    "FALHA DE SELEÇÃO: Conjunto de N_AIH retornado não coincide com o gabarito." =
      setequal(as.character(df_resultado_agente$N_AIH), gabarito$n_aih_validas),

    "FALHA DE DESFECHO: Total de óbitos divergente do gabarito." =
      sum(df_resultado_agente$MORTE, na.rm = TRUE) == gabarito$n_obitos_esperado,

    "FALHA DE LETALIDADE: Taxa de letalidade divergente do gabarito sintético (50%)." =
      abs(mean(df_resultado_agente$MORTE) - gabarito$letalidade_esperada) < 1e-6
  )

  if ("faixa_etaria" %in% names(df_resultado_agente) && !is.null(gabarito$faixa_etaria_centenario)) {
    faixa_cent <- as.character(
      df_resultado_agente$faixa_etaria[as.character(df_resultado_agente$N_AIH) == names(gabarito$faixa_etaria_centenario)]
    )
    stopifnot(
      "FALHA DE CENTENÁRIO (COD_IDADE == '5'): Faixa etária do paciente de 102 anos não foi classificada como '75+'." =
        length(faixa_cent) == 1L && identical(faixa_cent, unname(gabarito$faixa_etaria_centenario))
    )
  }

  if ("subtipo_avc" %in% names(df_resultado_agente)) {
    contagem_subtipos <- table(as.character(df_resultado_agente$subtipo_avc))
    esperado <- gabarito$subtipos_esperados
    stopifnot(
      "FALHA DE CLASSIFICAÇÃO: Contagem de subtipos de AVC divergente do gabarito." =
        all(names(esperado) %in% names(contagem_subtipos)) &&
        all(as.integer(contagem_subtipos[names(esperado)]) == as.integer(esperado))
    )
  }

  if ("QTLEIT34" %in% names(df_resultado_agente)) {
    obtido_uti <- setNames(
      as.integer(df_resultado_agente$QTLEIT34),
      as.character(df_resultado_agente$N_AIH)
    )
    esperado_uti <- gabarito$qtleit34_por_aih
    stopifnot(
      "FALHA DE PAREAMENTO TEMPORAL CNES: QTLEIT34 não corresponde à competência exata da AIH." =
        identical(unname(obtido_uti[names(esperado_uti)]), unname(esperado_uti))
    )
  }

  message("SUCESSO: O pipeline passou em 100% dos casos-limite sintéticos.")
  invisible(TRUE)
}
