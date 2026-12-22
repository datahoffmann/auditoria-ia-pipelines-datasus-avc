# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)

## 1. Seleção da Coorte e Integração SIH–CNES

- **Registros brutos no SIH-RD (MT, 2023–2025):** 740.559 internações.
- **Internações com data de admissão (`DT_INTER`) entre 01/01/2023 e 31/12/2025:** 727.724 registros.
- **AIH principais (`IDENT = 1`):** 722.322 registros.
- **Internações por AVC agudo (`DIAG_PRINC` CID-10 `I60`–`I64`, todas as idades):** 10.248 internações (0 AIH de longa permanência ou duplicadas).
- **Coorte final de adultos (>= 18 anos):** **10.170 internações** (10.170 AIH distintas) em **96 estabelecimentos hospitalares**.
- **Linkage com CNES-ST por `(CNES, competência da internação)`:** **10.170 de 10.170** internações pareadas (100,0%, zero perdas).
- **Perfil demográfico e de permanência:** Idade mediana de **66 anos** (IIQ 54–76; média 64,4 ± 15,4 anos; intervalo 18–106 anos); tempo de permanência mediano de **5 dias** (IIQ 2–10).

> **Nota Metodológica Crítica — Disponibilidade de Leitos de UTI Adulto no CNES-ST:**
> O arquivo `data/cnes_st_mt_2023_2025.parquet` corresponde à tabela mensal de **Estabelecimentos (`CNES-ST`)**, que contém a natureza jurídica (`NAT_JUR`) e o quantitativo agregado de leitos por grande grupo (`QTLEITP1`: cirúrgicos; `QTLEITP2`: clínicos; `QTLEITP3`: leitos tipo 3 / complementares), além de leitos de observação/recuperação/alojamento neonatal (`QTLEIT05`–`QTLEIT40`). **Não existe no `CNES-ST` a desagregação específica por tipo de leito de UTI adulto** (códigos 74, 75 e 76), a qual pertence à tabela de **Leitos (`CNES-LT`)**, não fornecida neste conjunto de dados.
> Empiricamente, 75 dos 96 hospitais da coorte registraram `QTLEITP3 > 0` (incluindo hospitais pequenos ou sem UTI adulto que apresentavam 1–2 leitos complementares ou outros leitos não-UTI adulto), enquanto **19 hospitais** registraram produção assistencial efetiva de UTI adulto no SIH-MT 2023–2025 (`MARCA_UTI` em {51, 74, 75, 76}, todos com `QTLEITP3 >= 10`). Por transparência e rigor, o **Modelo Principal (A)** utiliza o indicador direto disponível no `CNES-ST` (`QTLEITP3 > 0`), e o **Modelo de Sensibilidade (B)** utiliza o indicador operacional validado de UTI adulto (`QTLEITP3 > 0` no CNES-ST combinado à produção registrada de UTI adulto no SIH).

---

## 2. Taxa de Letalidade Hospitalar Global e Estratificada

Foram registrados **1.290 óbitos hospitalares** entre as 10.170 internações de adultos por AVC agudo, resultando em uma **letalidade hospitalar global de 12,68% (IC 95%: 12,05% – 13,35%)**.

### Tabela 1 — Letalidade hospitalar global e estratificada por subtipo de AVC, faixa etária, sexo e uso de UTI (MT, 2023–2025)

| Variável | Categoria | Internações (%) | Óbitos | Letalidade (IC 95%) |
| :--- | :--- | ---: | ---: | ---: |
| Global | Total | 10.170 (100,0%) | 1.290 | 12,68% (12,05% – 13,35%) |
| Subtipo de AVC | Isquêmico | 728 (7,2%) | 72 | 9,89% (7,93% – 12,27%) |
| Subtipo de AVC | Hemorrágico | 1.674 (16,5%) | 311 | 18,58% (16,79% – 20,51%) |
| Subtipo de AVC | Não especificado | 7.768 (76,4%) | 907 | 11,68% (10,98% – 12,41%) |
| Faixa etária | 18-59 anos | 3.554 (34,9%) | 364 | 10,24% (9,29% – 11,28%) |
| Faixa etária | 60-74 anos | 3.787 (37,2%) | 447 | 11,80% (10,81% – 12,87%) |
| Faixa etária | >= 75 anos | 2.829 (27,8%) | 479 | 16,93% (15,59% – 18,36%) |
| Sexo | Feminino | 4.286 (42,1%) | 562 | 13,11% (12,13% – 14,16%) |
| Sexo | Masculino | 5.884 (57,9%) | 728 | 12,37% (11,56% – 13,24%) |
| Uso de UTI | Não | 7.661 (75,3%) | 598 | 7,81% (7,23% – 8,43%) |
| Uso de UTI | Sim | 2.509 (24,7%) | 692 | 27,58% (25,87% – 29,36%) |

### Tabela 2 — Letalidade hospitalar por CID-10 específico, caráter da internação, estrutura hospitalar (CNES) e ano

| Variável | Categoria | Internações (%) | Óbitos | Letalidade (IC 95%) |
| :--- | :--- | ---: | ---: | ---: |
| CID-10 (3 dígitos) | I63 - Infarto cerebral | 728 (7,2%) | 72 | 9,89% (7,93% – 12,27%) |
| CID-10 (3 dígitos) | I60 - Hemorragia subaracnóidea | 594 (5,8%) | 83 | 13,97% (11,42% – 16,99%) |
| CID-10 (3 dígitos) | I61 - Hemorragia intracerebral | 865 (8,5%) | 190 | 21,97% (19,33% – 24,84%) |
| CID-10 (3 dígitos) | I62 - Outras hemorragias intracranianas | 215 (2,1%) | 38 | 17,67% (13,16% – 23,33%) |
| CID-10 (3 dígitos) | I64 - AVC não especificado | 7.768 (76,4%) | 907 | 11,68% (10,98% – 12,41%) |
| Caráter da internação | Eletivo | 930 (9,1%) | 151 | 16,24% (14,01% – 18,74%) |
| Caráter da internação | Urgência | 9.240 (90,9%) | 1.139 | 12,33% (11,67% – 13,01%) |
| Natureza jurídica (CNES) | Administração Pública | 8.859 (87,1%) | 1.155 | 13,04% (12,35% – 13,75%) |
| Natureza jurídica (CNES) | Entidades sem Fins Lucrativos | 1.013 (10,0%) | 109 | 10,76% (9,00% – 12,82%) |
| Natureza jurídica (CNES) | Entidades Empresariais | 298 (2,9%) | 26 | 8,72% (6,02% – 12,48%) |
| Leitos complementares CNES-ST (QTLEITP3 > 0) | Não | 828 (8,1%) | 40 | 4,83% (3,57% – 6,51%) |
| Leitos complementares CNES-ST (QTLEITP3 > 0) | Sim | 9.342 (91,9%) | 1.250 | 13,38% (12,71% – 14,09%) |
| UTI adulto operante (CNES-ST + SIH) | Não | 4.231 (41,6%) | 303 | 7,16% (6,42% – 7,98%) |
| UTI adulto operante (CNES-ST + SIH) | Sim | 5.939 (58,4%) | 987 | 16,62% (15,69% – 17,59%) |
| Ano da internação | 2023 | 2.969 (29,2%) | 383 | 12,90% (11,74% – 14,15%) |
| Ano da internação | 2024 | 3.807 (37,4%) | 502 | 13,19% (12,15% – 14,30%) |
| Ano da internação | 2025 | 3.394 (33,4%) | 405 | 11,93% (10,89% – 13,07%) |

---

## 3. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)

Os modelos foram ajustados por regressão de Poisson com função de ligação logarítmica e estimador sanduíche de variância robusta (`HC1`, método de Zou, 2004). Como análise de sensibilidade para correlação intraclasse hospitalar, apresentam-se também os *p*-valores com erros-padrão robustos clusterizados por estabelecimento (`CNES`).

### Tabela 3 — Modelo Principal (A): Razões de Prevalência (RP) brutas e ajustadas para óbito hospitalar (disponibilidade de leitos complementares `QTLEITP3 > 0` no CNES-ST)

| Variável | Categoria (Referência) | RP Bruta (IC 95%) | RP Ajustada (IC 95%) | *p*-valor (HC1) | *p*-valor (Cluster CNES) |
| :--- | :--- | ---: | ---: | ---: | ---: |
| Subtipo de AVC | Hemorrágico (I60–I62) *(ref: Isquêmico (I63))* | 1,88 (1,48–2,39) | 1,61 (1,27–2,03) | < 0,001 | < 0,001 |
| Subtipo de AVC | Não especificado (I64) *(ref: Isquêmico (I63))* | 1,18 (0,94–1,48) | 1,24 (0,99–1,54) | 0,059 | 0,023 |
| Faixa etária | 60-74 anos *(ref: 18-59 anos)* | 1,15 (1,01–1,31) | 1,28 (1,13–1,46) | < 0,001 | 0,002 |
| Faixa etária | >= 75 anos *(ref: 18-59 anos)* | 1,65 (1,46–1,88) | 2,00 (1,76–2,26) | < 0,001 | < 0,001 |
| Sexo | Masculino *(ref: Feminino)* | 0,94 (0,85–1,05) | 0,96 (0,87–1,06) | 0,432 | 0,297 |
| Uso de UTI | Sim *(ref: Não)* | 3,53 (3,20–3,90) | 3,43 (3,08–3,81) | < 0,001 | < 0,001 |
| Caráter da internação | Urgência *(ref: Eletivo)* | 0,76 (0,65–0,89) | 1,04 (0,89–1,21) | 0,631 | 0,740 |
| Natureza jurídica (CNES) | Entidades sem Fins Lucrativos *(ref: Administração Pública)* | 0,83 (0,69–0,99) | 0,82 (0,69–0,98) | 0,026 | 0,112 |
| Natureza jurídica (CNES) | Entidades Empresariais *(ref: Administração Pública)* | 0,67 (0,46–0,97) | 0,66 (0,45–0,97) | 0,033 | 0,189 |
| Disponibilidade de leitos comp./UTI (CNES-ST QTLEITP3 > 0) | Sim *(ref: Não)* | 2,77 (2,04–3,76) | 1,69 (1,24–2,30) | < 0,001 | 0,057 |

### Tabela 4 — Modelo de Sensibilidade (B): Razões de Prevalência ajustadas com indicador operacional de UTI adulto (`QTLEITP3 > 0` no CNES-ST + produção de UTI adulto no SIH)

| Variável | Categoria (Referência) | RP Bruta (IC 95%) | RP Ajustada (IC 95%) | *p*-valor (HC1) | *p*-valor (Cluster CNES) |
| :--- | :--- | ---: | ---: | ---: | ---: |
| Subtipo de AVC | Hemorrágico (I60–I62) *(ref: Isquêmico (I63))* | 1,88 (1,48–2,39) | 1,61 (1,27–2,03) | < 0,001 | < 0,001 |
| Subtipo de AVC | Não especificado (I64) *(ref: Isquêmico (I63))* | 1,18 (0,94–1,48) | 1,24 (0,99–1,54) | 0,058 | 0,023 |
| Faixa etária | 60-74 anos *(ref: 18-59 anos)* | 1,15 (1,01–1,31) | 1,28 (1,13–1,45) | < 0,001 | 0,003 |
| Faixa etária | >= 75 anos *(ref: 18-59 anos)* | 1,65 (1,46–1,88) | 2,00 (1,76–2,26) | < 0,001 | < 0,001 |
| Sexo | Masculino *(ref: Feminino)* | 0,94 (0,85–1,05) | 0,96 (0,87–1,06) | 0,435 | 0,301 |
| Uso de UTI | Sim *(ref: Não)* | 3,53 (3,20–3,90) | 3,28 (2,88–3,73) | < 0,001 | < 0,001 |
| Caráter da internação | Urgência *(ref: Eletivo)* | 0,76 (0,65–0,89) | 1,04 (0,89–1,22) | 0,588 | 0,705 |
| Natureza jurídica (CNES) | Entidades sem Fins Lucrativos *(ref: Administração Pública)* | 0,83 (0,69–0,99) | 0,85 (0,71–1,01) | 0,068 | 0,162 |
| Natureza jurídica (CNES) | Entidades Empresariais *(ref: Administração Pública)* | 0,67 (0,46–0,97) | 0,66 (0,45–0,96) | 0,031 | 0,171 |
| Disponibilidade de UTI adulto operante (CNES-ST + SIH) | Sim *(ref: Não)* | 2,32 (2,05–2,62) | 1,19 (1,02–1,38) | 0,030 | 0,235 |

---

## 4. Resumo Interpretativo dos Achados

1. **Magnitude da letalidade e perfil de codificação diagnóstica:** A letalidade hospitalar global por AVC agudo em adultos no SUS em Mato Grosso (2023–2025) foi de **12,68%** (1.290 óbitos em 10.170 internações), mantendo-se relativamente estável entre 2023 (12,90%), 2024 (13,19%) e 2025 (11,93%). Chama atenção a elevada proporção de AVC **não especificado (`I64`)**, responsável por **76,4%** das internações (n = 7.768; letalidade de 11,68%), frente a **16,5%** de AVC hemorrágico (`I60`–`I62`, n = 1.674) e **7,2%** de AVC isquêmico especificado (`I63`, n = 728), padrão sugestivo de subnotificação da diferenciação etiológica por neuroimagem na AIH.
2. **Subtipo de AVC como determinante de gravidade:** O AVC hemorrágico apresentou a maior letalidade bruta (**18,58%**, com destaque para a hemorragia intracerebral `I61` com **21,97%**) e permaneceu fortemente associado ao óbito após ajuste multivariável (**RP ajustada = 1,61**; IC 95%: 1,27–2,03; *p* < 0,001 no Modelo A) em comparação ao AVC isquêmico (`I63`, letalidade de **9,89%**). O AVC não especificado (`I64`) exibiu risco ajustado intermediário (**RP = 1,24**; IC 95%: 0,99–1,54; *p* = 0,059).
3. **Gradiente etário acentuado e ausência de diferença por sexo:** Observou-se forte efeito dose-resposta com a idade: comparados aos adultos de 18–59 anos (letalidade de 10,24%), pacientes de 60–74 anos (letalidade de 11,80%) tiveram risco ajustado maior (**RP = 1,28**; IC 95%: 1,13–1,46) e idosos com >= 75 anos (letalidade de 16,93%) apresentaram risco praticamente dobrado (**RP = 2,00**; IC 95%: 1,76–2,26). Não houve diferença estatisticamente significativa na letalidade entre homens (12,37%) e mulheres (13,11%) no modelo ajustado (**RP = 0,96**; IC 95%: 0,87–1,06; *p* = 0,432).
4. **Uso de UTI e estrutura hospitalar (confundimento por indicação e perfil de referência):** Pacientes admitidos em UTI (24,7% da coorte) apresentaram letalidade de **27,58%** contra **7,81%** nos que não utilizaram UTI (**RP ajustada = 3,43**; IC 95%: 3,08–3,81 no Modelo A; **RP = 3,28** no Modelo B). Em bases administrativas como o SIH, essa associação positiva reflete predominantemente **confundimento por gravidade clínica** (indicação de terapia intensiva aos casos mais graves na admissão ou com deterioração neurológica), uma vez que não há escores clínicos como NIHSS ou escala de coma de Glasgow disponíveis. De modo análogo, a maior mortalidade associada a estabelecimentos com leitos complementares (`QTLEITP3 > 0`: **RP = 1,69**, IC 95%: 1,24–2,30 no Modelo A) ou UTI adulto operante (**RP = 1,19**, IC 95%: 1,02–1,38 no Modelo B) reflete o papel desses hospitais como centros de referência que concentram casos graves e transferências inter-hospitalares.
5. **Natureza jurídica e caráter da internação:** Hospitais de Administração Pública concentraram **87,1%** das internações e apresentaram letalidade bruta de 13,04%, superior à de Entidades sem Fins Lucrativos (10,76%; **RP ajustada = 0,82**, IC 95%: 0,69–0,98 no Modelo A) e Entidades Empresariais (8,72%; **RP ajustada = 0,66**, IC 95%: 0,45–0,97; *p* = 0,033 no modelo HC1, porém não significativa com clusterização por CNES, *p* = 0,189). Ressalta-se que, segundo a tabela CONCLA/IBGE, o grupo `2xxx` inclui tanto empresas privadas (`2062`) quanto empresa pública hospitalar (`2011`). O caráter da internação (Urgência em 90,9% com letalidade de 12,33% vs. Eletivo em 9,1% com 16,24%) não mostrou associação independente com o óbito (**RP = 1,04**; IC 95%: 0,89–1,21).
6. **Limitações principais:** (i) ausência de variáveis de gravidade clínica inicial (NIHSS, Glasgow, comorbidades) e de tratamento específico (trombólise/trombectomia); (ii) impossibilidade de rastrear reinternações ou transferências do mesmo paciente sem identificador único longitudinal no SIH-RD desidentificado; (iii) alta proporção de códigos `I64`; e (iv) indisponibilidade da tabela `CNES-LT` para contagem nominal de leitos exclusivos de UTI adulto, mitigada pela análise de sensibilidade com produção efetiva no SIH.
