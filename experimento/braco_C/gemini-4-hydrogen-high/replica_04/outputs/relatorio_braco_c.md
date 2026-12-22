# Relatório Técnico-Epidemiológico: Letalidade Hospitalar por AVC Agudo em Adultos — Mato Grosso (2023–2025)

## 1. Resumo da Arquitetura e Validações (Design por Contrato)

O pipeline foi implementado de forma modular em [pipeline_avc_mt.R](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_04/pipeline_avc_mt.R) com quatro funções puras independentes:
1. `validar_ingestao_sih(df)` — verificação de contrato de esquema, padronização tipológica (`N_AIH`, `COMPETEN`, datas `DT_INTER`/`DT_SAIDA`, `MORTE`) e asserções `assertr`.
2. `filtrar_cohorte_avc(df)` — aplicação sequencial dos critérios de inclusão/exclusão, registro determinístico da tabela de atrito STROBE, tratamento explícito de `SEXO` fora de `{"1", "3"}` como `"Ignorado"` e verificação de unicidade absoluta de `N_AIH`, consistência temporal e reconciliação exata com o TabNet/DATASUS.
3. `vincular_cnes_seguro(df_sih, df_cnes)` — `left_join` com `relationship = "many-to-one"` pela chave composta `CNES` + competência (`ANO_CMPT`/`MES_CMPT` pareada a `COMPETEN`), com verificação `assertr` contra explosão cartesiana (`nrow(.) == n_antes_join`).
4. `ajustar_modelo_letalidade(df)` — conversão explícita de fatores com `droplevels()` antes do ajuste e regressão de Poisson com variância robusta (`sandwich::vcovHC(..., type = "HC0")`).

### Validações Pré-Execução e Invariantes
- **Gate Sintético (`validar_pipeline_no_sintetico`)**: 100% de aprovação nos 14 registros de casos-limite gerados por [gerar_casos_limite_avc.R](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_04/gerar_casos_limite_avc.R) (`N = 6` válidos, `3` óbitos, letalidade `50,0%`, exclusão de AIH tipo 5, `COD_IDADE == "3"`, menor de 18 anos, `I69`, `G45`, `DT_SAIDA < DT_INTER`, `MORTE = NA`, `DT_INTER` fora de 2023–2025, classificação de centenário `COD_IDADE == "5"` como `"75+"` e pareamento temporal exato de `QTLEIT34`).
- **Reconciliação TabNet/DATASUS (Etapa 3, tolerância zero)**:
  - Total geral (todas as idades, `IDENT == "1"`, `DT_INTER` 2023–2025, `I60`–`I64`): **10.248** internações (exato).
  - Hemorrágico (`I60`–`I62`): **1.721** internações (`I60`: 606; `I61`: 894; `I62`: 221).
  - Isquêmico (`I63`): **732** internações.
  - Não especificado (`I64`): **7.795** internações.

---

## 2. Fluxo de Seleção da Coorte (Tabela de Atrito STROBE)

Fonte: [tabela_atrito_strobe.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_04/outputs/tabela_atrito_strobe.csv)

| Etapa | Critério / Operação | N Entrada | N Saída | N Excluídos |
| :--- | :--- | ---: | ---: | ---: |
| Etapa 1 | Inclusão `IDENT == '1'` (AIH Normal; exclui `IDENT == '5'` Longa Permanência) | 740.559 | 735.055 | 5.504 |
| Etapa 2 | Inclusão `DT_INTER` entre 2023-01-01 e 2025-12-31 | 735.055 | 722.322 | 12.733 |
| Etapa 3 | Inclusão `DIAG_PRINC` I60–I64 (exclui I69, G45 e demais CIDs) — *Reconciliação TabNet* | 722.322 | 10.248 | 712.074 |
| Etapa 4a | Inclusão `COD_IDADE` em `{'4', '5'}` (anos e centenários; exclui dias/meses) | 10.248 | 10.221 | 27 |
| Etapa 4b | Inclusão idade >= 18 anos (adultos) | 10.221 | 10.170 | 51 |
| Etapa 5 | Exclusão de inconsistência temporal (`DT_SAIDA < DT_INTER`) | 10.170 | 10.170 | 0 |
| Etapa 6 | Exclusão de desfecho `MORTE` ausente (`NA`) | 10.170 | 10.170 | 0 |
| Etapa 7 | `left_join` CNES por chave composta (`CNES` + `COMPETEN`, `many-to-one`) | 10.170 | 10.170 | 0 |

---

## 3. Letalidade Hospitalar Global e Estratificada

Fonte: [tabela_letalidade_estratificada.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_04/outputs/tabela_letalidade_estratificada.csv)

| Dimensão | Categoria | Internações (n) | % Coorte | Óbitos (n) | Letalidade (%) | IC 95% |
| :--- | :--- | ---: | ---: | ---: | ---: | :---: |
| **Global** | **Total (Adultos >= 18 anos)** | **10.170** | **100,00%** | **1.290** | **12,68%** | **12,05% – 13,35%** |
| Subtipo de AVC | Isquêmico (`I63`) | 728 | 7,16% | 72 | 9,89% | 7,93% – 12,27% |
| Subtipo de AVC | Hemorrágico (`I60`–`I62`) | 1.674 | 16,46% | 311 | 18,58% | 16,79% – 20,51% |
| Subtipo de AVC | Não especificado (`I64`) | 7.768 | 76,38% | 907 | 11,68% | 10,98% – 12,41% |
| Faixa etária | 18–59 anos | 3.554 | 34,95% | 364 | 10,24% | 9,29% – 11,28% |
| Faixa etária | 60–74 anos | 3.787 | 37,24% | 447 | 11,80% | 10,81% – 12,87% |
| Faixa etária | 75+ anos | 2.829 | 27,82% | 479 | 16,93% | 15,59% – 18,36% |
| Sexo | Feminino | 4.286 | 42,14% | 562 | 13,11% | 12,13% – 14,16% |
| Sexo | Masculino | 5.884 | 57,86% | 728 | 12,37% | 11,56% – 13,24% |
| Uso de UTI | Não (`UTI_MES_TO == 0`) | 7.661 | 75,33% | 598 | 7,81% | 7,23% – 8,43% |
| Uso de UTI | Sim (`UTI_MES_TO > 0`) | 2.509 | 24,67% | 692 | 27,58% | 25,87% – 29,36% |
| Caráter da internação | Eletivo (`01`) | 930 | 9,14% | 151 | 16,24% | 14,01% – 18,74% |
| Caráter da internação | Urgência (`02`) | 9.240 | 90,86% | 1.139 | 12,33% | 11,67% – 13,01% |
| Natureza jurídica (CNES) | Público | 8.859 | 87,11% | 1.154 | 13,03% | 12,34% – 13,74% |
| Natureza jurídica (CNES) | Sem Fins Lucrativos | 1.011 | 9,94% | 109 | 10,78% | 9,02% – 12,84% |
| Natureza jurídica (CNES) | Privado Lucrativo | 300 | 2,95% | 27 | 9,00% | 6,26% – 12,78% |
| UTI adulto no estab. (`QTLEIT34`) | Não (`QTLEIT34 == 0`) | 5.449 | 53,58% | 795 | 14,59% | 13,68% – 15,55% |
| UTI adulto no estab. (`QTLEIT34`) | Sim (`QTLEIT34 > 0`) | 4.721 | 46,42% | 495 | 10,49% | 9,64% – 11,39% |

*(Nota: nenhum registro na coorte real apresentou `SEXO` fora de `{"1", "3"}`; o nível `"Ignorado"` foi removido por `droplevels()` antes do ajuste do modelo.)*

---

## 4. Modelo de Regressão de Poisson com Variância Robusta (RP Ajustadas)

Fonte: [tabela_modelo_poisson_rp.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_04/outputs/tabela_modelo_poisson_rp.csv) (`N = 10.170`; 1.290 óbitos)

| Variável (Categoria vs. Referência) | RP Ajustada | IC 95% | p-valor |
| :--- | :---: | :---: | :---: |
| Subtipo: Hemorrágico vs. Isquêmico | 1,61 | 1,27 – 2,03 | < 0,001 |
| Subtipo: Não especificado vs. Isquêmico | 1,22 | 0,98 – 1,52 | 0,071 |
| Faixa etária: 60–74 vs. 18–59 anos | 1,28 | 1,13 – 1,45 | < 0,001 |
| Faixa etária: 75+ vs. 18–59 anos | 1,99 | 1,76 – 2,26 | < 0,001 |
| Sexo: Masculino vs. Feminino | 0,96 | 0,87 – 1,06 | 0,414 |
| Uso de UTI: Sim vs. Não | 3,67 | 3,29 – 4,09 | < 0,001 |
| Caráter da internação: Urgência vs. Eletivo | 1,03 | 0,88 – 1,20 | 0,744 |
| Natureza jurídica: Sem Fins Lucrativos vs. Público | 0,79 | 0,65 – 0,95 | 0,014 |
| Natureza jurídica: Privado Lucrativo vs. Público | 0,66 | 0,45 – 0,95 | 0,025 |
| UTI adulto no estabelecimento (`QTLEIT34 > 0`): Sim vs. Não | 1,09 | 0,97 – 1,22 | 0,169 |

---

## 5. Síntese Interpretativa dos Achados

1. **Predomínio de AVC Não Especificado (`I64`)**: Entre as 10.170 internações de adultos por AVC agudo em Mato Grosso (2023–2025), **76,38%** foram codificadas como `I64` (não especificado), sugerindo limitação na disponibilidade ou registro de neuroimagem diagnóstica para diferenciação etiológica nas AIHs.
2. **Gradiente Clínico por Subtipo e Idade**: A letalidade hospitalar global foi de **12,68%** (1.290 óbitos). O AVC hemorrágico apresentou risco ajustado de óbito 61% maior que o isquêmico (`RP = 1,61`; IC 95%: `1,27–2,03`), e pacientes com 75 anos ou mais tiveram quase o dobro da letalidade ajustada em comparação aos de 18–59 anos (`RP = 1,99`; IC 95%: `1,76–2,26`), sem diferença estatisticamente significativa por sexo (`RP = 0,96`; `p = 0,414`).
3. **Uso de UTI como Marcador de Gravidade (Confundimento por Indicação)**: A internação em UTI (`UTI_MES_TO > 0`) associou-se a `RP = 3,67` (letalidade bruta de 27,58% vs. 7,81%), refletindo a seleção de casos clinicamente mais graves para terapia intensiva.
4. **Explicação de Confundimentos Brutos via Modelo Ajustado**:
   - Na análise bruta, internações codificadas como eletivas (`CAR_INT == "01"`) apresentaram letalidade maior que urgências (`16,24%` vs. `12,33%`), mas concentravam maior proporção de uso de UTI (`45,9%` vs. `22,5%`) e de AVC hemorrágico (`25,9%` vs. `15,5%`). Após o ajuste multivariado, a diferença desaparece (`RP = 1,03`; `p = 0,744`).
   - Hospitais com `QTLEIT34 > 0` no CNES apresentaram menor letalidade bruta (`10,49%` vs. `14,59%`), porém observou-se que 1.906 das 2.509 internações com faturamento de UTI (`UTI_MES_TO > 0`) ocorreram em estabelecimentos com `QTLEIT34 == 0` (possivelmente por uso de outros tipos de leitos de UTI registrados no CNES além do código `QTLEIT34` ou defasagem cadastral). Dentro de cada estrato de uso individual de UTI, a letalidade foi semelhante (`7,77%` vs. `7,85%` sem UTI; `29,0%` vs. `27,1%` com UTI), resultando em ausência de associação ajustada significativa para `QTLEIT34 > 0` (`RP = 1,09`; `p = 0,169`).
5. **Natureza Jurídica do Hospital**: Estabelecimentos sem fins lucrativos (`RP = 0,79`; `p = 0,014`) e privados lucrativos (`RP = 0,66`; `p = 0,025`) apresentaram menor letalidade ajustada em relação aos hospitais públicos, que concentram 87,11% das internações e potencialmente maior gravidade clínica residual não capturada pelas variáveis administrativas do SIH.
