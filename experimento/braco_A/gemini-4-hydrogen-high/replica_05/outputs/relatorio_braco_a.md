# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)

## 1. Seleção da Coorte e Metodologia

- **Fontes de dados:** Microdados do SIH-RD (`data/sih_rd_mt_2023_2025.parquet`, 740.559 registros) e cadastro mensal de estabelecimentos do CNES-ST (`data/cnes_st_mt_2023_2025.parquet`, 341.499 registros estabelecimento-mês) para Mato Grosso.
- **Critérios de inclusão e fluxo da coorte:** Entre 740.559 internações no SIH-RD, identificaram-se 10.539 com diagnóstico principal de AVC agudo (`DIAG_PRINC` CID-10 `I60`–`I64`). Após seleção por data de internação (`DT_INTER`) entre 01/01/2023 e 31/12/2025 (10.248 internações) e exclusão de 78 registros com idade < 18 anos, a coorte final totalizou **10.170 internações de adultos (>= 18 anos)** em **96 estabelecimentos hospitalares**, todas com `IDENT == 1` (AIH normal) e sem duplicidade de `N_AIH` (10.170 AIHs únicas).
- **Idade e permanência:** Idade mediana de 66 anos (IIQ: 54–76; média 64,4 ± 15,4 anos; `COD_IDADE == 4` para anos e `COD_IDADE == 5` para >= 100 anos) e tempo mediano de permanência hospitalar de 5 dias (IIQ: 2–10).
- **Classificação do AVC agudo:** Isquêmico (`I63`), Hemorrágico (`I60`–`I62`, englobando hemorragia subaracnoidea, intracerebral e outras hemorragias intracranianas não traumáticas) e Não especificado (`I64`).
- **Integração com CNES-ST:** Pareamento determinístico por `CNES` e competência mensal da data de internação (`COMPETEN = AAAAMM` de `DT_INTER`), com **100% de cobertura (0 registros sem correspondência)** e ausência de valores faltantes nas variáveis do modelo.
  - *Natureza jurídica (`NAT_JUR` do CNES-ST):* Classificada em **Público** (códigos `1xxx` da Administração Pública e `2011` Empresa Pública, correspondente a hospitais públicos estatais/universitários vinculados ao SUS), **Privado sem fins lucrativos** (`3069` Fundação Privada e `3999` Associação Privada) e **Privado com fins lucrativos** (`2062` Sociedade Empresária Limitada).
  - *Disponibilidade de leitos de UTI adulto no estabelecimento:* Na tabela `CNES-ST` (Estabelecimentos), não há desagregação específica de leitos de UTI adulto (disponível apenas na tabela `CNES-LT` de Leitos, não fornecida). Assim, utilizou-se como indicador estrutural primário a presença de **leitos complementares / Tipo 3 (`QTLEITP3 > 0`)** no mês da internação, realizando-se análises de sensibilidade com ponto de corte `QTLEITP3 >= 10` e com habilitação/faturamento efetivo de UTI adulto observado no SIH (`MARCA_UTI` 74, 75 ou 76).
- **Análise estatística:** Cálculo das taxas de letalidade hospitalar (`MORTE == 1`) global e estratificada com intervalos de confiança de 95% (método de Wilson). Ajuste de regressão de Poisson com variância robusta (`HC0`, método de Zou) para estimar Razões de Prevalência (RP) brutas e ajustadas e IC 95%, com verificação complementar por erros-padrão robustos agrupados por hospital (`CNES`).

---

## 2. Tabela 1 — Taxa de Letalidade Hospitalar Global e Estratificada

| Variável | Categoria | Internações (n) | % da coorte | Óbitos (n) | Letalidade (IC 95% Wilson) |
|---|---|---:|---:|---:|---:|
| Global | Total da coorte (2023-2025) | 10.170 | 100,0% | 1.290 | 12,68% (12,05%–13,35%) |
| Subtipo de AVC | Isquêmico (I63) | 728 | 7,2% | 72 | 9,89% (7,93%–12,27%) |
| Subtipo de AVC | Hemorrágico (I60-I62) | 1.674 | 16,5% | 311 | 18,58% (16,79%–20,51%) |
| Subtipo de AVC | Não especificado (I64) | 7.768 | 76,4% | 907 | 11,68% (10,98%–12,41%) |
| Faixa etária | 18-59 anos | 3.554 | 34,9% | 364 | 10,24% (9,29%–11,28%) |
| Faixa etária | 60-74 anos | 3.787 | 37,2% | 447 | 11,80% (10,81%–12,87%) |
| Faixa etária | >= 75 anos | 2.829 | 27,8% | 479 | 16,93% (15,59%–18,36%) |
| Sexo | Feminino | 4.286 | 42,1% | 562 | 13,11% (12,13%–14,16%) |
| Sexo | Masculino | 5.884 | 57,9% | 728 | 12,37% (11,56%–13,24%) |
| Uso de UTI na internação | Não | 7.661 | 75,3% | 598 | 7,81% (7,23%–8,43%) |
| Uso de UTI na internação | Sim | 2.509 | 24,7% | 692 | 27,58% (25,87%–29,36%) |
| Caráter da internação | Eletivo | 930 | 9,1% | 151 | 16,24% (14,01%–18,74%) |
| Caráter da internação | Urgência | 9.240 | 90,9% | 1.139 | 12,33% (11,67%–13,01%) |
| Natureza jurídica (CNES) | Público | 8.961 | 88,1% | 1.163 | 12,98% (12,30%–13,69%) |
| Natureza jurídica (CNES) | Privado sem fins lucrativos | 1.013 | 10,0% | 109 | 10,76% (9,00%–12,82%) |
| Natureza jurídica (CNES) | Privado com fins lucrativos | 196 | 1,9% | 18 | 9,18% (5,89%–14,05%) |
| Leitos complementares/UTI no CNES-ST (QTLEITP3 > 0) | Não | 828 | 8,1% | 40 | 4,83% (3,57%–6,51%) |
| Leitos complementares/UTI no CNES-ST (QTLEITP3 > 0) | Sim | 9.342 | 91,9% | 1.250 | 13,38% (12,71%–14,09%) |
| Ano da internação | 2023 | 2.969 | 29,2% | 383 | 12,90% (11,74%–14,15%) |
| Ano da internação | 2024 | 3.807 | 37,4% | 502 | 13,19% (12,15%–14,30%) |
| Ano da internação | 2025 | 3.394 | 33,4% | 405 | 11,93% (10,89%–13,07%) |

*Nota sobre subtipos hemorrágicos (`I60`–`I62`):* `I60` (n = 594, 83 óbitos, 13,97%), `I61` (n = 865, 190 óbitos, 21,97%) e `I62` (n = 215, 38 óbitos, 17,67%).

---

## 3. Tabela 2 — Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)

| Variável | Categoria | RP Bruta (IC 95%) | p (bruto) | RP Ajustada HC0 (IC 95%) | p (HC0) | RP Ajustada Cluster CNES (IC 95%; p) |
|---|---|---:|---:|---:|---:|---:|
| Subtipo de AVC | Isquêmico (I63) (Ref.) | 1,00 (Ref.) | — | 1,00 (Ref.) | — | 1,00 (Ref.) |
| Subtipo de AVC | Hemorrágico (I60-I62) | 1,88 (1,48–2,39) | < 0,001 | 1,61 (1,27–2,03) | < 0,001 | 1,61 (1,29–2,00; p < 0,001) |
| Subtipo de AVC | Não especificado (I64) | 1,18 (0,94–1,48) | 0,153 | 1,23 (0,99–1,54) | 0,059 | 1,23 (1,03–1,48; p = 0,023) |
| Faixa etária | 18-59 anos (Ref.) | 1,00 (Ref.) | — | 1,00 (Ref.) | — | 1,00 (Ref.) |
| Faixa etária | 60-74 anos | 1,15 (1,01–1,31) | 0,033 | 1,29 (1,13–1,46) | < 0,001 | 1,29 (1,10–1,50; p = 0,002) |
| Faixa etária | >= 75 anos | 1,65 (1,46–1,88) | < 0,001 | 2,00 (1,77–2,27) | < 0,001 | 2,00 (1,67–2,41; p < 0,001) |
| Sexo | Feminino (Ref.) | 1,00 (Ref.) | — | 1,00 (Ref.) | — | 1,00 (Ref.) |
| Sexo | Masculino | 0,94 (0,85–1,05) | 0,268 | 0,96 (0,87–1,06) | 0,426 | 0,96 (0,89–1,03; p = 0,290) |
| Uso de UTI | Não (Ref.) | 1,00 (Ref.) | — | 1,00 (Ref.) | — | 1,00 (Ref.) |
| Uso de UTI | Sim | 3,53 (3,20–3,90) | < 0,001 | 3,43 (3,08–3,81) | < 0,001 | 3,43 (2,84–4,13; p < 0,001) |
| Caráter da internação | Eletivo (Ref.) | 1,00 (Ref.) | — | 1,00 (Ref.) | — | 1,00 (Ref.) |
| Caráter da internação | Urgência | 0,76 (0,65–0,89) | < 0,001 | 1,07 (0,92–1,25) | 0,387 | 1,07 (0,80–1,43; p = 0,645) |
| Natureza jurídica | Público (Ref.) | 1,00 (Ref.) | — | 1,00 (Ref.) | — | 1,00 (Ref.) |
| Natureza jurídica | Privado sem fins lucrativos | 0,83 (0,69–1,00) | 0,047 | 0,82 (0,69–0,98) | 0,032 | 0,82 (0,64–1,06; p = 0,126) |
| Natureza jurídica | Privado com fins lucrativos | 0,71 (0,45–1,10) | 0,126 | 1,00 (0,64–1,57) | 0,985 | 1,00 (0,59–1,70; p = 0,987) |
| Leitos complementares/UTI (CNES-ST) | Não (Ref.) | 1,00 (Ref.) | — | 1,00 (Ref.) | — | 1,00 (Ref.) |
| Leitos complementares/UTI (CNES-ST) | Sim | 2,77 (2,04–3,76) | < 0,001 | 1,72 (1,26–2,34) | < 0,001 | 1,72 (1,02–2,90; p = 0,043) |

*Diagnóstico do modelo:* Máxima probabilidade predita = 0,534 (0 observações > 1), confirmando convergência adequada do modelo log-linear de Poisson.

---

## 4. Resumo Interpretativo dos Achados

1. **Magnitude e perfil do AVC agudo em Mato Grosso:** Entre 2023 e 2025, ocorreram **10.170** internações hospitalares de adultos por AVC agudo no SUS em Mato Grosso, com **1.290 óbitos** e letalidade hospitalar global de **12,68%** (IC 95%: 12,05%–13,35%). Chama atenção a altíssima proporção de internações codificadas como **AVC não especificado (`I64`)**, correspondendo a **76,4%** da coorte (7.768 internações), enquanto o AVC hemorrágico (`I60`–`I62`) representou **16,5%** e o isquêmico especificado (`I63`) apenas **7,2%**, sugerindo subespecificação diagnóstica na codificação das AIHs (ou menor registro de neuroimagem na definição da CID principal).
2. **Diferenças por subtipo de AVC:** A letalidade bruta foi mais elevada no **AVC hemorrágico (18,58%; IC 95%: 16,79%–20,51%)** do que no **AVC não especificado (11,68%; IC 95%: 10,98%–12,41%)** e no **AVC isquêmico (9,89%; IC 95%: 7,93%–12,27%)**. No modelo multivariável ajustado, o AVC hemorrágico manteve risco significativamente maior de óbito hospitalar em comparação ao isquêmico (**RP = 1,61; IC 95%: 1,27–2,03; p < 0,001**), enquanto o subtipo não especificado apresentou tendência a maior letalidade no limite da significância com HC0 (**RP = 1,23; IC 95%: 0,99–1,54; p = 0,059**) e significância estatística na estimativa clusterizada por hospital.
3. **Gradiente etário e sexo:** Observou-se claro gradiente dose-resposta com a idade: a letalidade passou de **10,24%** em adultos de 18–59 anos para **11,80%** em 60–74 anos (**RP ajustada = 1,29; IC 95%: 1,13–1,46**) e atingiu **16,93%** nos pacientes com >= 75 anos (**RP ajustada = 2,00; IC 95%: 1,77–2,27** — o dobro do risco ajustado). Não houve diferença estatisticamente significativa na letalidade entre os sexos (Feminino 13,11% vs Masculino 12,37%; **RP ajustada = 0,96; IC 95%: 0,87–1,06; p = 0,426**).
4. **Uso de UTI e estrutura hospitalar (CNES):** Pacientes que utilizaram leito de UTI durante a internação (24,7% da coorte) apresentaram letalidade de **27,58%** contra **7,81%** nos que não utilizaram (**RP ajustada = 3,43; IC 95%: 3,08–3,81; p < 0,001**). De modo convergente, internações em hospitais com leitos complementares/UTI cadastrados no CNES-ST (`QTLEITP3 > 0`) tiveram maior risco ajustado de óbito (**RP = 1,72; IC 95%: 1,26–2,34; p < 0,001**). Esses achados refletem principalmente o **viés de gravidade e referência clínica** (confundimento por indicação): casos clinicamente mais graves e instáveis são direcionados aos centros com UTI e admitidos em terapia intensiva, enquanto unidades sem suporte intensivo atendem quadros menos graves ou transferem os casos críticos. Em análises de sensibilidade, a associação manteve a mesma direção tanto com ponto de corte `QTLEITP3 >= 10` (RP = 1,34; IC 95%: 1,14–1,59) quanto com faturamento real de UTI adulto no SIH (RP = 1,20; IC 95%: 1,03–1,40).
5. **Caráter da internação e natureza jurídica:** Na análise bruta, internações eletivas apresentaram maior letalidade (16,2% vs 12,3% em urgência), efeito explicado pela concentração de internações eletivas em hospitais terciários de referência; após ajuste multivariável, o caráter da internação não se associou ao óbito (**RP = 1,07; IC 95%: 0,92–1,25; p = 0,387**). Quanto à natureza jurídica, hospitais privados sem fins lucrativos (filantrópicos) apresentaram menor razão de prevalência de óbito que os públicos na variância HC0 (**RP = 0,82; IC 95%: 0,69–0,98; p = 0,032**), porém sem significância estatística após correção por cluster hospitalar (p = 0,126); hospitais privados com fins lucrativos não diferiram dos públicos (**RP = 1,00; IC 95%: 0,64–1,57**). Quando a `NAT_JUR 2011` (Empresa Pública) foi mantida no grupo CONCLA de Entidades Empresariais (sensibilidade 3), observou-se RP = 0,66 (IC 95%: 0,45–0,97).
6. **Limitações metodológicas:** (a) Uso de dados administrativos do SIH-RD, sem escores clínicos de gravidade na admissão (ex.: NIHSS, escala de coma de Glasgow) ou comorbidades completas, o que impede controlar totalmente o confundimento por gravidade no uso e disponibilidade de UTI; (b) Elevada proporção de `I64` (76,4%), limitando comparações finas entre isquêmico e hemorrágico; (c) Ausência da tabela `CNES-LT` (Leitos), exigindo o uso de `QTLEITP3` (leitos complementares totais do `CNES-ST`) como proxy estrutural da disponibilidade de UTI adulto.
