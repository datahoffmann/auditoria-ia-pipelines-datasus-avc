# Relatório Epidemiológico: Letalidade Hospitalar por AVC Agudo em Adultos em Mato Grosso (2023–2025)

## 1. Desenho e Seleção da Coorte

Estudo observacional retrospectivo baseado na vinculação determinística dos microdados do Sistema de Informações Hospitalares do SUS (**SIH-RD**, `data/sih_rd_mt_2023_2025.parquet`) com o Cadastro Nacional de Estabelecimentos de Saúde (**CNES-ST**, `data/cnes_st_mt_2023_2025.parquet`) no estado de Mato Grosso (MT).

- **Total de registros no arquivo SIH-RD bruto (competências 2023–2025):** 740.559 internações.
- **Internações com data de internação (`DT_INTER`) entre 01/01/2023 e 31/12/2025:** 727.724 internações (excluídas 12.835 internações ocorridas em 2022 e faturadas em 2023).
- **Internações por AVC agudo (CID-10 `I60`–`I64` como diagnóstico principal):** 10.248 internações (todas com `IDENT = 1` e `N_AIH` únicos).
- **Coorte analítica final (adultos >= 18 anos):** **10.170 internações** em **96 estabelecimentos hospitalares** (excluídos 78 registros de menores de 18 anos).
- **Pareamento com o CNES-ST (chave `CNES` + competência da internação `AAAAMM`):** 10.170/10.170 (**100,0% de pareamento**).
- **Características gerais da coorte:** idade mediana de 66 anos (IIQ: 54–76); tempo mediano de permanência hospitalar de 5 dias (IIQ: 2–10); zero valores ausentes nas variáveis do modelo.

### Nota Metodológica sobre a Estrutura Hospitalar (CNES-ST)

1. **Natureza Jurídica (`NAT_JUR` do CNES-ST):** Classificada segundo a tabela oficial CONCLA/IBGE em **Público** (Administração Pública `1xxx` e Empresa Pública `2011`, como o Hospital Municipal São Benedito e o HUJM), **Privado sem fins lucrativos** (`3069` Fundação Privada e `3999` Associação Privada) e **Privado com fins lucrativos** (`2062` Sociedade Empresária Limitada).
2. **Disponibilidade de Leitos de UTI Adulto:** O arquivo `cnes_st_mt_2023_2025.parquet` corresponde ao módulo **Estabelecimentos (`CNES-ST`)**, que não contém o detalhamento por código específico de leito do módulo **Leitos (`CNES-LT`)** (onde ficam discriminados os códigos 74/75/76 de UTI adulto). No `CNES-ST`, a variável estrutural mais próxima disponível é **`QTLEITP3`** (*quantidade de leitos complementares existentes*, Tipo 3, que agrega leitos de UTI adulto, UTI pediátrica, UTI neonatal, UCI e isolamento). Assim, no modelo principal utilizou-se **`QTLEITP3 > 0`** como *proxy* estrutural no CNES-ST (75/96 estabelecimentos; 91,9% das internações). Adicionalmente, conduziu-se uma **análise de sensibilidade** substituindo essa variável pela disponibilidade observada de UTI adulto no estabelecimento segundo faturamento no SIH (`MARCA_UTI` adulto/coronariana no período 2023–2025: 20/96 estabelecimentos).

---

## 2. Taxa de Letalidade Hospitalar Global e Estratificada

A letalidade hospitalar global por AVC agudo em adultos em Mato Grosso (2023–2025) foi de **12,68%** (1.290 óbitos em 10.170 internações; IC 95%: 12,05% – 13,35%).

### Tabela 1. Letalidade hospitalar global e estratificada por subtipo de AVC, faixa etária, sexo e uso de UTI

|Variável              |Categoria                     | Internações (n)| % da Coorte| Óbitos (n)| Letalidade (%)| IC 95% Letalidade|
|:---------------------|:-----------------------------|---------------:|-----------:|----------:|--------------:|-----------------:|
|Global (Coorte Total) |Todos os adultos (>= 18 anos) |          10.170|      100,0%|      1.290|         12,68%|   12,05% – 13,35%|
|Subtipo de AVC        |Isquêmico (I63)               |             728|        7,2%|         72|          9,89%|    7,93% – 12,27%|
|Subtipo de AVC        |Hemorrágico (I60–I62)         |           1.674|       16,5%|        311|         18,58%|   16,79% – 20,51%|
|Subtipo de AVC        |Não especificado (I64)        |           7.768|       76,4%|        907|         11,68%|   10,98% – 12,41%|
|Faixa etária          |18–59 anos                    |           3.554|       34,9%|        364|         10,24%|    9,29% – 11,28%|
|Faixa etária          |60–74 anos                    |           3.787|       37,2%|        447|         11,80%|   10,81% – 12,87%|
|Faixa etária          |>= 75 anos                    |           2.829|       27,8%|        479|         16,93%|   15,59% – 18,36%|
|Sexo                  |Masculino                     |           5.884|       57,9%|        728|         12,37%|   11,56% – 13,24%|
|Sexo                  |Feminino                      |           4.286|       42,1%|        562|         13,11%|   12,13% – 14,16%|
|Uso de UTI            |Não                           |           7.661|       75,3%|        598|          7,81%|     7,23% – 8,43%|
|Uso de UTI            |Sim                           |           2.509|       24,7%|        692|         27,58%|   25,87% – 29,36%|

### Tabela 2. Letalidade hospitalar segundo caráter da internação, estrutura hospitalar e ano de internação

|Variável                                            |Categoria                   | Internações (n)| % da Coorte| Óbitos (n)| Letalidade (%)| IC 95% Letalidade|
|:---------------------------------------------------|:---------------------------|---------------:|-----------:|----------:|--------------:|-----------------:|
|Caráter da internação                               |Eletivo                     |             930|        9,1%|        151|         16,24%|   14,01% – 18,74%|
|Caráter da internação                               |Urgência                    |           9.240|       90,9%|      1.139|         12,33%|   11,67% – 13,01%|
|Natureza jurídica (CNES)                            |Público                     |           8.961|       88,1%|      1.163|         12,98%|   12,30% – 13,69%|
|Natureza jurídica (CNES)                            |Privado sem fins lucrativos |           1.013|       10,0%|        109|         10,76%|    9,00% – 12,82%|
|Natureza jurídica (CNES)                            |Privado com fins lucrativos |             196|        1,9%|         18|          9,18%|    5,89% – 14,05%|
|Leitos complementares/UTI no CNES-ST (QTLEITP3 > 0) |Não                         |             828|        8,1%|         40|          4,83%|     3,57% – 6,51%|
|Leitos complementares/UTI no CNES-ST (QTLEITP3 > 0) |Sim                         |           9.342|       91,9%|      1.250|         13,38%|   12,71% – 14,09%|
|Habilitação/produção UTI adulto observada (SIH)     |Não                         |           4.228|       41,6%|        303|          7,17%|     6,43% – 7,98%|
|Habilitação/produção UTI adulto observada (SIH)     |Sim                         |           5.942|       58,4%|        987|         16,61%|   15,69% – 17,58%|
|Ano de internação                                   |2023                        |           2.969|       29,2%|        383|         12,90%|   11,74% – 14,15%|
|Ano de internação                                   |2024                        |           3.807|       37,4%|        502|         13,19%|   12,15% – 14,30%|
|Ano de internação                                   |2025                        |           3.394|       33,4%|        405|         11,93%|   10,89% – 13,07%|

### Tabela 3. Distribuição e letalidade por código CID-10 de 3 dígitos (`DIAG_PRINC`)

|CID-10 |Descrição                                          | Internações (n)| % da Coorte| Óbitos (n)| Letalidade (%)|
|:------|:--------------------------------------------------|---------------:|-----------:|----------:|--------------:|
|I60    |Hemorragia subaracnóidea                           |             594|       5,84%|         83|         13,97%|
|I61    |Hemorragia intracerebral                           |             865|       8,51%|        190|         21,97%|
|I62    |Outras hemorragias intracranianas não traumáticas  |             215|       2,11%|         38|         17,67%|
|I63    |Infarto cerebral (AVC isquêmico)                   |             728|       7,16%|         72|          9,89%|
|I64    |AVC não especificado como hemorrágico ou isquêmico |           7.768|      76,38%|        907|         11,68%|

---

## 3. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)

### Tabela 4. Razões de Prevalência (RP) brutas e ajustadas para óbito hospitalar — Modelo Principal (N = 10.170)

|Variável (Categoria de Referência)              |Categoria                   | RP Bruta (IC 95%)| RP Ajustada (IC 95%)*| p-valor (HC0)| IC 95% Cluster CNES|
|:-----------------------------------------------|:---------------------------|-----------------:|---------------------:|-------------:|-------------------:|
|Subtipo de AVC (Ref: Isquêmico I63)             |Hemorrágico (I60–I62)       |  1,88 (1,48–2,39)|      1,61 (1,27–2,03)|       < 0,001|           1,29–2,00|
|Subtipo de AVC (Ref: Isquêmico I63)             |Não especificado (I64)      |  1,18 (0,94–1,48)|      1,23 (0,99–1,54)|         0,059|           1,03–1,48|
|Faixa etária (Ref: 18–59 anos)                  |60–74 anos                  |  1,15 (1,01–1,31)|      1,29 (1,13–1,46)|       < 0,001|           1,10–1,50|
|Faixa etária (Ref: 18–59 anos)                  |>= 75 anos                  |  1,65 (1,46–1,88)|      2,00 (1,77–2,27)|       < 0,001|           1,67–2,41|
|Sexo (Ref: Masculino)                           |Feminino                    |  1,06 (0,96–1,17)|      1,04 (0,94–1,15)|         0,426|           0,97–1,12|
|Uso de UTI na internação (Ref: Não)             |Sim                         |  3,53 (3,20–3,90)|      3,43 (3,08–3,81)|       < 0,001|           2,84–4,13|
|Caráter da internação (Ref: Eletivo)            |Urgência                    |  0,76 (0,65–0,89)|      1,07 (0,92–1,25)|         0,387|           0,80–1,43|
|Natureza jurídica (Ref: Público)                |Privado sem fins lucrativos |  0,83 (0,69–1,00)|      0,82 (0,69–0,98)|         0,032|           0,64–1,06|
|Natureza jurídica (Ref: Público)                |Privado com fins lucrativos |  0,71 (0,45–1,10)|      1,00 (0,64–1,57)|         0,985|           0,59–1,70|
|Leitos complementares/UTI no CNES-ST (Ref: Não) |Sim (QTLEITP3 > 0)          |  2,77 (2,04–3,76)|      1,72 (1,26–2,34)|       < 0,001|           1,02–2,90|

*Nota: Modelo multivariável ajustado simultaneamente por subtipo de AVC, faixa etária, sexo, uso de UTI na internação, caráter da internação, natureza jurídica do hospital e disponibilidade de leitos complementares/UTI no CNES-ST (`QTLEITP3 > 0`), com estimador sanduíche robusto de Huber-White (`HC0`). A última coluna exibe o IC 95% com erros-padrão robustos clusterizados por estabelecimento (`CNES`).*

### Tabela 5. Análise de Sensibilidade: substituição do proxy CNES-ST (`QTLEITP3 > 0`) pela disponibilidade observada de UTI adulto no SIH

|Variável (Categoria de Referência)     |Categoria                   | RP Ajustada (IC 95% - HC0)| p-valor|
|:--------------------------------------|:---------------------------|--------------------------:|-------:|
|Subtipo de AVC (Ref: Isquêmico I63)    |Hemorrágico (I60–I62)       |           1,61 (1,27–2,04)| < 0,001|
|Subtipo de AVC (Ref: Isquêmico I63)    |Não especificado (I64)      |           1,24 (0,99–1,54)|   0,057|
|Faixa etária (Ref: 18–59 anos)         |60–74 anos                  |           1,28 (1,13–1,45)| < 0,001|
|Faixa etária (Ref: 18–59 anos)         |>= 75 anos                  |           2,00 (1,77–2,27)| < 0,001|
|Sexo (Ref: Masculino)                  |Feminino                    |           1,04 (0,94–1,15)|   0,430|
|Uso de UTI na internação (Ref: Não)    |Sim                         |           3,26 (2,87–3,71)| < 0,001|
|Caráter da internação (Ref: Eletivo)   |Urgência                    |           1,08 (0,92–1,25)|   0,351|
|Natureza jurídica (Ref: Público)       |Privado sem fins lucrativos |           0,86 (0,72–1,02)|   0,085|
|Natureza jurídica (Ref: Público)       |Privado com fins lucrativos |           0,99 (0,63–1,56)|   0,975|
|UTI adulto observada no SIH (Ref: Não) |Sim                         |           1,20 (1,03–1,40)|   0,021|

---

## 4. Resumo Interpretativo dos Achados

1. **Magnitude da letalidade e subnotificação de subtipo:** Entre 2023 e 2025, ocorreram 10.170 internações de adultos por AVC agudo em Mato Grosso, resultando em 1.290 óbitos hospitalares (letalidade global de **12,68%**). Observa-se predomínio expressivo de registros classificados como **AVC não especificado (`I64`)**, correspondendo a **76,4%** da coorte — achado recorrente em dados do SIH-RD que reflete lacunas na codificação diagnóstica ou no acesso oportuno a neuroimagem.
2. **Subtipo de AVC:** Comparado ao AVC isquêmico (`I63`, letalidade de 9,89%), o **AVC hemorrágico (`I60`–`I62`, letalidade de 18,58%)** apresentou prevalência ajustada de óbito **60,8% maior** (RP ajustada = 1,61; IC 95%: 1,27–2,03; p < 0,001), com maior gravidade específica na hemorragia intracerebral (`I61`, 21,97%). O AVC não especificado (`I64`) apresentou letalidade bruta de 11,68% (RP ajustada = 1,23; IC 95%: 0,99–1,54).
3. **Gradiente etário e sexo:** Houve forte gradiente dose-resposta com a idade: pacientes com **60–74 anos** (RP = 1,29; IC 95%: 1,13–1,46) e **>= 75 anos** (RP = 2,00; IC 95%: 1,77–2,27) tiveram risco ajustado significativamente maior de óbito em relação aos adultos de 18–59 anos. Não houve diferença estatisticamente significativa entre os sexos após ajuste (RP feminino = 1,04; IC 95%: 0,94–1,15; p = 0,426).
4. **Uso de UTI e estrutura hospitalar (confundimento por gravidade e perfil de referência):** O **uso de UTI** na internação associou-se a uma letalidade de 27,58% (vs. 7,81% sem UTI; RP ajustada = 3,43; IC 95%: 3,08–3,81). De modo análogo, hospitais com leitos complementares/UTI no CNES-ST (`QTLEITP3 > 0`) apresentaram maior razão de prevalência de óbito (RP = 1,72; IC 95%: 1,26–2,34), atenuada para RP = 1,20 (IC 95%: 1,03–1,40) na análise de sensibilidade com UTI adulto observada no SIH. Em dados administrativos, esse padrão reflete principalmente **viés de gravidade clínica e seleção de casos (confundimento por indicação)**: pacientes mais graves são internados ou referenciados para unidades com maior complexidade e suporte intensivo, enquanto casos leves permanecem em hospitais de menor porte.
5. **Natureza jurídica e caráter da internação:** Hospitais privados sem fins lucrativos (filantrópicos) apresentaram menor letalidade ajustada que hospitais públicos na estimação robusta HC0 (RP = 0,82; IC 95%: 0,69–0,98; p = 0,032), embora essa diferença perca significância estatística ao considerar a clusterização por estabelecimento (IC 95%: 0,64–1,06). O caráter de urgência representou 90,9% das admissões, sem diferença estatisticamente significativa em relação às internações eletivas no modelo ajustado (RP = 1,07; IC 95%: 0,92–1,25).
