# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)

## 1. Delineamento e Preparação da Coorte

Foi conduzido um estudo transversal analítico com base nos microdados de internações hospitalares do Sistema de Informações Hospitalares do SUS (**SIH-RD**, `data/sih_rd_mt_2023_2025.parquet`; 740.559 AIHs) integrados ao Cadastro Nacional de Estabelecimentos de Saúde (**CNES-ST**, `data/cnes_st_mt_2023_2025.parquet`; 341.499 registros mensais) para o Estado de Mato Grosso (MT).

### Critérios de seleção e vinculação
- **Definição de caso (AVC agudo):** diagnóstico principal (`DIAG_PRINC`) nos códigos CID-10 **I60 a I64** (10.539 registros iniciais). Foram excluídos ataque isquêmico transitório (`G45`) e doenças cerebrovasculares crônicas/sequelas (`I65–I69`).
- **Janela temporal pela data de internação (`DT_INTER`):** `01/01/2023` a `31/12/2025`, excluindo 291 internações ocorridas em 2022 que constavam nas competências de faturamento de 2023 (subtotal = 10.248).
- **População adulta (>= 18 anos):** idade reconstruída a partir de `COD_IDADE` e `IDADE` (preservando os 16 pacientes centenários codificados com `COD_IDADE == "5"`, validados contra `DT_INTER - NASC` com 100% de concordância), excluindo 78 internações pediátricas.
- **Coorte final:** **10.170 internações** de adultos por AVC agudo (100% AIHs únicas `N_AIH` e tipo normal `IDENT == "1"`), distribuídas em **96 estabelecimentos hospitalares**. A idade média foi de 64,4 anos (DP = 15,4; mediana = 66, IIQ = 54–76) e o tempo mediano de permanência foi de 5 dias (IIQ = 2–10).
- **Vinculação SIH-RD × CNES-ST:** realizada por chave composta exata `CNES` + competência mensal da internação (`AAAAMM` de `DT_INTER` = `COMPETEN`), atingindo **100,0% de pareamento** (10.170/10.170).

### Nota Metodológica Crítica sobre Estrutura Hospitalar no CNES-ST
1. **Disponibilidade de leitos de UTI adulto (`CNES-ST` vs. `CNES-LT`):** O arquivo fornecido corresponde à tabela de **Estabelecimentos (`CNES-ST`)**, a qual **não contém a desagregação de leitos por tipo específico de UTI (como UTI Adulto Tipo I/II/III)** — informação disponível exclusivamente na tabela de Leitos (`CNES-LT`), ausente deste repositório. No `CNES-ST`, a variável estrutural mais próxima disponível é **`QTLEITP3`** (*quantidade de leitos tipo 3 — complementares existentes*), que agrega todos os leitos complementares (UTI adulto, UTI pediátrica, UTI neonatal, UCI e isolamento). Assim:
   - No **modelo principal**, utilizou-se `QTLEITP3 > 0` (CNES-ST) como *proxy* estrutural de disponibilidade de leitos complementares/UTI no estabelecimento (75 hospitais com `QTLEITP3 > 0` e 29 com `QTLEITP3 == 0` em ao menos uma competência, dos quais 8 alternaram de status ao longo de 2023–2025).
   - Como **análises de sensibilidade** para avaliar o impacto dessa limitação cadastral, testaram-se duas alternativas: (**S1**) disponibilidade efetiva de **UTI adulto SUS** inferida a partir de toda a base SIH-RD de MT (740.559 AIHs), identificando estabelecimentos com faturamento mensal de UTI adulto/coronariana (`MARCA_UTI` em `74, 75, 76, 85, 86, 01, 99` e `UTI_MES_TO > 0`; 20 hospitais), e (**S4**) corte estrutural `QTLEITP3 >= 10` no CNES-ST (evitando classificar pequenos hospitais com 1–4 leitos de isolamento/UCI como unidades com UTI).
2. **Natureza jurídica (`NAT_JUR` do CNES-ST):** Agrupada em **Público** (`1xxx` Administração Pública + `2011` Empresa Pública, n = 102, correspondente a hospitais públicos da administração indireta como EBSERH/Empresa Cuiabana de Saúde Pública), **Privado sem fins lucrativos** (`3069` Fundação Privada e `3999` Associação Privada/filantrópicos) e **Privado com fins lucrativos** (`2062` Sociedade Empresária Limitada).

---

## 2. Taxas de Letalidade Hospitalar (Global e Estratificada)

### Tabela 1 — Letalidade hospitalar por AVC agudo em adultos (>= 18 anos), Mato Grosso, 2023–2025 (N = 10.170)

| Variável | Categoria | Internações (n) | % da coorte | Óbitos (n) | Letalidade (%) | IC 95% (Wilson) |
| :--- | :--- | ---: | ---: | ---: | ---: | :---: |
| Global | Total | 10.170 | 100,0% | 1.290 | 12,68% | 12,05% – 13,35% |
| Subtipo de AVC | Isquêmico (I63) | 728 | 7,2% | 72 | 9,89% | 7,93% – 12,27% |
| Subtipo de AVC | Hemorrágico (I60-I62) | 1.674 | 16,5% | 311 | 18,58% | 16,79% – 20,51% |
| Subtipo de AVC | Não especificado (I64) | 7.768 | 76,4% | 907 | 11,68% | 10,98% – 12,41% |
| Faixa etária | 18-59 anos | 3.554 | 34,9% | 364 | 10,24% | 9,29% – 11,28% |
| Faixa etária | 60-74 anos | 3.787 | 37,2% | 447 | 11,80% | 10,81% – 12,87% |
| Faixa etária | >=75 anos | 2.829 | 27,8% | 479 | 16,93% | 15,59% – 18,36% |
| Sexo | Feminino | 4.286 | 42,1% | 562 | 13,11% | 12,13% – 14,16% |
| Sexo | Masculino | 5.884 | 57,9% | 728 | 12,37% | 11,56% – 13,24% |
| Uso de UTI | Não | 7.661 | 75,3% | 598 | 7,81% | 7,23% – 8,43% |
| Uso de UTI | Sim | 2.509 | 24,7% | 692 | 27,58% | 25,87% – 29,36% |
| Caráter da internação | Urgência | 9.240 | 90,9% | 1.139 | 12,33% | 11,67% – 13,01% |
| Caráter da internação | Eletivo | 930 | 9,1% | 151 | 16,24% | 14,01% – 18,74% |
| Natureza jurídica (CNES-ST) | Público | 8.961 | 88,1% | 1.163 | 12,98% | 12,30% – 13,69% |
| Natureza jurídica (CNES-ST) | Privado sem fins lucrativos | 1.013 | 10,0% | 109 | 10,76% | 9,00% – 12,82% |
| Natureza jurídica (CNES-ST) | Privado com fins lucrativos | 196 | 1,9% | 18 | 9,18% | 5,89% – 14,05% |
| Leitos complementares/UTI no hospital (CNES-ST: QTLEITP3 > 0) | Não | 828 | 8,1% | 40 | 4,83% | 3,57% – 6,51% |
| Leitos complementares/UTI no hospital (CNES-ST: QTLEITP3 > 0) | Sim | 9.342 | 91,9% | 1.250 | 13,38% | 12,71% – 14,09% |
| UTI adulto faturada no hospital na competência (SIH-RD, sensibilidade) | Não | 4.230 | 41,6% | 303 | 7,16% | 6,42% – 7,98% |
| UTI adulto faturada no hospital na competência (SIH-RD, sensibilidade) | Sim | 5.940 | 58,4% | 987 | 16,62% | 15,69% – 17,58% |

### Tabela 1b — Detalhamento por código CID-10 (3 caracteres) e por ano de internação

| Dimensão | Categoria | Internações (n) | % da coorte | Óbitos (n) | Letalidade (%) | IC 95% (Wilson) |
| :--- | :--- | ---: | ---: | ---: | ---: | :---: |
| CID-10 (3 caracteres) | I60 – Hemorragia subaracnoide | 594 | 5,8% | 83 | 13,97% | 11,42% – 16,99% |
| CID-10 (3 caracteres) | I61 – Hemorragia intracerebral | 865 | 8,5% | 190 | 21,97% | 19,33% – 24,84% |
| CID-10 (3 caracteres) | I62 – Outras hemorragias intracranianas não traumáticas | 215 | 2,1% | 38 | 17,67% | 13,16% – 23,33% |
| CID-10 (3 caracteres) | I63 – Infarto cerebral (isquêmico) | 728 | 7,2% | 72 | 9,89% | 7,93% – 12,27% |
| CID-10 (3 caracteres) | I64 – AVC não especificado | 7.768 | 76,4% | 907 | 11,68% | 10,98% – 12,41% |
| Ano de internação | 2023 | 2.969 | 29,2% | 383 | 12,90% | 11,74% – 14,15% |
| Ano de internação | 2024 | 3.807 | 37,4% | 502 | 13,19% | 12,15% – 14,30% |
| Ano de internação | 2025 | 3.394 | 33,4% | 405 | 11,93% | 10,89% – 13,07% |

---

## 3. Modelo Multivariável (Regressão de Poisson com Variância Robusta)

Ajustou-se regressão de Poisson com função de ligação logarítmica e estimador sanduíche de variância robusta (**HC1**, conforme Zou, 2004) para estimar as Razões de Prevalência (**RP**) ajustadas de óbito hospitalar e intervalos de confiança de 95% (IC 95%). Considerando o agrupamento de pacientes dentro dos 96 estabelecimentos (especialmente relevante para covariáveis de nível hospitalar), apresentam-se lado a lado os ICs 95% e p-valores sob erros-padrão robustos individuais (**HC1**) e **clusterizados por hospital (`CNES`)**.

### Tabela 2 — Fatores associados ao óbito hospitalar por AVC agudo (Modelo Principal, N = 10.170)

| Variável / Categoria (Referência) | RP ajustada | IC 95% (Robusto HC1) | p-valor (HC1) | IC 95% (Cluster CNES) | p-valor (Cluster) |
| :--- | ---: | :---: | ---: | :---: | ---: |
| Subtipo: Hemorrágico (I60-I62) [Ref: Isquêmico] | 1,61 | 1,27 – 2,03 | < 0,001 | 1,29 – 2,00 | < 0,001 |
| Subtipo: Não especificado (I64) [Ref: Isquêmico] | 1,23 | 0,99 – 1,54 | 0,059 | 1,03 – 1,48 | 0,023 |
| Faixa etária: 60-74 anos [Ref: 18-59 anos] | 1,29 | 1,13 – 1,46 | < 0,001 | 1,10 – 1,50 | 0,002 |
| Faixa etária: >=75 anos [Ref: 18-59 anos] | 2,00 | 1,77 – 2,27 | < 0,001 | 1,67 – 2,41 | < 0,001 |
| Sexo: Masculino [Ref: Feminino] | 0,96 | 0,87 – 1,06 | 0,427 | 0,89 – 1,03 | 0,290 |
| Uso de UTI: Sim [Ref: Não] | 3,43 | 3,08 – 3,81 | < 0,001 | 2,84 – 4,13 | < 0,001 |
| Caráter da internação: Eletivo [Ref: Urgência] | 0,93 | 0,80 – 1,09 | 0,387 | 0,70 – 1,25 | 0,645 |
| Natureza jurídica: Privado sem fins lucrativos [Ref: Público] | 0,82 | 0,69 – 0,98 | 0,032 | 0,64 – 1,06 | 0,126 |
| Natureza jurídica: Privado com fins lucrativos [Ref: Público] | 1,00 | 0,64 – 1,57 | 0,985 | 0,59 – 1,70 | 0,987 |
| Disponibilidade de leitos complementares/UTI (CNES-ST QTLEITP3 > 0): Sim [Ref: Não] | 1,72 | 1,26 – 2,34 | < 0,001 | 1,02 – 2,90 | 0,043 |

### Tabela 3 — Análises de Sensibilidade (RP ajustada e IC 95% robusto HC1)

| Preditor | Principal (QTLEITP3 > 0) | S1: UTI adulto SIH | S4: QTLEITP3 >= 10 | S2: Sem I62 | S3: Sem transferências |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Subtipo: Hemorrágico (vs. Isquêmico) | 1,61 (1,27–2,03) | 1,61 (1,27–2,04) | 1,61 (1,27–2,04) | 1,62 (1,28–2,06) | 1,78 (1,41–2,25) |
| Subtipo: Não especificado (vs. Isquêmico) | 1,23 (0,99–1,54) | 1,24 (0,99–1,54) | 1,24 (1,00–1,55) | 1,24 (1,00–1,54) | 1,24 (1,00–1,54) |
| Idade: 60-74 anos (vs. 18-59) | 1,29 (1,13–1,46) | 1,28 (1,13–1,45) | 1,28 (1,13–1,46) | 1,29 (1,13–1,47) | 1,26 (1,11–1,42) |
| Idade: >=75 anos (vs. 18-59) | 2,00 (1,77–2,27) | 2,00 (1,77–2,27) | 2,01 (1,77–2,28) | 2,00 (1,76–2,27) | 1,94 (1,72–2,20) |
| Sexo: Masculino (vs. Feminino) | 0,96 (0,87–1,06) | 0,96 (0,87–1,06) | 0,96 (0,87–1,06) | 0,97 (0,88–1,08) | 0,96 (0,87–1,06) |
| Uso de UTI: Sim (vs. Não) | 3,43 (3,08–3,81) | 3,26 (2,87–3,71) | 3,26 (2,90–3,65) | 3,50 (3,15–3,90) | 3,05 (2,75–3,39) |
| Caráter: Eletivo (vs. Urgência) | 0,93 (0,80–1,09) | 0,93 (0,80–1,08) | 0,94 (0,81–1,10) | 0,95 (0,82–1,11) | 0,89 (0,76–1,03) |
| Natureza: Sem fins lucrativos (vs. Público) | 0,82 (0,69–0,98) | 0,86 (0,72–1,02) | 0,86 (0,72–1,03) | 0,84 (0,70–1,01) | 0,79 (0,66–0,95) |
| Natureza: Com fins lucrativos (vs. Público) | 1,00 (0,64–1,57) | 0,99 (0,63–1,56) | 1,07 (0,68–1,68) | 1,03 (0,66–1,62) | 1,03 (0,66–1,61) |
| Disponibilidade de UTI/leito comp. no hospital | 1,72 (1,26–2,34) | 1,20 (1,03–1,40) | 1,34 (1,14–1,59) | 1,75 (1,27–2,40) | 1,27 (0,94–1,72) |

---

## 4. Resumo Interpretativo dos Achados

1. **Carga e letalidade global:** Entre 2023 e 2025, registraram-se **10.170 internações** de adultos por AVC agudo no SUS em Mato Grosso, resultando em **1.290 óbitos hospitalares** — uma letalidade hospitalar global de **12,68%** (IC 95%: 12,05%–13,35%). Quando se excluem as 1.771 AIHs (17,4%) encerradas por transferência inter-hospitalar (`COBRANCA` 31), cuja evolução final não é observada naquela AIH, a letalidade entre internações com desfecho definitivo sobe para **15,36%**.

2. **Subtipos de AVC e elevada inespecificidade diagnóstica:** Chama atenção que **76,4%** das internações foram codificadas como **AVC não especificado (`I64`)**, com apenas 7,2% como isquêmico (`I63`) e 16,5% como hemorrágico (`I60–I62`). Esse padrão sugere subespecificação diagnóstica no preenchimento da AIH e/ou limitações de acesso oportuno a neuroimagem (tomografia computadorizada). Em termos prognósticos, o **AVC hemorrágico** apresentou a maior letalidade bruta (**18,58%**, com destaque para hemorragia intracerebral `I61`: 21,97%) e risco ajustado 61% maior em relação ao isquêmico (RP = 1,61; IC 95%: 1,27–2,03; p < 0,001). O AVC não especificado exibiu risco intermediário (RP = 1,23; IC 95%: 0,99–1,54; p = 0,059), compatível com uma mistura de casos isquêmicos e hemorrágicos. A exclusão de `I62` (sensibilidade S2) manteve os resultados praticamente inalterados.

3. **Gradiente etário acentuado e ausência de diferença por sexo:** Observou-se forte gradiente dose-resposta com a idade: comparados a adultos de 18–59 anos (letalidade 10,24%), pacientes de 60–74 anos (11,80%) apresentaram risco ajustado 29% maior (RP = 1,29; IC 95%: 1,13–1,46; p < 0,001) e idosos >= 75 anos (16,93%) tiveram **o dobro do risco de óbito** (RP = 2,00; IC 95%: 1,77–2,27; p < 0,001). Não houve diferença estatisticamente significativa por sexo após ajuste (RP = 0,96; IC 95%: 0,87–1,06; p = 0,427).

4. **Uso de UTI e disponibilidade de leitos complementares/UTI (viés de gravidade e referência):** Pacientes que utilizaram UTI apresentaram letalidade de **27,58%** versus **7,81%** entre os que não utilizaram (RP = 3,43; IC 95%: 3,08–3,81; p < 0,001). Analogamente, internações em hospitais com leitos complementares no CNES-ST (`QTLEITP3 > 0`) mostraram maior risco ajustado de óbito (RP = 1,72; IC 95%: 1,26–2,34; p < 0,001). **Essas associações não devem ser interpretadas como efeito deletério da UTI**, mas sim como clássico **confundimento por gravidade/indicação e viés de transferência**:
   - Nos hospitais **sem** leitos complementares (`QTLEITP3 == 0`), **39,9%** das internações por AVC terminaram em **transferência inter-hospitalar** (vs. 15,4% nos hospitais com `QTLEITP3 > 0`; e 30,3% vs. 8,2% na classificação S1 por UTI adulto no SIH). Os casos mais graves são transferidos dos hospitais de menor porte (onde a AIH fecha sem óbito) para centros de referência com UTI (onde ocorre o óbito), e o SIH-RD não dispõe de escalas clínicas de gravidade (como NIHSS ou Glasgow) nem de identificador nominal para vincular episódios transferidos.
   - Na sensibilidade **S3** (excluindo transferências) e na sensibilidade **S1** (UTI adulto via SIH-RD), a RP associada à estrutura hospitalar de UTI atenua-se substancialmente (de 1,72 para 1,27 [IC 95%: 0,94–1,72; p = 0,119] sem transferências, e para 1,20 na definição S1, perdendo significância estatística sob clusterização por CNES: p = 0,208).

5. **Caráter da internação e natureza jurídica do hospital:** Embora a letalidade bruta das internações codificadas como eletivas (`CAR_INT == "01"`, 16,24%) tenha superado a das de urgência (12,33%), esse paradoxo desaparece completamente após ajuste (RP = 0,93; IC 95%: 0,80–1,09; p = 0,387), pois 66,2% das internações "eletivas" concentram-se em um único hospital regional de referência (`CNES 6853781`, com 58,6% de uso de UTI) que aparentemente registra transferências reguladas como eletivas. Quanto à natureza jurídica, hospitais privados sem fins lucrativos (filantrópicos) apresentaram RP ligeiramente inferior à rede pública sob erros-padrão individuais (RP = 0,82; IC 95%: 0,69–0,98; p = 0,032), porém **sem significância estatística ao considerar a correlação intra-hospitalar** (clusterização por CNES: p = 0,126), nem na sensibilidade S1 (p = 0,085). Hospitais privados com fins lucrativos não diferiram dos públicos (RP = 1,00; IC 95%: 0,64–1,57; p = 0,985).

6. **Limitações adicionais dos dados administrativos:** (i) ausência da tabela `CNES-LT` para quantificação exata de leitos de **UTI adulto** (resolvida com transparência via `QTLEITP3` do CNES-ST e sensibilidades S1/S4); (ii) impossibilidade de deduplicar reinternações ou vincular transferências do mesmo paciente no SIH-RD; (iii) ausência de variáveis clínicas de gravidade (NIHSS, comorbidades, janela terapêutica/trombólise); e (iv) **defasagem de faturamento (censura à direita)** no final de 2025 — enquanto a média de internações de janeiro a setembro de 2025 foi de 310/mês, novembro e dezembro registraram apenas 185 e 165 internações, respectivamente, pois AIHs com alta em 2026 não constam nas competências até dezembro de 2025.
