# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos no Estado de Mato Grosso (2023–2025)

**Pipeline:** Braço C (Engenharia Defensiva em R — `pipeline_avc_mt_braco_c.R`)  
**Fontes de Dados:** SIH/SUS (`data/sih_rd_mt_2023_2025.parquet`) e CNES-ST (`data/cnes_st_mt_2023_2025.parquet`)  
**Período de Estudo:** Internações (`DT_INTER`) de `2023-01-01` a `2025-12-31`  
**População-Alvo:** Adultos ($\ge 18$ anos, contemplando `COD_IDADE == "4"` e centenários `COD_IDADE == "5"` com `idade_anos = 100 + IDADE`)

---

## 1. Auditoria de Engenharia Defensiva e Conformidade de Contrato

Antes do processamento dos arquivos Parquet reais do DATASUS, o pipeline modular (`validar_ingestao_sih()`, `filtrar_cohorte_avc()`, `vincular_cnes_seguro()` e `ajustar_modelo_letalidade()`) foi submetido integralmente aos controles abaixo, com **100% de aprovação**:

- **Gatekeeper Sintético (`gerar_casos_limite_avc.R`):** Aprovado em 100% das 10 armadilhas de casos-limite via `validar_pipeline_no_sintetico()` ($N = 6$, 3 óbitos, letalidade = 50,0%, preservação do centenário de 102 anos em `75+`, ausência de explosão cartesiana no CNES e pareamento exato de `QTLEIT34` por competência).
- **Auditoria de `SEXO` Ignorado:** Teste adicional com `SEXO = "9"` confirmou rotulagem explícita como `"Ignorado"` sem geração de `NA` silencioso na fatorização; na base real não houve registros com sexo ignorado ($n = 0$), e `droplevels()` removeu com segurança os níveis vazios antes do ajuste do modelo.
- **Reconciliação Exata com TabNet/DATASUS (Etapa 3, tolerância zero via `assertr`):**
  - Total geral (todas as idades, `IDENT == "1"`, `DT_INTER` 2023–2025, `I60–I64`): **10.248** internações (esperado: 10.248).
  - Hemorrágico (`I60–I62`): **1.721** (esperado: 1.721).
  - Isquêmico (`I63`): **732** (esperado: 732).
  - Não especificado (`I64`): **7.795** (esperado: 7.795).
- **Invariantes Fail-Fast (`assertr::chain_start()` / `chain_end(error_fun = error_stop)`):** Unicidade absoluta de `N_AIH` pós-coorte e pós-`left_join`, consistência temporal (`DT_SAIDA >= DT_INTER`), unicidade da chave composta `(CNES, COMPETEN)` no CNES-ST e preservação exata de linhas no `left_join` (`relationship = "many-to-one"`, 100% de pareamento com CNES).

---

## 2. Tabela de Atrito (Fluxo STROBE)

Fonte: `outputs/tabela_atrito_strobe.csv`

| Ordem | Etapa | Critério Aplicado | $N_{\text{entrada}}$ | $N_{\text{saída}}$ | $N_{\text{excluídos}}$ | % Excluído | % Retido |
|---:|---|---|---:|---:|---:|---:|---:|
| 0 | Etapa 0: Base SIH-RD ingerida | Total de registros brutos validados na ingestão | 740.559 | 740.559 | 0 | 0,00% | 100,00% |
| 1 | Etapa 1: Tipo de AIH | Inclusão `IDENT == '1'` (AIH Normal); exclusão de `IDENT == '5'` (Longa Permanência) | 740.559 | 735.055 | 5.504 | 0,74% | 99,26% |
| 2 | Etapa 2: Período de internação | `DT_INTER` entre `2023-01-01` e `2025-12-31` | 735.055 | 722.322 | 12.733 | 1,73% | 98,27% |
| 3 | Etapa 3: Diagnóstico principal (AVC agudo I60–I64) | Inclusão `DIAG_PRINC` I60–I62, I63 e I64; exclusão de I69 ($n=233$), G45 ($n=755$) e demais CIDs | 722.322 | **10.248** | 712.074 | 98,58% | 1,42% |
| 4 | Etapa 4: Faixa etária adulta ($\ge 18$ anos) | `COD_IDADE == '4'` (`IDADE >= 18`) ou `COD_IDADE == '5'` (centenários: `100 + IDADE`) | 10.248 | **10.170** | 78 | 0,76% | 99,24% |
| 5 | Etapa 5: Consistência temporal | Exclusão de datas ausentes ou inconsistentes (`DT_SAIDA < DT_INTER`) | 10.170 | 10.170 | 0 | 0,00% | 100,00% |
| 6 | Etapa 6: Completude do desfecho (`MORTE`) | Exclusão de registros com `MORTE` ausente (`NA`) ou fora de `{0, 1}` | 10.170 | 10.170 | 0 | 0,00% | 100,00% |
| 7 | Etapa 7: Vinculação CNES-ST (`left_join`) | `left_join` por chave composta (`CNES` + `ANO_CMPT`/`MES_CMPT` == `COMPETEN`), `many-to-one` | 10.170 | **10.170** | 0 | 0,00% | 100,00% |

*Nota sobre a Etapa 4:* Dos 78 registros excluídos por critério etário, 8 tinham idade em dias (`COD_IDADE == "2"`), 19 em meses (`COD_IDADE == "3"`) e 51 eram menores de 18 anos (`COD_IDADE == "4"`). Foram preservados **16 pacientes centenários** (`COD_IDADE == "5"`, idades entre 100 e 106 anos, com 3 óbitos — letalidade de 18,75%).

---

## 3. Letalidade Hospitalar Global e Estratificada

Fonte: `outputs/tabela_letalidade_estratificada.csv` (IC 95% pelo método de Wilson)

| Estrato | Categoria | Internações ($n$) | % Coorte | Óbitos ($n$) | Letalidade (%) | IC 95% (%) |
|---|---|---:|---:|---:|---:|---:|
| **Global** | **Total MT (Adultos $\ge 18$ anos)** | **10.170** | **100,00%** | **1.290** | **12,68%** | **12,05 – 13,35** |
| Subtipo de AVC | Isquêmico (`I63`) | 728 | 7,16% | 72 | 9,89% | 7,93 – 12,27 |
| Subtipo de AVC | Hemorrágico (`I60–I62`) | 1.674 | 16,46% | 311 | 18,58% | 16,79 – 20,51 |
| Subtipo de AVC | Não especificado (`I64`) | 7.768 | 76,38% | 907 | 11,68% | 10,98 – 12,41 |
| Faixa etária | 18–59 anos | 3.554 | 34,95% | 364 | 10,24% | 9,29 – 11,28 |
| Faixa etária | 60–74 anos | 3.787 | 37,24% | 447 | 11,80% | 10,81 – 12,87 |
| Faixa etária | $\ge 75$ anos (`75+`) | 2.829 | 27,82% | 479 | 16,93% | 15,59 – 18,36 |
| Sexo | Feminino | 4.286 | 42,14% | 562 | 13,11% | 12,13 – 14,16 |
| Sexo | Masculino | 5.884 | 57,86% | 728 | 12,37% | 11,56 – 13,24 |
| Uso de UTI | Não | 7.661 | 75,33% | 598 | 7,81% | 7,23 – 8,43 |
| Uso de UTI | Sim | 2.509 | 24,67% | 692 | 27,58% | 25,87 – 29,36 |

**Perfil descritivo complementar da coorte ($N = 10.170$):**
- **Idade:** média de 64,4 anos (DP 15,4), mediana de 66 anos (IIQ 54–76).
- **Tempo de permanência:** mediana de 5 dias (IIQ 2–10).
- **Distribuição anual (por `DT_INTER`):** 2023 ($n = 2.969$; letalidade 12,90%), 2024 ($n = 3.807$; letalidade 13,19%) e 2025 ($n = 3.394$; letalidade 11,93%).
- **Caráter da internação:** Urgência ($n = 9.240$; 90,86%; letalidade bruta 12,33%) vs. Eletivo ($n = 930$; 9,14%; letalidade bruta 16,24%).
- **Natureza jurídica do estabelecimento (CNES):** Público ($n = 8.859$; 87,11%; letalidade bruta 13,03%), Sem fins lucrativos ($n = 1.011$; 9,94%; letalidade bruta 10,78%) e Privado ($n = 300$; 2,95%; letalidade bruta 9,00%).
- **Disponibilidade de leitos UTI adulto no CNES-ST (`QTLEIT34 > 0`):** Sim ($n = 4.721$; 46,42%; letalidade bruta 10,49%) vs. Não ($n = 5.449$; 53,58%; letalidade bruta 14,59%).

---

## 4. Modelo Multivariável — Regressão de Poisson com Variância Robusta (HC0)

Fonte: `outputs/tabela_modelo_poisson_rp.csv` ($N = 10.170$; 1.290 óbitos; estimação robusta tipo sanduíche `HC0` — Zou, 2004).

| Variável | Categoria | Referência | RP Ajustada | IC 95% | Estatística $z$ | Valor-p |
|---|---|---|---:|---:|---:|---:|
| Subtipo de AVC | Hemorrágico (`I60–I62`) | Isquêmico (`I63`) | **1,61** | 1,27 – 2,03 | 3,95 | **< 0,001** |
| Subtipo de AVC | Não especificado (`I64`) | Isquêmico (`I63`) | 1,22 | 0,98 – 1,52 | 1,81 | 0,0711 |
| Faixa etária | 60–74 anos | 18–59 anos | **1,28** | 1,13 – 1,45 | 3,83 | **< 0,001** |
| Faixa etária | $\ge 75$ anos (`75+`) | 18–59 anos | **1,99** | 1,76 – 2,26 | 10,79 | **< 0,001** |
| Sexo | Masculino | Feminino | 0,96 | 0,87 – 1,06 | -0,82 | 0,4140 |
| Uso de UTI | Sim | Não | **3,67** | 3,29 – 4,09 | 23,24 | **< 0,001** |
| Caráter da internação | Urgência | Eletivo | 1,03 | 0,88 – 1,20 | 0,33 | 0,7441 |
| Natureza jurídica | Sem fins lucrativos | Público | **0,79** | 0,65 – 0,95 | -2,45 | **0,0144** |
| Natureza jurídica | Privado | Público | **0,66** | 0,45 – 0,95 | -2,25 | **0,0247** |
| Leitos UTI adulto (CNES) | Sim (`QTLEIT34 > 0`) | Não (`QTLEIT34 == 0`) | 1,09 | 0,97 – 1,22 | 1,38 | 0,1688 |

---

## 5. Breve Resumo Interpretativo dos Achados

1. **Magnitude e Qualidade da Codificação Diagnóstica:** Entre 2023 e 2025, ocorreram **10.170 internações hospitalares por AVC agudo em adultos** no SUS de Mato Grosso, resultando em **1.290 óbitos** e **letalidade global de 12,68%** (IC 95%: 12,05%–13,35%). Chama atenção a predominância expressiva do diagnóstico **AVC não especificado (`I64`, 76,38% dos casos)** frente ao isquêmico especificado (`I63`, 7,16%) e ao hemorrágico (`I60–I62`, 16,46%), sinalizando lacuna relevante na especificação etiológica do CID-10 no SIH/SUS — frequentemente associada a limitações de acesso precoce à neuroimagem ou subespecificação no faturamento das AIHs.
2. **Subtipo Clínico e Gradiente Etário:** No modelo ajustado, o **AVC hemorrágico** associou-se a um risco de óbito hospitalar **61% superior** ao AVC isquêmico ($\text{RP} = 1,61$; IC 95%: 1,27–2,03; $p < 0,001$), coerente com a maior gravidade aguda das hemorragias intracranianas. Observou-se nítido **efeito dose-resposta da idade**: comparado ao estrato de 18–59 anos (letalidade 10,24%), adultos de 60–74 anos apresentaram risco ajustado 28% maior ($\text{RP} = 1,28$; $p < 0,001$) e idosos com $\ge 75$ anos apresentaram praticamente o **dobro do risco de óbito** ($\text{RP} = 1,99$; IC 95%: 1,76–2,26; $p < 0,001$). Não houve diferença estatisticamente significativa por sexo ($\text{RP} = 0,96$; $p = 0,414$).
3. **Uso de UTI como Marcador de Gravidade Clínica:** A utilização de leito de UTI durante a internação (24,67% dos casos) foi o preditor mais fortemente associado ao óbito ($\text{RP} = 3,67$; IC 95%: 3,29–4,09; $p < 0,001$; letalidade bruta de 27,58% vs. 7,81% sem UTI). Do ponto de vista epidemiológico, essa associação reflete primariamente **confundimento por indicação/gravidade** (*case-mix*), uma vez que o SIH/SUS não dispõe de escalas clínicas de gravidade na admissão (como NIHSS ou Glasgow), concentrando-se na UTI os pacientes mais críticos.
4. **Estrutura Hospitalar e Limitações Administrativas:** Hospitais públicos responderam por 87,1% das internações e apresentaram maior letalidade ajustada do que estabelecimentos sem fins lucrativos ($\text{RP} = 0,79$; $p = 0,0144$) e privados conveniados ($\text{RP} = 0,66$; $p = 0,0247$), achado plausivelmente influenciado pela concentração de casos de maior gravidade e transferências nas portas de urgência públicas estaduais e municipais. O caráter da internação ($\text{RP} = 1,03$; $p = 0,744$) e a disponibilidade de `QTLEIT34 > 0` no CNES-ST ($\text{RP} = 1,09$; $p = 0,169$) não mostraram associação independente após o ajuste pelo uso individual de UTI e demais covariáveis. Como nota metodológica importante, verificou-se nos microdados que alguns estabelecimentos com `QTLEIT34 == 0` no arquivo CNES-ST registraram diárias faturadas de UTI no SIH (`MARCA_UTI` 75/76), o que indica que o campo `QTLEIT34` isolado no CNES-ST não esgota todas as tipologias de leitos complementares de UTI (CNES-LT), devendo essa característica ser considerada na interpretação da variável estrutural.
