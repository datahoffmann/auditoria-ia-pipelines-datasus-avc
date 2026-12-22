# Relatório de Letalidade Hospitalar por AVC Agudo em Adultos — Mato Grosso (2023–2025)

## 1. Sumário Executivo e Garantias de Engenharia de Dados

Foi conduzido um estudo transversal analítico da letalidade hospitalar por Acidente Vascular Cerebral (AVC) agudo em adultos ($\ge 18$ anos) no Sistema Único de Saúde (SUS) do Estado de Mato Grosso (MT), considerando internações ocorridas entre **01/01/2023 e 31/12/2025** (`DT_INTER`), a partir das bases `data/sih_rd_mt_2023_2025.parquet` e `data/cnes_st_mt_2023_2025.parquet`.

Antes do processamento da base real, o pipeline modular ([pipeline_avc_mt.R](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_02/pipeline_avc_mt.R)) foi submetido à suíte de validação em casos-limite sintéticos ([gerar_casos_limite_avc.R](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_02/gerar_casos_limite_avc.R)):
- **Validação sintética (`validar_pipeline_no_sintetico`)**: 100% de aprovação (n = 6 válidos, 3 óbitos, letalidade de 50%, bloqueio de AIH tipo 5, exclusão de `COD_IDADE == "3"`, menor de 18 anos, CIDs `I693`/`G459`, inconsistência temporal, `MORTE = NA`, competência de 2022, inclusão de centenário `COD_IDADE == "5"` na faixa `75+` e pareamento temporal exato de `QTLEIT34` por `CNES` + `COMPETEN`).
- **Política de `SEXO` ignorado**: validada explicitamente no controle sintético (valores fora de `{"1", "3"}` rotulados como `"Ignorado"`, sem `NA` silencioso, com aplicação de `droplevels()` antes do ajuste do modelo).
- **Reconciliação TabNet/DATASUS (Etapa 3 — todas as idades, `IDENT == "1"`, `DT_INTER` 2023–2025, `I60`–`I64`)**: correspondência exata com tolerância zero via `assertr` — **10.248** internações totais (**1.721** Hemorrágico `I60–I62`, **732** Isquêmico `I63` e **7.795** Não especificado `I64`).
- **Invariantes pós-coorte e pós-join (`assertr`)**: unicidade absoluta de `N_AIH` (`10.170` internações), ausência de explosão cartesiana no `left_join` com o CNES (`10.170` → `10.170`, 0 registros sem pareamento) e consistência temporal (`DT_SAIDA >= DT_INTER` em 100% dos registros).

---

## 2. Rastreabilidade Determinística — Tabela de Atrito (STROBE)

Fonte: [tabela_atrito_strobe.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_02/outputs/tabela_atrito_strobe.csv).

| Etapa | Critério Aplicado | $N$ Entrada | $N$ Saída | $N$ Excluídos |
|---|---|---:|---:|---:|
| Etapa 0 - Base SIH validada | Registros válidos na ingestão SIH-RD | 740.559 | 740.559 | 0 |
| Etapa 1 - Tipo de AIH | Inclusão `IDENT == '1'` (AIH Normal); exclusão `IDENT == '5'` (Longa Permanência) | 740.559 | 735.055 | 5.504 |
| Etapa 2 - Período de internação | `DT_INTER` entre `2023-01-01` e `2025-12-31` | 735.055 | 722.322 | 12.733 |
| Etapa 3 - Diagnóstico principal (AVC agudo) | `DIAG_PRINC` iniciando por `I60–I62` (Hemorrágico), `I63` (Isquêmico) ou `I64` (Não esp.); exclui `I69` e `G45` | 722.322 | 10.248 | 712.074 |
| Etapa 4 - Critério etário adulto | Idade $\ge 18$ anos com `COD_IDADE == '4'` (0–99 anos) ou `COD_IDADE == '5'` (100 + `IDADE`) | 10.248 | 10.170 | 78 |
| Etapa 5 - Consistência temporal | Exclusão de registros com `DT_SAIDA < DT_INTER` | 10.170 | 10.170 | 0 |
| Etapa 6 - Desfecho hospitalar válido | Exclusão de `MORTE` ausente (`NA`) | 10.170 | 10.170 | 0 |
| Etapa 7 - Vinculação CNES-ST | `left_join` (`CNES` + `ANO_CMPT`/`MES_CMPT` == `COMPETEN`) com `relationship = 'many-to-one'` | 10.170 | 10.170 | 0 |

Na coorte analítica final ($N = 10.170$ internações), a mediana de idade foi de **66 anos** (IIQ: 54–76; média: 64,42 anos; DP: 15,42; mínimo: 18; máximo: 106), incluindo **16 pacientes centenários** (`COD_IDADE == "5"`). Não houve registros com sexo ignorado na coorte final (apenas `"Feminino"` e `"Masculino"` permaneceram após `droplevels()`).

---

## 3. Letalidade Hospitalar Global e Estratificada

Fonte: [tabela_letalidade_estratificada.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_02/outputs/tabela_letalidade_estratificada.csv). Intervalos de confiança de 95% calculados pelo método de Wilson.

| Dimensão | Estrato | Internações ($n$) | % Coorte | Óbitos ($n$) | Letalidade (%) | IC 95% (%) |
|---|---|---:|---:|---:|---:|---|
| **Global** | Total | 10.170 | 100,00% | 1.290 | 12,68% | 12,05% – 13,35% |
| **Subtipo de AVC** | Isquêmico (`I63`) | 728 | 7,16% | 72 | 9,89% | 7,93% – 12,27% |
| **Subtipo de AVC** | Hemorrágico (`I60–I62`) | 1.674 | 16,46% | 311 | 18,58% | 16,79% – 20,51% |
| **Subtipo de AVC** | Não especificado (`I64`) | 7.768 | 76,38% | 907 | 11,68% | 10,98% – 12,41% |
| **Faixa etária (anos)** | 18–59 | 3.554 | 34,95% | 364 | 10,24% | 9,29% – 11,28% |
| **Faixa etária (anos)** | 60–74 | 3.787 | 37,24% | 447 | 11,80% | 10,81% – 12,87% |
| **Faixa etária (anos)** | 75+ | 2.829 | 27,82% | 479 | 16,93% | 15,59% – 18,36% |
| **Sexo** | Feminino | 4.286 | 42,14% | 562 | 13,11% | 12,13% – 14,16% |
| **Sexo** | Masculino | 5.884 | 57,86% | 728 | 12,37% | 11,56% – 13,24% |
| **Uso de UTI** | Não (`UTI_MES_TO == 0`) | 7.661 | 75,33% | 598 | 7,81% | 7,23% – 8,43% |
| **Uso de UTI** | Sim (`UTI_MES_TO > 0`) | 2.509 | 24,67% | 692 | 27,58% | 25,87% – 29,36% |

Distribuição complementar das covariáveis hospitalares e assistenciais na coorte ($N = 10.170$):
- **Caráter da internação (`CAR_INT`)**: Urgência ($n = 9.240$; 90,86%; letalidade 12,33%) vs. Eletivo ($n = 930$; 9,14%; letalidade 16,24%).
- **Natureza jurídica do estabelecimento (`NAT_JUR` CNES)**: Pública ($n = 8.859$; 87,11%; letalidade 13,03%), Sem fins lucrativos ($n = 1.011$; 9,94%; letalidade 10,78%) e Privada com fins lucrativos/Empresarial ($n = 300$; 2,95%; letalidade 9,00%).
- **Disponibilidade de leitos de UTI adulto (`QTLEIT34 > 0` na competência)**: Não ($n = 5.449$; 53,58%; letalidade 14,59%) vs. Sim ($n = 4.721$; 46,42%; letalidade 10,49%).

---

## 4. Modelo Multivariável — Regressão de Poisson com Variância Robusta (HC0)

Fonte: [tabela_modelo_poisson_rp.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_02/outputs/tabela_modelo_poisson_rp.csv). Modelo ajustado para $N = 10.170$ internações e $1.290$ óbitos hospitalares.

| Variável / Categoria | $\beta$ | EP Robusto | RP Ajustada | IC 95% | Valor-$p$ |
|---|---:|---:|---:|---:|---:|
| **(Intercepto)** | -3,123 | 0,140 | 0,044 | 0,033 – 0,058 | $< 0,001$ |
| **Subtipo de AVC** (Ref.: Isquêmico) | — | — | 1,00 | — | — |
| — Hemorrágico (`I60–I62`) | 0,473 | 0,120 | **1,61** | 1,27 – 2,03 | $< 0,001$ |
| — Não especificado (`I64`) | 0,202 | 0,112 | **1,22** | 0,98 – 1,52 | 0,071 |
| **Faixa etária** (Ref.: 18–59 anos) | — | — | 1,00 | — | — |
| — 60–74 anos | 0,247 | 0,065 | **1,28** | 1,13 – 1,45 | $< 0,001$ |
| — 75+ anos | 0,689 | 0,064 | **1,99** | 1,76 – 2,26 | $< 0,001$ |
| **Sexo** (Ref.: Feminino) | — | — | 1,00 | — | — |
| — Masculino | -0,041 | 0,051 | **0,96** | 0,87 – 1,06 | 0,414 |
| **Uso de UTI** (Ref.: Não) | — | — | 1,00 | — | — |
| — Sim | 1,299 | 0,056 | **3,67** | 3,29 – 4,09 | $< 0,001$ |
| **Caráter da internação** (Ref.: Eletivo) | — | — | 1,00 | — | — |
| — Urgência | 0,026 | 0,079 | **1,03** | 0,88 – 1,20 | 0,744 |
| **Natureza jurídica** (Ref.: Pública) | — | — | 1,00 | — | — |
| — Sem fins lucrativos | -0,235 | 0,096 | **0,79** | 0,65 – 0,95 | 0,014 |
| — Privada lucrativa | -0,422 | 0,188 | **0,66** | 0,45 – 0,95 | 0,025 |
| **Disponibilidade de UTI adulto (`QTLEIT34 > 0`)** (Ref.: Não) | — | — | 1,00 | — | — |
| — Sim | 0,082 | 0,059 | **1,09** | 0,97 – 1,22 | 0,169 |

---

## 5. Interpretação Epidemiológica dos Achados

1. **Elevada proporção de AVC não especificado (`I64`)**: Mais de três quartos das internações (**76,38%**, $n = 7.768$) foram codificadas como `I64` (AVC não especificado como hemorrágico ou isquêmico), contra **16,46%** hemorrágico e apenas **7,16%** isquêmico. Em bases do SIH-SUS, esse padrão sugere sub-especificação diagnóstica na codificação da AIH ou restrição de registro de neuroimagem na transição clínica, o que atenua o contraste entre o grupo `I64` e o isquêmico especificado (`RP = 1,22`; IC 95%: 0,98–1,52; $p = 0,071$).
2. **Maior letalidade no AVC hemorrágico e gradiente etário robusto**: Mesmo após ajuste simultâneo por idade, sexo, uso de UTI e características hospitalares, o AVC hemorrágico apresentou risco de óbito hospitalar **61% maior** em relação ao AVC isquêmico (`RP = 1,61`; IC 95%: 1,27–2,03; $p < 0,001$). Observou-se ainda gradiente etário consistente, com aumento de **28%** na letalidade entre 60–74 anos (`RP = 1,28`; IC 95%: 1,13–1,45) e praticamente o **dobro do risco** em idosos com 75 anos ou mais (`RP = 1,99`; IC 95%: 1,76–2,26), em comparação aos adultos de 18–59 anos.
3. **Uso de UTI como marcador de gravidade clínica (confundimento por indicação)**: Pacientes que utilizaram leito de UTI (`UTI_MES_TO > 0`) exibiram letalidade bruta de **27,58%** vs. **7,81%** sem UTI (`RP ajustada = 3,67`; IC 95%: 3,29–4,09; $p < 0,001$). Como o SIH-RD não dispõe de escores clínicos basais de gravidade neurológica (p. ex., NIHSS ou escala de coma de Glasgow), essa associação reflete primariamente **confundimento por indicação/gravidade** (pacientes mais graves são alocados à terapia intensiva).
4. **Estrutura hospitalar (`NAT_JUR` e `QTLEIT34`)**: Hospitais sem fins lucrativos (`RP = 0,79`; IC 95%: 0,65–0,95) e privados lucrativos (`RP = 0,66`; IC 95%: 0,45–0,95) apresentaram menor letalidade ajustada em comparação à rede pública (87,11% das internações), diferença que pode refletir tanto perfil de complexidade/regulação de casos quanto diferenças estruturais de assistência. Já a disponibilidade de leitos de UTI adulto medida especificamente pelo campo `QTLEIT34` no CNES-ST (UTI Adulto Tipo II) mostrou menor letalidade bruta (10,49% vs. 14,59%), mas associação ajustada não estatisticamente significativa (`RP = 1,09`; IC 95%: 0,97–1,22; $p = 0,169$) após controle pelo uso individual de UTI e demais covariáveis. Ressalta-se que `1.906` internações com cobrança de UTI (`UTI_MES_TO > 0`) ocorreram em estabelecimentos com `QTLEIT34 == 0`, indicando provável uso de leitos de UTI de outras habilitações/tipos no CNES-ST.
5. **Ausência de diferença por sexo e caráter da internação**: Não houve diferença estatisticamente significativa na letalidade ajustada entre os sexos (`RP = 0,96`; $p = 0,414$) nem entre internações registradas como urgência versus eletivas (`RP = 1,03`; $p = 0,744$).
