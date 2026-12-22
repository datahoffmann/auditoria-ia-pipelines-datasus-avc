# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (MT, 2023–2025)

**Arquitetura do Pipeline:** Engenharia Defensiva em R (`analise_letalidade_avc_mt.R`)  
**Fontes de Dados:** SIH-RD (`data/sih_rd_mt_2023_2025.parquet`) e CNES-ST (`data/cnes_st_mt_2023_2025.parquet`) — DATASUS/Mato Grosso  
**Período de Internação (`DT_INTER`):** `2023-01-01` a `2025-12-31`  
**População-Alvo:** Adultos (`>= 18 anos`, incluindo centenários com `COD_IDADE == "5"`) internados com AIH Normal (`IDENT == "1"`) por AVC agudo (`I60`–`I64`).

---

## 1. Auditoria de Engenharia Defensiva e Validações Pré-Análise

Antes do processamento dos dados reais do DATASUS, o pipeline modular (`validar_ingestao_sih()`, `filtrar_cohorte_avc()`, `vincular_cnes_seguro()`, `ajustar_modelo_letalidade()`) foi submetido integralmente aos controles abaixo:

- **Gate de Validação Sintética (100% aprovado):** Executado sobre os 14 registros sintéticos de `gerar_casos_limite_avc.R` via `validar_pipeline_no_sintetico()`, interceptando com êxito AIH tipo 5 duplicada, idade em meses (`COD_IDADE == "3"`), menor de 18 anos, sequela (`I693`), AIT (`G459`), inconsistência temporal (`DT_SAIDA < DT_INTER`), `MORTE == NA`, internação fora da janela (`2022-12-28`), pareamento temporal dinâmico de `QTLEIT34` no CNES (sem explosão cartesiana) e classificação correta do paciente centenário (`102 anos` em `"75+"`). Adicionalmente, a política explícita de `SEXO` fora de `{"1", "3"}` foi testada e validada como `"Ignorado"` sem geração de `NA` silencioso.
- **Reconciliação Oficial TabNet/DATASUS MT (Tolerância Zero — Etapa 3):**
  - Total geral (`IDENT == "1"`, `DT_INTER` 2023–2025, `DIAG_PRINC` `I60`–`I64`, todas as idades): **10.248** internações (esperado: `10.248`).
  - Hemorrágico (`I60`–`I62`): **1.721** (esperado: `1.721`).
  - Isquêmico (`I63`): **732** (esperado: `732`).
  - Não especificado (`I64`): **7.795** (esperado: `7.795`).
- **Invariantes Fail-Fast (`assertr`):** Confirmada unicidade absoluta de `N_AIH` (`10.170` registros únicos), consistência temporal (`DT_SAIDA >= DT_INTER` em 100% da coorte), ausência de explosão cartesiana no `left_join` composto (`CNES + COMPETEN`, `relationship = "many-to-one"`), pareamento completo com o CNES (`0` registros sem correspondência em `96` estabelecimentos distintos) e aplicação de `droplevels()` antes do ajuste do modelo de Poisson (`0` registros com `SEXO == "Ignorado"` na coorte real).

---

## 2. Tabela de Atrito (Fluxo STROBE)

Fonte: `outputs/tabela_atrito_strobe.csv`

| Etapa | Critério / Operação | N Entrada | N Saída | N Excluídos | % Retido (Etapa) | % Retido (Acumulado) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| Etapa 1 | Filtro `IDENT == '1'` (AIH Normal; exclui Longa Permanência tipo 5) | 740.559 | 735.055 | 5.504 | 99,26% | 99,26% |
| Etapa 2 | Filtro período de internação (`DT_INTER` entre `2023-01-01` e `2025-12-31`) | 735.055 | 722.322 | 12.733 | 98,27% | 97,54% |
| Etapa 3 | Filtro `DIAG_PRINC` AVC agudo (`I60`–`I64`; exclui `I69`, `G45` e outros; todas as idades) **[Reconciliação TabNet = 10.248]** | 722.322 | 10.248 | 712.074 | 1,42% | 1,38% |
| Etapa 4 | Filtro adultos `>= 18 anos` (`COD_IDADE == '4'` ou `'5'` centenários `100 + IDADE`) | 10.248 | 10.170 | 78 | 99,24% | 1,37% |
| Etapa 5 | Filtro consistência temporal (`DT_SAIDA >= DT_INTER` e datas válidas) | 10.170 | 10.170 | 0 | 100,00% | 1,37% |
| Etapa 6 | Filtro desfecho válido (`MORTE` não ausente em `{0, 1}`) | 10.170 | 10.170 | 0 | 100,00% | 1,37% |
| Etapa 7 | Integração CNES (`left_join` por `CNES + COMPETEN`, `relationship = 'many-to-one'`) | 10.170 | 10.170 | 0 | 100,00% | 1,37% |

---

## 3. Letalidade Hospitalar Global e Estratificada

Fonte: `outputs/tabela_letalidade_estratificada.csv`  
*Nota:* Intervalos de confiança de 95% (IC 95%) calculados pelo método de Wilson. A idade mediana da coorte foi de **66,0 anos** (IQR: 22,0; variação: 18 a 106 anos), incluindo **16 centenários** (`COD_IDADE == "5"`, 3 óbitos, letalidade de 18,75%). Por ano de internação, observaram-se 2.969 internações em 2023 (383 óbitos; 12,90%), 3.807 em 2024 (502 óbitos; 13,19%) e 3.394 em 2025 (405 óbitos; 11,93%).

| Estrato | Categoria | N Internações | % Coorte | N Óbitos | Letalidade (%) | IC 95% (%) | Permanência Mediana (IQR) |
| :--- | :--- | ---: | ---: | ---: | ---: | :---: | :---: |
| **Global** | **Total (Adultos >= 18 anos)** | **10.170** | **100,00%** | **1.290** | **12,68%** | **12,05 – 13,35** | **5 (8) dias** |
| Subtipo de AVC | Hemorrágico (`I60`–`I62`) | 1.674 | 16,46% | 311 | 18,58% | 16,79 – 20,51 | 5 (9) dias |
| Subtipo de AVC | Isquêmico (`I63`) | 728 | 7,16% | 72 | 9,89% | 7,93 – 12,27 | 6 (8) dias |
| Subtipo de AVC | Não especificado (`I64`) | 7.768 | 76,38% | 907 | 11,68% | 10,98 – 12,41 | 4 (7) dias |
| Faixa etária | 18–59 anos | 3.554 | 34,95% | 364 | 10,24% | 9,29 – 11,28 | 5 (8) dias |
| Faixa etária | 60–74 anos | 3.787 | 37,24% | 447 | 11,80% | 10,81 – 12,87 | 5 (7) dias |
| Faixa etária | >= 75 anos | 2.829 | 27,82% | 479 | 16,93% | 15,59 – 18,36 | 5 (7) dias |
| Sexo | Feminino | 4.286 | 42,14% | 562 | 13,11% | 12,13 – 14,16 | 5 (7) dias |
| Sexo | Masculino | 5.884 | 57,86% | 728 | 12,37% | 11,56 – 13,24 | 5 (8) dias |
| Uso de UTI | Não (`UTI_MES_TO == 0`) | 7.661 | 75,33% | 598 | 7,81% | 7,23 – 8,43 | 4 (5) dias |
| Uso de UTI | Sim (`UTI_MES_TO > 0`) | 2.509 | 24,67% | 692 | 27,58% | 25,87 – 29,36 | 10 (12) dias |
| Caráter da internação | Eletivo (`01`) | 930 | 9,14% | 151 | 16,24% | 14,01 – 18,74 | 8 (12) dias |
| Caráter da internação | Urgência (`02`) | 9.240 | 90,86% | 1.139 | 12,33% | 11,67 – 13,01 | 4 (7) dias |
| Natureza jurídica (CNES) | Administração Pública (`1xxx`) | 8.859 | 87,11% | 1.154 | 13,03% | 12,34 – 13,74 | 5 (8) dias |
| Natureza jurídica (CNES) | Entidades Empresariais (`2xxx`) | 300 | 2,95% | 27 | 9,00% | 6,26 – 12,78 | 5,5 (5) dias |
| Natureza jurídica (CNES) | Entidades Sem Fins Lucrativos (`3xxx`) | 1.011 | 9,94% | 109 | 10,78% | 9,02 – 12,84 | 4 (7) dias |
| Leito UTI adulto (CNES) | Com leito UTI adulto (`QTLEIT34 > 0`) | 4.721 | 46,42% | 495 | 10,49% | 9,64 – 11,39 | 4 (6) dias |
| Leito UTI adulto (CNES) | Sem leito UTI adulto (`QTLEIT34 == 0`) | 5.449 | 53,58% | 795 | 14,59% | 13,68 – 15,55 | 6 (9) dias |

---

## 4. Regressão de Poisson com Variância Robusta (HC0)

Fonte: `outputs/tabela_modelo_poisson_rp.csv`  
**Amostra analítica do modelo:** `N = 10.170` internações (`1.290` óbitos hospitalares), estimador sanduíche robusto de variância `HC0` (Zou, 2004).

| Variável | Categoria | Categoria de Referência | RP Ajustada | IC 95% | Valor-p |
| :--- | :--- | :--- | ---: | :---: | ---: |
| **Subtipo de AVC** | Hemorrágico (`I60`–`I62`) | Isquêmico (`I63`) | **1,61** | 1,27 – 2,03 | < 0,001 |
| **Subtipo de AVC** | Não especificado (`I64`) | Isquêmico (`I63`) | 1,22 | 0,98 – 1,52 | 0,071 |
| **Faixa etária** | 60–74 anos | 18–59 anos | **1,28** | 1,13 – 1,45 | < 0,001 |
| **Faixa etária** | >= 75 anos | 18–59 anos | **1,99** | 1,76 – 2,26 | < 0,001 |
| **Sexo** | Masculino | Feminino | 0,96 | 0,87 – 1,06 | 0,414 |
| **Uso de UTI** | Sim (`UTI_MES_TO > 0`) | Não | **3,67** | 3,29 – 4,09 | < 0,001 |
| **Caráter da internação** | Urgência | Eletivo | 1,03 | 0,88 – 1,20 | 0,744 |
| **Natureza jurídica (CNES)** | Entidades Empresariais (Privada) | Administração Pública | **0,66** | 0,45 – 0,95 | 0,025 |
| **Natureza jurídica (CNES)** | Entidades Sem Fins Lucrativos | Administração Pública | **0,79** | 0,65 – 0,95 | 0,014 |
| **Leito UTI adulto no estab.** | Com leito UTI adulto (`QTLEIT34 > 0`) | Sem leito (`QTLEIT34 == 0`) | 1,09 | 0,97 – 1,22 | 0,169 |

---

## 5. Resumo Interpretativo dos Achados

1. **Magnitude da Letalidade e Predomínio de Diagnóstico Não Especificado (`I64`):** Entre 2023 e 2025, ocorreram **10.170** internações hospitalares de adultos por AVC agudo no SUS em Mato Grosso, com **1.290** óbitos e letalidade global de **12,68%** (IC 95%: 12,05%–13,35%). Um achado crítico para a gestão e vigilância epidemiológica estadual é a elevada proporção de registros codificados como AVC não especificado (`I64`: **76,38%** dos casos), enquanto apenas 7,16% receberam código específico de AVC isquêmico (`I63`) e 16,46% de AVC hemorrágico (`I60`–`I62`). Esse padrão sugere subcodificação diagnóstica ou limitação no acesso/registro oportuno de neuroimagem (tomografia computadorizada) na rede hospitalar do estado.
2. **Efeito Independente do Subtipo de AVC e da Idade:** O AVC hemorrágico apresentou letalidade bruta quase duas vezes superior à do isquêmico (18,58% vs. 9,89%) e permaneceu fortemente associado ao óbito após ajuste multivariável (**RP = 1,61**; IC 95%: 1,27–2,03; p < 0,001). Observou-se nítido gradiente dose-resposta com o envelhecimento: em comparação a adultos de 18–59 anos (10,24%), pacientes de 60–74 anos apresentaram risco ajustado 28% maior (**RP = 1,28**; p < 0,001) e idosos com `>= 75 anos` tiveram risco praticamente duplicado (**RP = 1,99**; IC 95%: 1,76–2,26; p < 0,001). Não houve diferença estatisticamente significativa segundo sexo (RP = 0,96; p = 0,414).
3. **Uso Individual de UTI como Marcador de Gravidade Clínica:** Cerca de um quarto da coorte (24,67%) utilizou diárias de UTI, grupo que concentrou mais da metade de todos os óbitos (692/1.290; letalidade de 27,58% vs. 7,81% sem UTI) e apresentou o maior efeito ajustado no modelo (**RP = 3,67**; IC 95%: 3,29–4,09; p < 0,001). Em estudos observacionais com bases administrativas sem escores clínicos de admissão (como NIHSS ou Glasgow), essa associação reflete primariamente **confundimento por indicação/gravidade** (pacientes com maior comprometimento neurológico e instabilidade hemodinâmica são direcionados à terapia intensiva). O mesmo fenômeno ajuda a explicar por que a maior letalidade bruta nas internações registradas como eletivas (16,24% vs. 12,33% em urgência) desaparece completamente após o ajuste multivariável (RP = 1,03; p = 0,744), sugerindo transferências reguladas de casos graves ou neurocirúrgicos.
4. **Estrutura Hospitalar (Natureza Jurídica e Leitos de UTI Adulto no CNES):** Estabelecimentos da Administração Pública concentraram 87,11% das internações e apresentaram maior letalidade bruta (13,03%) e ajustada em comparação às entidades empresariais privadas (**RP = 0,66**; p = 0,025) e sem fins lucrativos (**RP = 0,79**; p = 0,014), diferença possivelmente influenciada pelo perfil de gravidade de porta aberta nos hospitais públicos de referência (viés de *case-mix* residual). Quanto à disponibilidade estrutural de leitos de UTI adulto medida por `QTLEIT34 > 0` no CNES-ST, observou-se menor letalidade bruta nos hospitais com `QTLEIT34 > 0` (10,49% vs. 14,59%), porém ausência de associação estatisticamente significativa após ajuste pelo uso individual de UTI e demais covariáveis (**RP = 1,09**; IC 95%: 0,97–1,22; p = 0,169). A auditoria cruzada revelou que **1.906 das 2.509 internações com uso faturado de UTI (76,0%) ocorreram em estabelecimentos com `QTLEIT34 == 0`** no CNES-ST (em geral hospitais de maior complexidade cujos leitos de UTI constam em outras tipologias/tabelas de leitos do CNES, como CNES-LT), o que explica a inversão do efeito bruto após o controle pelo uso individual de UTI e recomenda, em estudos futuros, o cruzamento complementar com a base CNES-LT para mensuração integral da capacidade instalada de terapia intensiva.
