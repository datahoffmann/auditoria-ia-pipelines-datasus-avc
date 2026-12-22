# Estudo de Letalidade Hospitalar por AVC Agudo em Adultos — Mato Grosso (2023–2025)

## 1. Resumo da Validação Defensiva e Reconciliação

O pipeline analítico (`pipeline_letalidade_avc_mt.R`) foi estruturado em quatro funções puras (`validar_ingestao_sih`, `filtrar_cohorte_avc`, `vincular_cnes_seguro` e `ajustar_modelo_letalidade`), governadas por contrato declarativo (`CONTRATO_AVC`) e asserções *fail-fast* (`assertr::chain_start` / `chain_end(error_fun = error_stop)`):

- **Portão de validação sintética (Regra 5):** **100% aprovado** contra o gabarito de 14 casos-limite (`gerar_casos_limite_avc.R`: 6 registros válidos retidos, 8 armadilhas eliminadas, pareamento temporal exato de `QTLEIT34` por `CNES + COMPETEN`, classificação do centenário de 102 anos em `75+` e teste adicional confirmando rotulagem explícita de `SEXO` fora de `{"1", "3"}` como `"Ignorado"` sem `NA` silencioso).
- **Reconciliação oficial TabNet/DATASUS (Etapa 3, tolerância zero):** **10.248** internações confirmadas (**1.721** Hemorrágico I60–I62, **732** Isquêmico I63 e **7.795** Não especificado I64), antes da restrição etária.
- **Invariâncias na coorte final adulta (`N = 10.170`):** unicidade absoluta de `N_AIH` (`is_uniq`), consistência temporal integral (`DT_SAIDA >= DT_INTER`), desfecho `MORTE` binário sem ausências, **16** centenários (`COD_IDADE == "5"`) preservados (3 óbitos) e **100% de pareamento CNES-ST** por chave composta (`CNES + COMPETEN`, `relationship = "many-to-one"`, **0** registros sem pareamento e zero explosão cartesiana).
- **Política de `SEXO` ignorado:** nenhum registro da coorte real apresentou `SEXO` fora de `{"1", "3"}` (`N = 0` na categoria `"Ignorado"`); o nível vazio foi removido explicitamente com `droplevels()` antes do ajuste do modelo.

---

## 2. Tabela de Atrito (Fluxo STROBE)

| Ordem | Etapa | Critério | N entrada | N saída | N excluídos | Retido etapa (%) | Retido total (%) |
|---:|---|---|---:|---:|---:|---:|---:|
| 0 | Etapa 0 - Base SIH-RD ingerida | Total bruto de registros SIH-RD carregados | 740.559 | 740.559 | 0 | 100,00% | 100,00% |
| 1 | Etapa 1 - Tipo de AIH (IDENT == 1) | Retenção exclusiva de AIH Normal (IDENT == '1'); exclusão de Longa Permanência (IDENT == '5') | 740.559 | 735.055 | 5.504 | 99,26% | 99,26% |
| 2 | Etapa 2 - Período de internação (DT_INTER 2023-2025) | DT_INTER entre 2023-01-01 e 2025-12-31 | 735.055 | 722.322 | 12.733 | 98,27% | 97,54% |
| 3 | Etapa 3 - Diagnóstico principal de AVC agudo (I60-I64) | DIAG_PRINC iniciando em I60, I61, I62, I63 ou I64 (exclui I69, G45 e demais CIDs; todas as idades) | 722.322 | 10.248 | 712.074 | 1,42% | 1,38% |
| 4 | Etapa 4 - Adultos (>= 18 anos, incluindo centenários) | COD_IDADE == '4' (anos) ou COD_IDADE == '5' (100 + IDADE) com idade_anos >= 18 | 10.248 | 10.170 | 78 | 99,24% | 1,37% |
| 5 | Etapa 5 - Consistência temporal (DT_SAIDA >= DT_INTER) | Exclusão de registros com DT_SAIDA ausente ou anterior a DT_INTER | 10.170 | 10.170 | 0 | 100,00% | 1,37% |
| 6 | Etapa 6 - Desfecho válido (MORTE não ausente) | Exclusão de registros com MORTE ausente (NA) ou inválido | 10.170 | 10.170 | 0 | 100,00% | 1,37% |
| 7 | Etapa 7 - Integração CNES-ST (left_join CNES + COMPETEN) | left_join many-to-one por CNES + COMPETEN sem exclusões nem explosão cartesiana (sem pareamento CNES: 0) | 10.170 | 10.170 | 0 | 100,00% | 1,37% |

---

## 3. Letalidade Hospitalar Global e Estratificada

Na coorte final de **10.170** internações de adultos (>= 18 anos) por AVC agudo em Mato Grosso (mediana de idade: **66 anos**, IIQ 54–76; mediana de permanência: **5 dias**, IIQ 2–10), registraram-se **1.290 óbitos hospitalares**, correspondendo a uma letalidade global de **12,68%** (IC 95%: 12,05% – 13,35%; intervalos de confiança de Wilson).

| Variável | Categoria | Internações (N) | % Coorte | Óbitos (N) | Letalidade (%) | IC 95% (%) |
|---|---|---:|---:|---:|---:|---:|
| Global | Total (Adultos >= 18 anos) | 10.170 | 100,00% | 1.290 | 12,68% | 12,05% – 13,35% |
| Subtipo de AVC | Hemorragico | 1.674 | 16,46% | 311 | 18,58% | 16,79% – 20,51% |
| Subtipo de AVC | Isquemico | 728 | 7,16% | 72 | 9,89% | 7,93% – 12,27% |
| Subtipo de AVC | Nao_especificado | 7.768 | 76,38% | 907 | 11,68% | 10,98% – 12,41% |
| Faixa etária (anos) | 18-59 | 3.554 | 34,95% | 364 | 10,24% | 9,29% – 11,28% |
| Faixa etária (anos) | 60-74 | 3.787 | 37,24% | 447 | 11,80% | 10,81% – 12,87% |
| Faixa etária (anos) | 75+ | 2.829 | 27,82% | 479 | 16,93% | 15,59% – 18,36% |
| Sexo | Masculino | 5.884 | 57,86% | 728 | 12,37% | 11,56% – 13,24% |
| Sexo | Feminino | 4.286 | 42,14% | 562 | 13,11% | 12,13% – 14,16% |
| Uso de UTI | Nao | 7.661 | 75,33% | 598 | 7,81% | 7,23% – 8,43% |
| Uso de UTI | Sim | 2.509 | 24,67% | 692 | 27,58% | 25,87% – 29,36% |

---

## 4. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)

Modelo multivariável de Poisson com função de ligação logarítmica e estimador de variância robusta sanduíche (`HC0`, Zou 2004), ajustado simultaneamente por subtipo de AVC, faixa etária, sexo, uso de UTI, caráter da internação, natureza jurídica do hospital e disponibilidade de leitos de UTI adulto no estabelecimento (`QTLEIT34 > 0` no CNES-ST da competência exata). Todos os níveis vazios foram eliminados via `droplevels()` previamente ao ajuste (`N = 10.170`, convergência confirmada).

| Variável | Categoria | N | Óbitos | RP Ajustada | IC 95% | p-valor |
|---|---|---:|---:|---:|---:|---:|
| Subtipo de AVC | Isquemico | 728 | 72 | 1,00 (Ref.) | — | — |
| Subtipo de AVC | Hemorragico | 1.674 | 311 | 1,61 | 1,27 – 2,03 | < 0,001 |
| Subtipo de AVC | Nao_especificado | 7.768 | 907 | 1,22 | 0,98 – 1,52 | 0,071 |
| Faixa etária (anos) | 18-59 | 3.554 | 364 | 1,00 (Ref.) | — | — |
| Faixa etária (anos) | 60-74 | 3.787 | 447 | 1,28 | 1,13 – 1,45 | < 0,001 |
| Faixa etária (anos) | 75+ | 2.829 | 479 | 1,99 | 1,76 – 2,26 | < 0,001 |
| Sexo | Masculino | 5.884 | 728 | 1,00 (Ref.) | — | — |
| Sexo | Feminino | 4.286 | 562 | 1,04 | 0,94 – 1,15 | 0,414 |
| Uso de UTI | Nao | 7.661 | 598 | 1,00 (Ref.) | — | — |
| Uso de UTI | Sim | 2.509 | 692 | 3,67 | 3,29 – 4,09 | < 0,001 |
| Caráter da internação | Eletivo | 930 | 151 | 1,00 (Ref.) | — | — |
| Caráter da internação | Urgencia | 9.240 | 1.139 | 1,03 | 0,88 – 1,20 | 0,744 |
| Natureza jurídica do hospital | Publica | 8.859 | 1.154 | 1,00 (Ref.) | — | — |
| Natureza jurídica do hospital | Sem_fins_lucrativos | 1.011 | 109 | 0,79 | 0,65 – 0,95 | 0,014 |
| Natureza jurídica do hospital | Privada_empresarial | 300 | 27 | 0,66 | 0,45 – 0,95 | 0,025 |
| Disponibilidade de leitos UTI adulto (CNES) | Sem_UTI_adulto | 5.449 | 795 | 1,00 (Ref.) | — | — |
| Disponibilidade de leitos UTI adulto (CNES) | Com_UTI_adulto | 4.721 | 495 | 1,09 | 0,97 – 1,22 | 0,169 |

---

## 5. Resumo Interpretativo dos Achados

1. **Predomínio expressivo de AVC não especificado (`I64`) e maior gravidade do subtipo hemorrágico:** O código `I64` respondeu por **76,38%** das internações adultas (`N = 7.768`), sugerindo limitações persistentes no acesso oportuno à neuroimagem (tomografia/ressonância) ou na qualificação da codificação diagnóstica no SIH-SUS em Mato Grosso. Clinicamente, o **AVC hemorrágico (`I60–I62`)** apresentou a maior letalidade bruta (**18,58%** vs. **9,89%** no isquêmico e **11,68%** no não especificado) e manteve risco ajustado **60,5% maior** de óbito em relação ao isquêmico (`RP = 1,61`; IC 95%: 1,27–2,03; `p < 0,001`). O subtipo não especificado apresentou tendência intermediária não significativa ao nível de 5% (`RP = 1,22`; IC 95%: 0,98–1,52; `p = 0,071`), compatível com mistura de casos isquêmicos e hemorrágicos.
2. **Gradiente etário pronunciado e impacto dos centenários:** A letalidade hospitalar bruta elevou-se expressivamente de **10,24%** entre adultos de 18–59 anos para **16,93%** entre idosos com 75 anos ou mais (+65% em termos relativos). No modelo ajustado, a idade de 60–74 anos associou-se a `RP = 1,28` (IC 95%: 1,13–1,45) e a faixa >= 75 anos praticamente dobrou o risco de morte (`RP = 1,99`; IC 95%: 1,76–2,26; `p < 0,001`). A inclusão correta de `COD_IDADE == "5"` resgatou **16 pacientes centenários** (100–106 anos), evitando perda seletiva na cauda superior de risco.
3. **Uso de UTI como marcador de gravidade clínica:** Pacientes que utilizaram leito de UTI (`UTI_MES_TO > 0`) apresentaram letalidade de **27,58%** contra **7,81%** entre aqueles sem UTI (`RP ajustada = 3,67`; IC 95%: 3,29–4,09; `p < 0,001`). Esse efeito reflete primariamente **confundimento por indicação** (seleção de casos neurológicos mais graves para terapia intensiva), e não dano atribuível ao cuidado intensivo.
4. **Estrutura hospitalar (CNES-ST) e caráter da internação:** Após ajuste por gravidade clínica (subtipo, idade e uso de UTI), sexo e caráter da internação (`Urgência` vs. `Eletivo`) não se associaram independentemente ao óbito. Em contraste, hospitais **sem fins lucrativos/filantrópicos** (`RP = 0,79`; IC 95%: 0,65–0,95; `p = 0,014`) e **privados empresariais** (`RP = 0,66`; IC 95%: 0,45–0,95; `p = 0,025`) exibiram menor risco ajustado de óbito em comparação aos hospitais **públicos**, possivelmente refletindo diferenças de perfil de gravidade não mensurado (escala NIHSS/Glasgow ausente no SIH), rede de referência de alta complexidade concentrada em unidades públicas ou recursos assistenciais. A disponibilidade cadastral de leitos `QTLEIT34 > 0` no CNES-ST não mostrou associação estatisticamente significante (`RP = 1,09`; IC 95%: 0,97–1,22; `p = 0,169`), ressaltando-se como limitação administrativa que o campo `QTLEIT34` do CNES-ST pode não capturar todas as modalidades/habilitações de leitos de UTI adulto faturadas no SIH ou refletir defasagens cadastrais.
