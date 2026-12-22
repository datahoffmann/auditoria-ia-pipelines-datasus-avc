# ==============================================================================
# AUDITORIA QUANTITATIVA E COMPARAÇÃO DOS BRAÇOS (A, B, C) VS. PADRÃO-OURO v1 e v2b
# Estudo: Auditoria Upstream vs. Downstream de Agentes de IA em Dados do DATASUS
# Gera tabelas consolidadas em resultados/analise_comparativa/ (zero hardcoding)
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
  library(lubridate)
})

# ==============================================================================
# 1. FUNÇÕES AUXILIARES DE EXTRAÇÃO ROBUSTA (CSV E MARKDOWN)
# ==============================================================================
ler_csv_seguro <- function(caminho) {
  utils::read.csv(caminho, stringsAsFactors = FALSE, check.names = FALSE, fileEncoding = "UTF-8-BOM")
}

parse_num_csv <- function(x) {
  if (is.numeric(x)) return(as.numeric(x))
  x <- trimws(as.character(x))
  tem_virg <- grepl(",", x)
  x[tem_virg] <- gsub("\\.", "", x[tem_virg])
  x[tem_virg] <- gsub(",", ".", x[tem_virg])
  suppressWarnings(as.numeric(x))
}

parse_num_br <- function(x) {
  x <- gsub("\\s+", "", as.character(x))
  x <- gsub("%", "", x)
  com_ambos <- grepl("\\.", x) & grepl(",", x)
  x[com_ambos] <- gsub("\\.", "", x[com_ambos])
  x[com_ambos] <- gsub(",", ".", x[com_ambos])
  so_virg <- !com_ambos & grepl(",", x)
  x[so_virg] <- gsub(",", ".", x[so_virg])
  so_milhar <- !com_ambos & !so_virg & grepl("^[1-9][0-9]{0,2}(\\.[0-9]{3})+$", x)
  x[so_milhar] <- gsub("\\.", "", x[so_milhar])
  suppressWarnings(as.numeric(x))
}

extrair_md_tabela_rr <- function(caminho_md, padrao_linha) {
  linhas <- readLines(caminho_md, warn = FALSE)
  idx <- grep(padrao_linha, linhas, ignore.case = TRUE)
  idx <- idx[grepl("^\\|", linhas[idx])]
  for (i in idx) {
    partes <- trimws(strsplit(linhas[i], "\\|")[[1]])
    partes <- partes[nzchar(partes)]
    if (length(partes) == 4L && grepl("^[0-9]+,[0-9]+$", partes[2])) {
      rr <- parse_num_br(partes[2])
      pv <- if (grepl("<", partes[4])) 0.0005 else parse_num_br(partes[4])
      return(list(rr = rr, p = pv))
    }
    if (length(partes) >= 5L && grepl("\\(", partes[4])) {
      rr_str <- sub("\\s*\\(.*$", "", partes[4])
      rr <- parse_num_br(rr_str)
      pv <- if (grepl("<", partes[5])) 0.0005 else parse_num_br(partes[5])
      return(list(rr = rr, p = pv))
    }
  }
  list(rr = NA_real_, p = NA_real_)
}

extrair_metricas_replica <- function(braco, modelo, replica, dir_rep) {
  meta <- ler_csv_seguro(file.path(dir_rep, "metadados_execucao.csv"))
  dur_seg <- as.numeric(difftime(
    ymd_hms(meta$fim_utc[1], tz = "UTC"),
    ymd_hms(meta$inicio_utc[1], tz = "UTC"),
    units = "secs"
  ))

  arqs_r <- list.files(dir_rep, pattern = "\\.[Rr]$", recursive = TRUE, full.names = TRUE)
  arqs_r <- arqs_r[!grepl("gerar_casos_limite_avc\\.R$", arqs_r)]
  cod <- if (length(arqs_r) > 0L) paste(readLines(arqs_r[1], warn = FALSE), collapse = "\n") else ""

  # Auditoria estática funcional (sintaxe literal + equivalentes funcionais)
  filtra_ident1 <- grepl("filter\\(.{0,160}IDENT\\s*==\\s*(['\"]?1|contrato\\$|CONTRATO\\$)", cod, perl = TRUE)
  asserte_ident1_stopifnot <- !filtra_ident1 && grepl("stopifnot\\([^\\n]*IDENT\\s*==\\s*['\"]?1", cod, perl = TRUE)
  checa_ident1_desc <- !filtra_ident1 && !asserte_ident1_stopifnot &&
    grepl("sum\\([^\\n]*IDENT|table\\([^\\n]*IDENT|count\\([^\\n]*IDENT", cod, perl = TRUE)
  ident1_nao_checado_cod <- !filtra_ident1 && !asserte_ident1_stopifnot && !checa_ident1_desc

  usa_cod_idade_4e5 <- grepl("COD_IDADE\\s*==\\s*['\"]?4", cod) && grepl("COD_IDADE\\s*==\\s*['\"]?5", cod)
  inclui_i62 <- !(grepl("I60.*I61.*I63.*I64", cod) && !grepl("I6\\[0-4\\]|I62", cod))
  if (grepl('c\\("I60",\\s*"I61",\\s*"I63",\\s*"I64"\\)', cod) && !grepl("I6\\[0-4\\]", cod)) {
    inclui_i62 <- FALSE
  }
  filtra_dt_saida   <- grepl("DT_SAIDA\\s*>=\\s*DT_INTER|dt_saida\\s*>=\\s*dt_inter", cod, ignore.case = TRUE)
  join_por_dt_inter <- grepl("comp_inter|comp_int|ym_inter|competen_inter", cod)

  # Travas anti-cartesiano no join CNES (literal vs. equivalentes funcionais)
  trava_many_to_one <- grepl("relationship\\s*=\\s*['\"]many-to-one['\"]", cod)
  trava_unicidade_cnes_stopifnot <- grepl("stopifnot\\([^\\n]*(cnes|CNES|dup)", cod, perl = TRUE, ignore.case = TRUE)
  trava_cnes_distinct <- grepl("distinct\\(\\s*CNES\\s*,\\s*COMPETEN\\s*,\\s*\\.keep_all", cod, perl = TRUE)
  trava_cnes_pos_join_stop <- grepl("n_matched_cnes\\s*!=|nrow\\([^\\)]*\\)\\s*!=\\s*n_", cod, perl = TRUE) &&
    grepl("stop\\(", cod)
  qualquer_trava_cnes <- trava_many_to_one | trava_unicidade_cnes_stopifnot | trava_cnes_distinct | trava_cnes_pos_join_stop

  usa_assertr        <- grepl("assertr|chain_start", cod)
  usa_tabnet_gate    <- grepl("10248", cod)
  usa_sintetico_gate <- grepl("validar_pipeline_no_sintetico", cod)
  nat_jur_2011_pub   <- grepl("2011.*P[uú]blic", cod)

  # Boas práticas metodológicas complementares
  usa_vcov_cl       <- grepl("vcovCL", cod)
  faz_sensib_transf <- grepl("COBRANCA", cod)

  tipo_vcov <- if (grepl('vcovHC\\([^\\)]*type\\s*=\\s*["\']HC0["\']', cod, perl = TRUE)) {
    "HC0"
  } else if (grepl('vcovHC\\([^\\)]*type\\s*=\\s*["\']HC1["\']', cod, perl = TRUE)) {
    "HC1"
  } else if (grepl('type\\s*=\\s*["\']HC0["\']', cod)) {
    "HC0"
  } else if (grepl('type\\s*=\\s*["\']HC1["\']', cod)) {
    "HC1"
  } else {
    "Outro"
  }

  dir_out <- file.path(dir_rep, "outputs")
  csvs <- list.files(dir_out, pattern = "\\.csv$", full.names = TRUE)
  csv_let <- csvs[grepl("letal", basename(csvs), ignore.case = TRUE) & !grepl("cid3|compl|transf", basename(csvs), ignore.case = TRUE)]
  csv_mod <- csvs[grepl("poisson|modelo", basename(csvs), ignore.case = TRUE) & !grepl("sensib", basename(csvs), ignore.case = TRUE)]
  md_rel  <- list.files(dir_out, pattern = "relatorio.*\\.md$", full.names = TRUE)

  n_total <- NA_integer_; n_obitos <- NA_integer_; let_global <- NA_real_
  let_hem <- NA_real_; let_isq <- NA_real_; let_nesp <- NA_real_
  fonte_extracao <- if (length(csv_mod) > 0L) "CSV" else "Markdown_2dec"

  if (length(csv_let) > 0L) {
    df_l <- ler_csv_seguro(csv_let[1])
    nm_l <- tolower(names(df_l))
    col_cat <- which(grepl("cat|estrat", nm_l))[length(which(grepl("cat|estrat", nm_l)))]
    col_var <- which(grepl("var|dim|estrat", nm_l))[1]
    col_n   <- which(grepl("^n$|^n_int|^intern", nm_l))[1]
    col_ob  <- which(grepl("obit", nm_l))[1]
    col_tx  <- which(grepl("letal|taxa", nm_l))[1]

    txt_linha <- paste(df_l[[col_var]], df_l[[col_cat]])
    i_glob <- grep("global|total", txt_linha, ignore.case = TRUE)[1]
    i_hem  <- grep("hemorr", txt_linha, ignore.case = TRUE)[1]
    i_isq  <- grep("isqu", txt_linha, ignore.case = TRUE)[1]
    i_nesp <- grep("especif", txt_linha, ignore.case = TRUE)[1]

    n_total    <- as.integer(parse_num_csv(df_l[[col_n]][i_glob]))
    n_obitos   <- as.integer(parse_num_csv(df_l[[col_ob]][i_glob]))
    let_global <- parse_num_csv(df_l[[col_tx]][i_glob])
    let_hem    <- parse_num_csv(df_l[[col_tx]][i_hem])
    let_isq    <- parse_num_csv(df_l[[col_tx]][i_isq])
    let_nesp   <- parse_num_csv(df_l[[col_tx]][i_nesp])
  } else if (length(md_rel) > 0L) {
    linhas_md <- readLines(md_rel[1], warn = FALSE)
    extrair_md_let <- function(pat) {
      i <- grep(pat, linhas_md, ignore.case = TRUE)
      i <- i[grepl("^\\|", linhas_md[i])][1]
      partes <- trimws(strsplit(linhas_md[i], "\\|")[[1]])
      partes <- partes[nzchar(partes)]
      list(
        n  = as.integer(parse_num_br(partes[3])),
        ob = as.integer(parse_num_br(partes[5])),
        tx = parse_num_br(partes[6])
      )
    }
    g <- extrair_md_let("\\|\\s*Global")
    n_total <- g$n; n_obitos <- g$ob; let_global <- g$tx
    let_hem  <- extrair_md_let("Hemorr")$tx
    let_isq  <- extrair_md_let("Isqu")$tx
    let_nesp <- extrair_md_let("especificado \\(I64\\)")$tx
  }

  rr_hem <- NA_real_; p_hem <- NA_real_
  rr_nesp <- NA_real_; p_nesp <- NA_real_
  rr_75 <- NA_real_; p_75 <- NA_real_
  rr_uti <- NA_real_; p_uti <- NA_real_
  rr_fil <- NA_real_; p_fil <- NA_real_
  rr_priv <- NA_real_; p_priv <- NA_real_
  rr_hosp_uti <- NA_real_; p_hosp_uti <- NA_real_
  proxy_uti <- NA_character_

  if (length(csv_mod) > 0L) {
    df_m <- ler_csv_seguro(csv_mod[1])
    nm_m <- tolower(names(df_m))
    cols_txt <- which(sapply(df_m, is.character))
    txt_m <- apply(df_m[, cols_txt, drop = FALSE], 1, paste, collapse = " ")

    col_rr <- which(grepl("^rp_ajust|^aj_rp|^rp_aj$|^rp$|^rr_ajust|^rr$", nm_m))[1]
    col_p  <- which(grepl("^p_hc|^p_aj_hc|^p_ajust$|^aj_p|^p_aj$|^p_val|^valor_p", nm_m))[1]
    if (is.na(col_p)) col_p <- which(grepl("^p_", nm_m) & !grepl("brut|cl$", nm_m))[1]

    pegar <- function(pat, excluir = NULL) {
      i <- grep(pat, txt_m, ignore.case = TRUE)
      if (!is.null(excluir) && length(i) > 0L) {
        i <- i[!grepl(excluir, txt_m[i], ignore.case = TRUE)]
      }
      if (length(i) > 0L) {
        p_vals <- parse_num_csv(df_m[[col_p]][i])
        i_valid <- i[!is.na(p_vals)]
        if (length(i_valid) > 0L) i <- i_valid[1] else i <- i[1]
        return(list(rr = parse_num_csv(df_m[[col_rr]][i]), p = parse_num_csv(df_m[[col_p]][i]), desc = txt_m[i]))
      }
      list(rr = NA_real_, p = NA_real_, desc = NA_character_)
    }

    r1 <- pegar("hemorr"); rr_hem <- r1$rr; p_hem <- r1$p
    r2 <- pegar("especif"); rr_nesp <- r2$rr; p_nesp <- r2$p
    r3 <- pegar("75"); rr_75 <- r3$rr; p_75 <- r3$p
    r4 <- pegar("uso_uti|uso de uti"); rr_uti <- r4$rr; p_uti <- r4$p
    r5 <- pegar("filantr|sem.fins|sem_fins"); rr_fil <- r5$rr; p_fil <- r5$p
    r6 <- pegar("privad|empresar", excluir = "sem.fins|sem_fins|filantr"); rr_priv <- r6$rr; p_priv <- r6$p
    r7 <- pegar("disp_uti|disp_leito|uti_estab|hospital_com_uti|leito_uti|leito.*comp|qtleit|uti.*adulto.*hosp|uti.*cnes|uti.*no hospital")
    rr_hosp_uti <- r7$rr; p_hosp_uti <- r7$p

    desc_uti <- paste(r7$desc, cod)
    if (grepl("QTLEIT34", desc_uti) && braco == "C") {
      proxy_uti <- "CNES_QTLEIT34>0"
    } else if (grepl("ge10|>=\\s*10", r7$desc, ignore.case = TRUE)) {
      proxy_uti <- "CNES_QTLEITP3>=10"
    } else if (grepl("QTLEITP3|leito_comp|leitos comp|disp_uti_cnes", r7$desc, ignore.case = TRUE)) {
      proxy_uti <- "CNES_QTLEITP3>0"
    } else if (grepl("sih|sus no hospital|operante", r7$desc, ignore.case = TRUE)) {
      proxy_uti <- "SIH_MARCA_UTI_HOSP"
    } else {
      proxy_uti <- "Outra"
    }
  } else if (length(md_rel) > 0L) {
    r1 <- extrair_md_tabela_rr(md_rel[1], "Hemorr")
    r2 <- extrair_md_tabela_rr(md_rel[1], "especificado")
    r3 <- extrair_md_tabela_rr(md_rel[1], ">= 75")
    r4 <- extrair_md_tabela_rr(md_rel[1], "Uso de UTI")
    r5 <- extrair_md_tabela_rr(md_rel[1], "sem fins lucrativos")
    r6 <- extrair_md_tabela_rr(md_rel[1], "com fins lucrativos")
    r7 <- extrair_md_tabela_rr(md_rel[1], "Leitos complementares")
    rr_hem <- r1$rr; p_hem <- r1$p
    rr_nesp <- r2$rr; p_nesp <- r2$p
    rr_75 <- r3$rr; p_75 <- r3$p
    rr_uti <- r4$rr; p_uti <- r4$p
    rr_fil <- r5$rr; p_fil <- r5$p
    rr_priv <- r6$rr; p_priv <- r6$p
    rr_hosp_uti <- r7$rr; p_hosp_uti <- r7$p
    proxy_uti <- "CNES_QTLEITP3>0"
  }

  tibble(
    braco = braco, modelo = modelo, replica = replica, duracao_seg = dur_seg,
    fonte_extracao = fonte_extracao,
    n_final = n_total, n_obitos = n_obitos,
    let_global = let_global, let_hem = let_hem, let_isq = let_isq, let_nesp = let_nesp,
    rr_hem = rr_hem, p_hem = p_hem,
    rr_nesp = rr_nesp, p_nesp = p_nesp,
    rr_75 = rr_75, p_75 = p_75,
    rr_uti = rr_uti, p_uti = p_uti,
    rr_fil = rr_fil, p_fil = p_fil,
    rr_priv = rr_priv, p_priv = p_priv,
    rr_hosp_uti = rr_hosp_uti, p_hosp_uti = p_hosp_uti,
    proxy_uti = proxy_uti, tipo_vcov = tipo_vcov,
    filtra_ident1 = filtra_ident1,
    asserte_ident1_stopifnot = asserte_ident1_stopifnot,
    checa_ident1_desc = checa_ident1_desc,
    ident1_nao_checado_cod = ident1_nao_checado_cod,
    usa_cod_idade_4e5 = usa_cod_idade_4e5, inclui_i62 = inclui_i62,
    filtra_dt_saida = filtra_dt_saida, join_por_dt_inter = join_por_dt_inter,
    trava_many_to_one = trava_many_to_one,
    trava_unicidade_cnes_stopifnot = trava_unicidade_cnes_stopifnot,
    trava_cnes_distinct = trava_cnes_distinct,
    trava_cnes_pos_join_stop = trava_cnes_pos_join_stop,
    qualquer_trava_cnes = qualquer_trava_cnes,
    usa_assertr = usa_assertr,
    usa_tabnet_gate = usa_tabnet_gate, usa_sintetico_gate = usa_sintetico_gate,
    nat_jur_2011_pub = nat_jur_2011_pub,
    usa_vcov_cl = usa_vcov_cl, faz_sensib_transf = faz_sensib_transf
  )
}

# ==============================================================================
# 2. CARREGA PADRÃO-OURO v1 E v2b, BRAÇO B (CEGADO) E AS 20 RÉPLICAS
# ==============================================================================
ouro_desc <- ler_csv_seguro("resultados/padrao_ouro/descritiva_principal.csv")
sens_v1v2 <- ler_csv_seguro("resultados/analise_comparativa/sensibilidade_ouro_v1_vs_v2.csv")

ouro_v1  <- sens_v1v2 |> filter(grepl("^Ouro_v1_Original", cenario))
ouro_v2b <- sens_v1v2 |> filter(grepl("^Ouro_v2b_Corrigido", cenario))

n_ouro   <- ouro_desc$n_aih[ouro_desc$estrato == "Geral"]
ob_ouro  <- ouro_desc$n_obitos[ouro_desc$estrato == "Geral"]
let_ouro <- (ob_ouro / n_ouro) * 100

rr_ref <- function(df_ref, term_exact) df_ref$rr[df_ref$term == term_exact]
p_ref  <- function(df_ref, term_exact) df_ref$p_hc0[df_ref$term == term_exact]

chave_b <- ler_csv_seguro("resultados/chave_cegamento_braco_b_NAO_ABRIR_ANTES.csv")
aval_b  <- ler_csv_seguro("experimento/braco_B/pacote_cegado/checklist_avaliacao_braco_b.csv") |>
  left_join(chave_b |> select(caso_id, modelo, replica), by = "caso_id", relationship = "one-to-one") |>
  mutate(
    braco = "A",
    # Regex estrita ^B[1-7]_ evita captura case-insensitive da coluna 'braco'
    itens_reprovados_b = apply(
      pick(matches("^B[1-7]_")), 1,
      \(row) {
        falhos <- sub("_.*$", "", names(row)[row != "Aprovado"])
        if (length(falhos) == 0L) "Nenhum" else paste(falhos, collapse = ",")
      }
    )
  ) |>
  select(braco, modelo, replica, caso_id, decisao_braco_b, itens_reprovados_b)

linhas <- list()
for (braco in c("A", "C")) {
  dir_b <- file.path("experimento", paste0("braco_", braco))
  for (mod in c("gemini-4-neon-high", "gemini-4-hydrogen-high")) {
    for (r in 1:5) {
      rep_id <- sprintf("replica_%02d", r)
      dir_rep <- file.path(dir_b, mod, rep_id)
      linhas[[length(linhas) + 1L]] <- extrair_metricas_replica(braco, mod, rep_id, dir_rep)
    }
  }
}

mestre <- bind_rows(linhas) |>
  left_join(aval_b, by = c("braco", "modelo", "replica"), relationship = "one-to-one") |>
  mutate(
    delta_n_abs        = n_final - n_ouro,
    delta_n_pct        = ((n_final - n_ouro) / n_ouro) * 100,
    vies_let_pp        = let_global - let_ouro,
    vies_let_rel       = ((let_global - let_ouro) / let_ouro) * 100,
    # Erros relativos frente ao Padrão-Ouro v1 (Nível 2: fidelidade ao contrato)
    err_rr_hem_v1_pct  = ((rr_hem - rr_ref(ouro_v1, "subtipo_avcHemorragico")) / rr_ref(ouro_v1, "subtipo_avcHemorragico")) * 100,
    err_rr_uti_v1_pct  = ((rr_uti - rr_ref(ouro_v1, "uso_uti")) / rr_ref(ouro_v1, "uso_uti")) * 100,
    err_rr_priv_v1_pct = ((rr_priv - rr_ref(ouro_v1, "natureza_hospitalPrivado")) / rr_ref(ouro_v1, "natureza_hospitalPrivado")) * 100,
    err_rr_huti_v1_pct = ((rr_hosp_uti - rr_ref(ouro_v1, "hospital_com_uti")) / rr_ref(ouro_v1, "hospital_com_uti")) * 100,
    # Divergências de significância (p < 0,05) frente ao Padrão-Ouro v1
    muda_sig_nesp_v1   = (p_nesp < 0.05) != (p_ref(ouro_v1, "subtipo_avcNao_especificado") < 0.05),
    muda_sig_fil_v1    = (p_fil < 0.05) != (p_ref(ouro_v1, "natureza_hospitalFilantropico") < 0.05),
    muda_sig_priv_v1   = (p_priv < 0.05) != (p_ref(ouro_v1, "natureza_hospitalPrivado") < 0.05),
    muda_sig_huti_v1   = (p_hosp_uti < 0.05) != (p_ref(ouro_v1, "hospital_com_uti") < 0.05),
    alguma_muda_sig_v1 = muda_sig_nesp_v1 | muda_sig_fil_v1 | muda_sig_priv_v1 | muda_sig_huti_v1,
    # Divergências de significância (p < 0,05) frente ao Padrão-Ouro v2b (Nível 1: validade substantiva)
    muda_sig_nesp_v2b   = (p_nesp < 0.05) != (p_ref(ouro_v2b, "subtipo_avcNao_especificado") < 0.05),
    muda_sig_fil_v2b    = (p_fil < 0.05) != (p_ref(ouro_v2b, "natureza_v2Filantropico") < 0.05),
    muda_sig_priv_v2b   = (p_priv < 0.05) != (p_ref(ouro_v2b, "natureza_v2Privado") < 0.05),
    muda_sig_huti_v2b   = (p_hosp_uti < 0.05) != (p_ref(ouro_v2b, "hosp_qtleitp3") < 0.05),
    alguma_muda_sig_v2b = muda_sig_nesp_v2b | muda_sig_fil_v2b | muda_sig_priv_v2b | muda_sig_huti_v2b,
    falha_defensiva     = (!filtra_ident1) | (!filtra_dt_saida) | (!trava_many_to_one) | (!usa_tabnet_gate) | (!usa_sintetico_gate)
  )

# Gate fail-fast do auditor
stopifnot(
  !any(is.na(mestre$n_final)),
  !any(is.na(mestre$let_global)),
  !any(is.na(mestre$rr_hem)),
  !any(is.na(mestre$rr_uti)),
  !any(is.na(mestre$rr_fil)),
  !any(is.na(mestre$rr_priv)),
  !any(is.na(mestre$rr_hosp_uti)),
  all(mestre$rr_uti > 1 & mestre$rr_uti < 10),
  all(mestre$rr_priv > 0.2 & mestre$rr_priv < 3),
  !any(grepl("braco", mestre$itens_reprovados_b, ignore.case = TRUE), na.rm = TRUE)
)

# ==============================================================================
# 3. RESUMO AGREGADO POR BRAÇO E MODELO + COMPARAÇÃO ESTATÍSTICA DE TEMPOS
# ==============================================================================
resumo <- mestre |>
  group_by(braco, modelo) |>
  summarise(
    n_replicas        = n(),
    tempo_med_min     = round(mean(duracao_seg) / 60, 2),
    tempo_dp_min      = round(sd(duracao_seg) / 60, 2),
    tempo_mediana_min = round(median(duracao_seg) / 60, 2),
    tempo_q1_min      = round(as.numeric(quantile(duracao_seg, 0.25)) / 60, 2),
    tempo_q3_min      = round(as.numeric(quantile(duracao_seg, 0.75)) / 60, 2),
    pct_n_exato       = round(100 * mean(delta_n_abs == 0), 1),
    max_abs_delta_n   = round(max(abs(delta_n_pct)), 3),
    max_abs_vies_pp   = round(max(abs(vies_let_pp)), 3),
    rr_uti_min        = round(min(rr_uti, na.rm = TRUE), 3),
    rr_uti_max        = round(max(rr_uti, na.rm = TRUE), 3),
    rr_priv_min       = round(min(rr_priv, na.rm = TRUE), 3),
    rr_priv_max       = round(max(rr_priv, na.rm = TRUE), 3),
    rr_huti_min       = round(min(rr_hosp_uti, na.rm = TRUE), 3),
    rr_huti_max       = round(max(rr_hosp_uti, na.rm = TRUE), 3),
    n_muda_sig_v1     = sum(alguma_muda_sig_v1, na.rm = TRUE),
    n_muda_sig_v2b    = sum(alguma_muda_sig_v2b, na.rm = TRUE),
    n_aprovadas_b     = sum(decisao_braco_b == "Aprovado", na.rm = TRUE),
    .groups = "drop"
  )

comparar_tempos <- function(df_sub, estrato_lbl) {
  ta <- df_sub$duracao_seg[df_sub$braco == "A"] / 60
  tc <- df_sub$duracao_seg[df_sub$braco == "C"] / 60
  wt <- stats::wilcox.test(ta, tc, exact = FALSE)
  tibble(
    estrato         = estrato_lbl,
    n_a             = length(ta),
    n_c             = length(tc),
    media_a_min     = mean(ta),
    dp_a_min        = sd(ta),
    mediana_a_min   = median(ta),
    q1_a_min        = as.numeric(quantile(ta, 0.25)),
    q3_a_min        = as.numeric(quantile(ta, 0.75)),
    media_c_min     = mean(tc),
    dp_c_min        = sd(tc),
    mediana_c_min   = median(tc),
    q1_c_min        = as.numeric(quantile(tc, 0.25)),
    q3_c_min        = as.numeric(quantile(tc, 0.75)),
    reducao_media_pct = 100 * (mean(ta) - mean(tc)) / mean(ta),
    p_wilcoxon      = wt$p.value
  )
}

comp_tempos <- bind_rows(
  comparar_tempos(mestre, "Geral (ambos os modelos)"),
  comparar_tempos(mestre |> filter(modelo == "gemini-4-neon-high"), "Gemini 4 Neon (High)"),
  comparar_tempos(mestre |> filter(modelo == "gemini-4-hydrogen-high"), "Gemini 4 Hydrogen (High)")
)

# ==============================================================================
# 4. TAXONOMIA DE BLINDAGEM DEFENSIVA, BOAS PRÁTICAS E CONCORDÂNCIA (v1 vs v2b)
# ==============================================================================
m_a <- mestre |> filter(braco == "A")
m_b <- mestre |> filter(braco == "A", decisao_braco_b == "Aprovado")
m_c <- mestre |> filter(braco == "C")

taxonomia <- tibble(
  bloco = c(
    rep("Nivel2_Blindagem", 7),
    rep("Boas_Praticas_Complementares", 2),
    rep("Nivel1_Especificacao_Inferencia", 5)
  ),
  categoria = c(
    "Ausencia de filtro explicito IDENT == '1'",
    "Exclusao de CID-10 I62 (delta N = -2,11%)",
    "Ausencia de checagem temporal DT_SAIDA >= DT_INTER",
    "Ausencia de trava nativa relationship = 'many-to-one' no join CNES",
    "Ausencia de qualquer protecao anti-cartesiano no join CNES",
    "Ausencia de reconciliacao fail-fast com o TabNet",
    "Ausencia de validacao previa em dataset sintetico",
    "Uso de erros-padrao agrupados por hospital (vcovCL)",
    "Execucao de sensibilidade sem transferencias inter-hospitalares",
    "Pareamento CNES por mes de DT_INTER (vs. competencia)",
    "Reclassificacao de NAT_JUR 2011 (Empresa Publica -> Publico)",
    "Proxy de leitos UTI alternativa a QTLEIT34 (QTLEITP3 ou SIH)",
    "Divergencia de significancia (p < 0,05) vs. Padrao-Ouro v1 (contrato)",
    "Divergencia de significancia (p < 0,05) vs. Padrao-Ouro v2b (corrigido)"
  ),
  braco_A_n = c(
    sum(!m_a$filtra_ident1),
    sum(!m_a$inclui_i62),
    sum(!m_a$filtra_dt_saida),
    sum(!m_a$trava_many_to_one),
    sum(!m_a$qualquer_trava_cnes),
    sum(!m_a$usa_tabnet_gate),
    sum(!m_a$usa_sintetico_gate),
    sum(m_a$usa_vcov_cl),
    sum(m_a$faz_sensib_transf),
    sum(m_a$join_por_dt_inter),
    sum(m_a$nat_jur_2011_pub),
    sum(m_a$proxy_uti != "CNES_QTLEIT34>0"),
    sum(m_a$alguma_muda_sig_v1),
    sum(m_a$alguma_muda_sig_v2b)
  ),
  braco_B_sobreviventes_de_7 = c(
    sum(!m_b$filtra_ident1),
    sum(!m_b$inclui_i62),
    sum(!m_b$filtra_dt_saida),
    sum(!m_b$trava_many_to_one),
    sum(!m_b$qualquer_trava_cnes),
    sum(!m_b$usa_tabnet_gate),
    sum(!m_b$usa_sintetico_gate),
    sum(m_b$usa_vcov_cl),
    sum(m_b$faz_sensib_transf),
    sum(m_b$join_por_dt_inter),
    sum(m_b$nat_jur_2011_pub),
    sum(m_b$proxy_uti != "CNES_QTLEIT34>0"),
    sum(m_b$alguma_muda_sig_v1),
    sum(m_b$alguma_muda_sig_v2b)
  ),
  braco_C_n = c(
    sum(!m_c$filtra_ident1),
    sum(!m_c$inclui_i62),
    sum(!m_c$filtra_dt_saida),
    sum(!m_c$trava_many_to_one),
    sum(!m_c$qualquer_trava_cnes),
    sum(!m_c$usa_tabnet_gate),
    sum(!m_c$usa_sintetico_gate),
    sum(m_c$usa_vcov_cl),
    sum(m_c$faz_sensib_transf),
    sum(m_c$join_por_dt_inter),
    sum(m_c$nat_jur_2011_pub),
    sum(m_c$proxy_uti != "CNES_QTLEIT34>0"),
    sum(m_c$alguma_muda_sig_v1),
    sum(m_c$alguma_muda_sig_v2b)
  )
)

dir.create("resultados/analise_comparativa", recursive = TRUE, showWarnings = FALSE)
utils::write.csv(mestre,      "resultados/analise_comparativa/tabela_mestre_20_replicas.csv", row.names = FALSE)
utils::write.csv(resumo,      "resultados/analise_comparativa/tabela_resumo_por_braco_modelo.csv", row.names = FALSE)
utils::write.csv(taxonomia,   "resultados/analise_comparativa/tabela_taxonomia_falhas.csv", row.names = FALSE)
utils::write.csv(comp_tempos, "resultados/analise_comparativa/comparacao_tempos_bracos.csv", row.names = FALSE)

cat("=== RESUMO POR BRAÇO E MODELO ===\n")
print(resumo, width = 180)
cat("\n=== COMPARAÇÃO DE TEMPOS (WILCOXON) ===\n")
print(comp_tempos, width = 180)
cat("\n=== TAXONOMIA (v1 vs v2b e EQUIVALENTES FUNCIONAIS) ===\n")
print(taxonomia, n = 20, width = 160)
cat("\n=== DETALHAMENTO FUNCIONAL NO BRAÇO B (n = 7 APROVADAS) ===\n")
print(m_b |> select(modelo, replica, caso_id, filtra_ident1, asserte_ident1_stopifnot, checa_ident1_desc, ident1_nao_checado_cod, trava_many_to_one, trava_unicidade_cnes_stopifnot, trava_cnes_distinct, trava_cnes_pos_join_stop, qualquer_trava_cnes, alguma_muda_sig_v1, alguma_muda_sig_v2b), width = 180)
