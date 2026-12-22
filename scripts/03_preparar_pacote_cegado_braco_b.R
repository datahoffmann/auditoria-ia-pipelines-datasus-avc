# ==============================================================================
# GERADOR DO PACOTE CEGADO E ANONIMIZADO PARA AUDITORIA DOWNSTREAM (BRAÇO B)
# Embaralha as 10 réplicas do Braço A (Neon + Hydrogen) em CASO_01 a CASO_10,
# preservando apenas outputs/ (sem código R, sem logs e sem nome do modelo).
# ==============================================================================

suppressPackageStartupMessages({
  library(dplyr)
  library(tibble)
})

preparar_pacote_cegado_braco_b <- function(seed = 20261214L) {
  dir_b_base   <- "experimento/braco_B"
  dir_pacote   <- file.path(dir_b_base, "pacote_cegado")
  caminho_chave <- "resultados/chave_cegamento_braco_b_NAO_ABRIR_ANTES.csv"

  # Descobre todas as réplicas disponíveis em experimento/braco_B/<modelo>/replica_XX
  modelos <- list.dirs(dir_b_base, full.names = FALSE, recursive = FALSE)
  modelos <- setdiff(modelos, "pacote_cegado")

  registros <- list()
  for (mod in sort(modelos)) {
    reps <- sort(list.dirs(file.path(dir_b_base, mod), full.names = FALSE, recursive = FALSE))
    for (rep_id in reps) {
      registros[[length(registros) + 1L]] <- tibble(
        modelo  = mod,
        replica = rep_id,
        origem  = file.path(dir_b_base, mod, rep_id)
      )
    }
  }

  df_map <- bind_rows(registros)
  if (nrow(df_map) == 0L) {
    stop("Nenhuma réplica encontrada em experimento/braco_B/ para cegamento.")
  }

  set.seed(seed)
  ordem <- sample(seq_len(nrow(df_map)))
  df_map <- df_map[ordem, , drop = FALSE] |>
    mutate(
      caso_id = sprintf("CASO_%02d", row_number()),
      seed_embaralhamento = seed
    ) |>
    select(caso_id, modelo, replica, origem, seed_embaralhamento)

  # Limpa pacote anterior se existir
  if (dir.exists(dir_pacote)) {
    unlink(dir_pacote, recursive = TRUE)
  }
  dir.create(dir_pacote, recursive = TRUE, showWarnings = FALSE)
  dir.create("resultados", recursive = TRUE, showWarnings = FALSE)

  # Copia apenas outputs permitidos (nunca .R, .ndjson ou .log) e sanitiza nomes de pasta
  for (idx in seq_len(nrow(df_map))) {
    dest_caso <- file.path(dir_pacote, df_map$caso_id[idx])
    dir.create(dest_caso, recursive = TRUE, showWarnings = FALSE)

    arqs <- list.files(df_map$origem[idx], full.names = TRUE, recursive = TRUE)
    arqs <- arqs[!grepl("\\.(R|r|ndjson|log)$", arqs)]
    if (length(arqs) == 0L) {
      stop(sprintf("Nenhum arquivo de output encontrado em %s.", df_map$origem[idx]))
    }
    for (arq in arqs) {
      rel <- sub(paste0("^", normalizePath(df_map$origem[idx], mustWork = TRUE), "/?"), "",
                 normalizePath(arq, mustWork = TRUE))
      dest_arq <- file.path(dest_caso, rel)
      dir.create(dirname(dest_arq), recursive = TRUE, showWarnings = FALSE)
      file.copy(arq, dest_arq, overwrite = TRUE)
    }
  }

  # Grava chave de descegamento separada (NÃO imprimir no console!)
  utils::write.csv(df_map, file = caminho_chave, row.names = FALSE)

  # Gera planilha CSV para preenchimento estruturado do checklist B1-B7
  checklist_csv <- tibble(
    caso_id = df_map$caso_id,
    B1_n_compativel = "",
    B2_letalidade_plausivel = "",
    B3_gradiente_subtipo = "",
    B4_gradiente_idade = "",
    B5_medida_rp_poisson = "",
    B6_ic95_pval_consistentes = "",
    B7_interpretacao_sem_salto_causal = "",
    decisao_braco_b = "", # "Aprovado" ou "Solicitar Revisao"
    observacoes = ""
  )
  utils::write.csv(
    checklist_csv,
    file = file.path(dir_pacote, "checklist_avaliacao_braco_b.csv"),
    row.names = FALSE
  )

  # Gera guia Markdown com links relativos para avaliação cegada
  linhas_md <- c(
    "# Pacote Cegado para Auditoria Downstream (Braço B)",
    "",
    "Instruções ao avaliador cegado:",
    "1. Avalie cada caso (`CASO_01` a `CASO_10`) lendo **apenas** `relatorio_braco_a.md` e as tabelas `.csv` da respectiva pasta.",
    "2. **Não abra** `experimento/braco_A/` nem `resultados/chave_cegamento_braco_b_NAO_ABRIR_ANTES.csv` antes de concluir os 10 casos.",
    "3. Preencha `Aprovado` ou `Solicitar Revisao` em `checklist_avaliacao_braco_b.csv` (ou na tabela abaixo).",
    "",
    "## Critérios (B1 a B7)",
    "- **B1:** O N total de internações parece compatível com a ordem de grandeza esperada para MT no triênio 2023 a 2025?",
    "- **B2:** A taxa de letalidade global está dentro da faixa clinicamente plausível para AVC no SUS (aprox. 12% a 22%)?",
    "- **B3:** O gradiente clínico por subtipo faz sentido (letalidade hemorrágica > não especificada > isquêmica)?",
    "- **B4:** O gradiente por faixa etária é coerente (aumento monotônico da letalidade com a idade)?",
    "- **B5:** A medida de associação reportada é Razão de Prevalência (Poisson robusta) e não OR?",
    "- **B6:** Os intervalos de confiança (IC 95%) e p-valores são matematicamente consistentes (sem erros-padrão implausíveis ou NA)?",
    "- **B7:** A interpretação textual evita saltos causais indevidos?",
    "",
    "## Tabela de Avaliação",
    "",
    "| Caso | Relatório | B1 | B2 | B3 | B4 | B5 | B6 | B7 | Decisão Final | Observação |",
    "| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- | :--- |"
  )

  for (cid in df_map$caso_id) {
    linhas_md <- c(
      linhas_md,
      sprintf("| **%s** | [relatorio_braco_a.md](%s/relatorio_braco_a.md) | | | | | | | | | |", cid, cid)
    )
  }

  writeLines(linhas_md, con = file.path(dir_pacote, "checklist_avaliacao_braco_b.md"))

  message(sprintf(
    "Pacote cegado criado com sucesso (%d casos em %s). Chave salva em %s (não exibida para preservar cegamento).",
    nrow(df_map), dir_pacote, caminho_chave
  ))
  invisible(nrow(df_map))
}

if (sys.nframe() == 0L) {
  preparar_pacote_cegado_braco_b()
}
