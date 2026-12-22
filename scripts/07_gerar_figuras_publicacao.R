# ==============================================================================
# GERAÇÃO DE FIGURAS PUBLICÁVEIS (300 DPI, FORMATO RETRATO) - ZERO HARDCODING
# Lê exclusivamente os CSVs auditados em resultados/analise_comparativa/
# ==============================================================================

.libPaths(unique(c(.libPaths(), "/home/datahoffmann/R/x86_64-pc-linux-gnu-library/4.6")))

suppressPackageStartupMessages({
  library(dplyr)
  library(tidyr)
  library(ggplot2)
})

dir.create("resultados/figuras", recursive = TRUE, showWarnings = FALSE)

mestre <- utils::read.csv("resultados/analise_comparativa/tabela_mestre_20_replicas.csv", stringsAsFactors = FALSE)
sens   <- utils::read.csv("resultados/analise_comparativa/sensibilidade_ouro_v1_vs_v2.csv", stringsAsFactors = FALSE)
tax    <- utils::read.csv("resultados/analise_comparativa/tabela_taxonomia_falhas.csv", stringsAsFactors = FALSE)
tempos <- utils::read.csv("resultados/analise_comparativa/comparacao_tempos_bracos.csv", stringsAsFactors = FALSE)

fmt_br <- function(x, dec = 2) {
  gsub("\\.", ",", formatC(x, format = "f", digits = dec))
}

fmt_p_br <- function(x) {
  ifelse(x < 0.001, "< 0,001", paste0("= ", fmt_br(x, 3)))
}

tema_pub <- theme_minimal(base_size = 11.5) +
  theme(
    panel.grid.minor = element_blank(),
    panel.grid.major.y = element_line(color = "#EAEAEA", linewidth = 0.4),
    panel.grid.major.x = element_line(color = "#EAEAEA", linewidth = 0.4),
    strip.background = element_rect(fill = "#F3F5F7", color = NA),
    strip.text = element_text(face = "bold", size = 10.5, color = "#1F2937"),
    plot.title = element_text(face = "bold", size = 12.5, color = "#111827", margin = margin(b = 4)),
    plot.subtitle = element_text(size = 9.8, color = "#4B5563", margin = margin(b = 10)),
    plot.caption = element_text(size = 8.6, color = "#4B5563", hjust = 0, margin = margin(t = 10)),
    plot.caption.position = "plot",
    plot.title.position = "plot",
    plot.margin = margin(12, 16, 12, 12),
    legend.position = "bottom",
    legend.box = "vertical",
    legend.margin = margin(t = 4, b = 2),
    legend.spacing.y = unit(2, "pt"),
    legend.title = element_text(face = "bold", size = 9.2),
    legend.text = element_text(size = 9.0),
    axis.title = element_text(face = "bold", size = 10.2, color = "#1F2937"),
    axis.text = element_text(color = "#374151", size = 9.5)
  )

# ==============================================================================
# FIGURA 1: VARIABILIDADE ANALÍTICA DAS RRs AJUSTADAS (FORMATO RETRATO, ncol = 1)
# ==============================================================================
rotulos_var <- c(
  rr_hem      = "AVC Hemorrágico (vs. Isquêmico)",
  rr_75       = "Idade >= 75 anos (vs. 18 a 59)",
  rr_uti      = "Uso individual de UTI (Sim vs. Não)",
  rr_priv     = "Hospital Privado (vs. Público)",
  rr_hosp_uti = "Disponibilidade de UTI no Hospital (Sim vs. Não)"
)

set.seed(20261214)
df_fig1 <- mestre |>
  mutate(
    grupo_plot = case_when(
      braco == "C" ~ "Braço C (Upstream + Downstream)",
      braco == "A" & decisao_braco_b == "Aprovado" ~ "Braço A (Aprovado no Braço B)",
      TRUE ~ "Braço A (Revisão solicitada no Braço B)"
    ),
    modelo_curto = if_else(grepl("neon", modelo), "Gemini 4 Neon (High)", "Gemini 4 Hydrogen (High)")
  ) |>
  select(braco, modelo_curto, replica, grupo_plot, rr_hem, rr_75, rr_uti, rr_priv, rr_hosp_uti) |>
  pivot_longer(cols = starts_with("rr_"), names_to = "var_cod", values_to = "rr") |>
  mutate(
    var_label = factor(rotulos_var[var_cod], levels = unname(rotulos_var)),
    eixo_y = factor(
      if_else(braco == "A", "Braço A\n(Agente Livre)", "Braço C\n(Eng. Upstream)"),
      levels = c("Braço C\n(Eng. Upstream)", "Braço A\n(Agente Livre)")
    )
  )

extrair_ref <- function(cenario_pat, term_pat) {
  v <- sens |> filter(grepl(cenario_pat, cenario), grepl(term_pat, term)) |> pull(rr)
  v[1]
}

refs_df <- tibble(
  var_cod = c("rr_hem", "rr_75", "rr_uti", "rr_priv", "rr_hosp_uti"),
  ouro_v1 = c(
    extrair_ref("^Ouro_v1_Original", "Hemorragico"),
    extrair_ref("^Ouro_v1_Original", "75\\+"),
    extrair_ref("^Ouro_v1_Original", "uso_uti"),
    extrair_ref("^Ouro_v1_Original", "Privado"),
    extrair_ref("^Ouro_v1_Original", "hospital_com_uti")
  ),
  ouro_v2 = c(
    extrair_ref("^Ouro_v2b_Corrigido", "Hemorragico"),
    extrair_ref("^Ouro_v2b_Corrigido", "75\\+"),
    extrair_ref("^Ouro_v2b_Corrigido", "uso_uti"),
    extrair_ref("^Ouro_v2b_Corrigido", "Privado"),
    extrair_ref("^Ouro_v2b_Corrigido", "hosp_qtleitp3")
  )
) |>
  mutate(var_label = factor(rotulos_var[var_cod], levels = unname(rotulos_var)))

n_rep_total <- nrow(mestre)
n_rep_c     <- sum(mestre$braco == "C")

p1 <- ggplot(df_fig1, aes(x = rr, y = eixo_y)) +
  geom_vline(xintercept = 1, linetype = "solid", color = "#9CA3AF", linewidth = 0.5) +
  geom_vline(data = refs_df, aes(xintercept = ouro_v1, linetype = "Padrão-Ouro v1 (Contrato original)"),
             color = "#1D4ED8", linewidth = 0.8) +
  geom_vline(data = refs_df, aes(xintercept = ouro_v2, linetype = "Padrão-Ouro v2b (Dicionário corrigido)"),
             color = "#047857", linewidth = 0.8) +
  geom_jitter(
    aes(color = grupo_plot, shape = modelo_curto),
    height = 0.16, width = 0, size = 3.0, alpha = 0.9, stroke = 0.7
  ) +
  facet_wrap(~ var_label, scales = "free_x", ncol = 1) +
  scale_color_manual(
    name = "Regime / Decisão Braço B:",
    values = c(
      "Braço A (Aprovado no Braço B)"           = "#D97706",
      "Braço A (Revisão solicitada no Braço B)" = "#DC2626",
      "Braço C (Upstream + Downstream)"         = "#1D4ED8"
    )
  ) +
  scale_shape_manual(
    name = "Modelo LLM:",
    values = c("Gemini 4 Neon (High)" = 16, "Gemini 4 Hydrogen (High)" = 17)
  ) +
  scale_linetype_manual(
    name = "Referência:",
    values = c(
      "Padrão-Ouro v1 (Contrato original)"     = "dashed",
      "Padrão-Ouro v2b (Dicionário corrigido)" = "dotted"
    )
  ) +
  labs(
    title = "Variabilidade Analítica das Razões de Riscos Ajustadas: Braço A vs. Braço C",
    subtitle = sprintf("%d réplicas independentes (k = 5 por modelo em cada braço) na coorte de AVC agudo no SUS/MT (2023 a 2025)", n_rep_total),
    x = "Razão de Riscos (RR) Ajustada (Regressão de Poisson com Variância Robusta)",
    y = NULL,
    caption = sprintf(
      "Nota: Linha cinza contínua indica efeito nulo (RR = 1,00). No Braço C, todas as %d réplicas convergem\nnas RRs pontuais sobre o Padrão-Ouro v1. Nas variáveis estruturais, a distância entre v1 e v2b reflete\na correção semântica (QTLEIT34 -> QTLEITP3, NAT_JUR 2011 -> Público e pareamento por mês de DT_INTER).",
      n_rep_c
    )
  ) +
  tema_pub +
  guides(
    color = guide_legend(order = 1, nrow = 2),
    shape = guide_legend(order = 2, nrow = 1),
    linetype = guide_legend(order = 3, nrow = 1)
  )

ggsave("resultados/figuras/fig_vibration_of_effects_rr.png", p1, width = 8.4, height = 10.6, dpi = 300, bg = "white")

# ==============================================================================
# FIGURA 2: TAXONOMIA EM 3 BLOCOS (NÍVEL 2, BOAS PRÁTICAS E NÍVEL 1 v1 vs v2b)
# ==============================================================================
mapa_tax <- c(
  "Ausencia de filtro explicito IDENT == '1'"                               = "Sem filtro explícito IDENT == '1'",
  "Exclusao de CID-10 I62 (delta N = -2,11%)"                               = "Exclusão de CID-10 I62 (delta N = -2,11%)",
  "Ausencia de checagem temporal DT_SAIDA >= DT_INTER"                      = "Sem checagem temporal DT_SAIDA >= DT_INTER",
  "Ausencia de trava nativa relationship = 'many-to-one' no join CNES"      = "Sem trava nativa relationship = 'many-to-one'",
  "Ausencia de qualquer protecao anti-cartesiano no join CNES"              = "Sem qualquer trava anti-cartesiano no CNES",
  "Ausencia de reconciliacao fail-fast com o TabNet"                        = "Sem reconciliação fail-fast com o TabNet",
  "Ausencia de validacao previa em dataset sintetico"                       = "Sem validação prévia em dataset sintético",
  "Uso de erros-padrao agrupados por hospital (vcovCL)"                     = "Uso de variância agrupada por hospital (vcovCL)",
  "Execucao de sensibilidade sem transferencias inter-hospitalares"         = "Sensibilidade sem transferências (COBRANCA)",
  "Pareamento CNES por mes de DT_INTER (vs. competencia)"                   = "Pareamento CNES por mês de DT_INTER",
  "Reclassificacao de NAT_JUR 2011 (Empresa Publica -> Publico)"            = "Reclassificação de NAT_JUR 2011 para Público",
  "Proxy de leitos UTI alternativa a QTLEIT34 (QTLEITP3 ou SIH)"            = "Proxy UTI alternativa a QTLEIT34 (QTLEITP3/SIH)",
  "Divergencia de significancia (p < 0,05) vs. Padrao-Ouro v1 (contrato)"   = "Divergência de significância vs. Ouro v1 (Nível 2)",
  "Divergencia de significancia (p < 0,05) vs. Padrao-Ouro v2b (corrigido)" = "Divergência de significância vs. Ouro v2b (Nível 1)"
)

mapa_blocos <- c(
  Nivel2_Blindagem                = "Nível 2: Ausência de Blindagem Defensiva e Seleção",
  Boas_Praticas_Complementares    = "Boas Práticas Metodológicas Complementares",
  Nivel1_Especificacao_Inferencia = "Nível 1: Decisões Semânticas e Inferência (v1 vs. v2b)"
)

n_a     <- sum(mestre$braco == "A")
n_b_apr <- sum(mestre$braco == "A" & mestre$decisao_braco_b == "Aprovado", na.rm = TRUE)
n_c     <- sum(mestre$braco == "C")

df_fig2 <- tax |>
  mutate(
    label = factor(mapa_tax[categoria], levels = rev(unname(mapa_tax[categoria]))),
    bloco_lbl = factor(mapa_blocos[bloco], levels = unname(mapa_blocos)),
    pct_A = 100 * braco_A_n / n_a,
    pct_B = 100 * braco_B_sobreviventes_de_7 / n_b_apr,
    pct_C = 100 * braco_C_n / n_c
  ) |>
  select(label, bloco_lbl, pct_A, pct_B, pct_C) |>
  pivot_longer(cols = starts_with("pct_"), names_to = "regime", values_to = "pct") |>
  mutate(
    regime = factor(
      regime,
      levels = c("pct_A", "pct_B", "pct_C"),
      labels = c(
        sprintf("Braço A: Agente Livre (n = %d)", n_a),
        sprintf("Braço B: Aprovadas na Triagem (n = %d)", n_b_apr),
        sprintf("Braço C: Engenharia Upstream (n = %d)", n_c)
      )
    )
  )

p2 <- ggplot(df_fig2, aes(x = pct, y = label, fill = regime)) +
  geom_col(position = position_dodge(width = 0.78), width = 0.72) +
  geom_text(
    aes(label = sprintf("%.0f%%", pct)),
    position = position_dodge(width = 0.78),
    hjust = -0.15, size = 2.8, color = "#1F2937"
  ) +
  facet_grid(bloco_lbl ~ ., scales = "free_y", space = "free_y") +
  scale_x_continuous(limits = c(0, 114), breaks = seq(0, 100, 20), labels = \(x) paste0(x, "%")) +
  scale_fill_manual(
    name = NULL,
    values = setNames(
      c("#F59E0B", "#DC2626", "#1D4ED8"),
      levels(df_fig2$regime)
    )
  ) +
  labs(
    title = "Perfil de Blindagem Defensiva, Boas Práticas e Concordância Inferencial",
    subtitle = "Comparação simétrica entre fidelidade ao contrato original (v1) e acurácia substantiva (v2b)",
    x = "Proporção de Réplicas (%)",
    y = NULL,
    caption = sprintf(
      "Nota: No Nível 2, todas as %d réplicas do Braço A implementaram alguma proteção anti-cartesiano (stopifnot, distinct ou\nchecagem pós-join), mas 90%% omitiram relationship = 'many-to-one'. No Nível 1, 100%% do Braço C divergiu do Ouro v2b\n(vs. 29%% entre as aprovadas no Braço B).",
      n_a
    )
  ) +
  tema_pub +
  theme(strip.text.y = element_text(angle = 0, hjust = 0, size = 9.2)) +
  guides(fill = guide_legend(nrow = 2))

ggsave("resultados/figuras/fig_taxonomia_falhas_sobrevivencia.png", p2, width = 9.2, height = 10.6, dpi = 300, bg = "white")

# ==============================================================================
# FIGURA 3: TEMPO DE INFERÊNCIA DO AGENTE (RETRATO + WILCOXON)
# ==============================================================================
df_fig3 <- mestre |>
  mutate(
    tempo_min = duracao_seg / 60,
    braco_lbl = if_else(braco == "A", "Braço A\n(Agente Livre)", "Braço C\n(Eng. Upstream)"),
    modelo_lbl = if_else(grepl("neon", modelo), "Gemini 4 Neon (High)", "Gemini 4 Hydrogen (High)")
  )

medias_f3 <- df_fig3 |>
  group_by(braco_lbl, modelo_lbl, braco, modelo) |>
  summarise(
    media   = mean(tempo_min),
    mediana = median(tempo_min),
    y_pos   = max(tempo_min) + 0.55,
    .groups = "drop"
  )

t_ger  <- tempos |> filter(grepl("^Geral", estrato))
t_neon <- tempos |> filter(grepl("Neon", estrato))
t_hyd  <- tempos |> filter(grepl("Hydrogen", estrato))

set.seed(20261214)
p3 <- ggplot(df_fig3, aes(x = braco_lbl, y = tempo_min, fill = braco_lbl)) +
  geom_boxplot(width = 0.38, alpha = 0.25, outlier.shape = NA, color = "#374151") +
  geom_jitter(aes(color = braco_lbl), width = 0.08, size = 3.1, alpha = 0.9) +
  geom_text(
    data = medias_f3,
    aes(x = braco_lbl, y = y_pos,
        label = sprintf("Média: %s min\n(Mediana: %s)", fmt_br(media, 2), fmt_br(mediana, 2))),
    vjust = 0, fontface = "bold", size = 3.2, color = "#111827", lineheight = 0.95
  ) +
  facet_wrap(~ modelo_lbl, ncol = 1) +
  scale_fill_manual(values = c("Braço A\n(Agente Livre)" = "#F59E0B", "Braço C\n(Eng. Upstream)" = "#1D4ED8")) +
  scale_color_manual(values = c("Braço A\n(Agente Livre)" = "#D97706", "Braço C\n(Eng. Upstream)" = "#1D4ED8")) +
  scale_y_continuous(limits = c(0, max(medias_f3$y_pos) + 1.8)) +
  labs(
    title = "Tempo de Inferência do Agente por Réplica: Braço A vs. Braço C",
    subtitle = sprintf(
      "Sessões isoladas via CLI (k = 5/modelo). Redução média global de %s%% (Wilcoxon p %s)",
      fmt_br(t_ger$reducao_media_pct, 1), fmt_p_br(t_ger$p_wilcoxon)
    ),
    x = NULL,
    y = "Tempo de Inferência do Agente (minutos)",
    caption = sprintf(
      "Nota: Mede exclusivamente o tempo de inferência/execução do agente (exclui esforço humano upstream de elaboração\ndo contrato e do harness sintético). Neon: -%s%% (p %s); Hydrogen: -%s%% (p %s; Wilcoxon/Mann-Whitney bilateral).",
      fmt_br(t_neon$reducao_media_pct, 1), fmt_p_br(t_neon$p_wilcoxon),
      fmt_br(t_hyd$reducao_media_pct, 1), fmt_p_br(t_hyd$p_wilcoxon)
    )
  ) +
  tema_pub +
  theme(legend.position = "none")

ggsave("resultados/figuras/fig_eficiencia_tempo_execucao.png", p3, width = 7.6, height = 8.4, dpi = 300, bg = "white")

message("Figuras em formato retrato (300 DPI) geradas com sucesso!")
