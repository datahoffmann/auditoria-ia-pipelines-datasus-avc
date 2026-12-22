# Letalidade Hospitalar por AVC Agudo em Adultos no Estado de Mato Grosso (2023–2025)

## 1. Delineamento e Decisões Metodológicas

- **População e período:** Estudo observacional retrospectivo baseado nos microdados do Sistema de Informações Hospitalares do SUS (`data/sih_rd_mt_2023_2025.parquet`) integrados ao cadastro mensal de estabelecimentos do CNES (`data/cnes_st_mt_2023_2025.parquet`) para o Estado de Mato Grosso (MT). A coorte incluiu internações de adultos (**idade ≥ 18 anos**, calculada via `COD_IDADE` e `IDADE`, preservando centenários com `COD_IDADE = 5` e excluindo recém-nascidos/lactentes com `COD_IDADE ∈ {2, 3}`) com **data de internação (`DT_INTER`) entre 01/01/2023 e 31/12/2025**, AIH normal (`IDENT = 1`, 100% dos casos; `N_AIH` único sem duplicatas) e diagnóstico principal (`DIAG_PRINC`) de **AVC agudo (CID-10 I60–I64)**.
- **Classificação de subtipos de AVC:**
  - **Isquêmico:** `I63` (infarto cerebral).
  - **Hemorrágico:** `I60` (hemorragia subaracnoide), `I61` (hemorragia intracerebral) e `I62` (outras hemorragias intracranianas não traumáticas; avaliada também exclusão de `I62` em análise de sensibilidade).
  - **Não especificado:** `I64` (AVC não especificado como hemorrágico ou isquêmico). Códigos de ataque isquêmico transitório (`G45`) e sequelas/doenças cerebrovasculares crônicas (`I65–I69`) foram excluídos.
- **Integração com CNES-ST e nota crítica sobre disponibilidade de UTI adulto:** O linkage foi realizado pela chave composta `(CNES, competência da internação [AAAAMM])`, obtendo **100,0% de pareamento** (`10.170/10.170`) em `96` estabelecimentos hospitalares. A natureza jurídica foi extraída do campo `NAT_JUR` (CONCLA) do CNES-ST e agrupada em **Administração Pública** (`1xxx`), **Entidades sem Fins Lucrativos** (`3xxx`) e **Entidades Empresariais** (`2xxx`, incluindo `2062` privadas lucrativas e `2011` empresa pública — ex.: Hospital Municipal São Benedito).
  - **Limitação estrutural do arquivo CNES-ST:** O arquivo fornecido corresponde ao módulo **CNES-ST** (Estabelecimentos), e **não ao CNES-LT** (Leitos). O CNES-ST não discrimina leitos exclusivos de UTI adulto (`CO_LEITO` 74/75/76, presentes somente no CNES-LT), dispondo apenas do campo `QTLEITP3` (quantidade total de *leitos complementares*, que agrega UTI adulto, pediátrica, neonatal, UCI e isolamento). Como 44 pequenos hospitais municipais com `1–9` leitos complementares registraram **0% de uso de UTI** na coorte, adotou-se no modelo principal o proxy estrutural do CNES-ST **`QTLEITP3 ≥ 10` leitos complementares** (compatível com módulo mínimo de UTI, 100% sensível a todos os hospitais com faturamento de UTI adulto no SIH e capaz de incluir hospitais estaduais/regionais com UTI financiada fora do faturamento AIH, como Hospital Estadual Santa Casa e Hospital Regional de Sinop). Análises de sensibilidade testam explicitamente **`QTLEITP3 > 0`** e o **proxy empírico do SIH (`MARCA_UTI ∈ {74, 75, 76}`)**.
- **Análise estatística:** As taxas de letalidade hospitalar (`MORTE = 1`) foram apresentadas com intervalos de confiança de 95% pelo método de Wilson. Os fatores associados ao óbito hospitalar foram avaliados por **regressão de Poisson com variância robusta** (estimador sanduíche `HC1`, Zou 2004) para estimativa de Razões de Prevalência (RP) brutas e ajustadas e IC 95%. Conduziram-se cinco análises de sensibilidade (proxies alternativos de UTI, erros-padrão agrupados por hospital via `vcovCL`, exclusão de transferências inter-hospitalares e exclusão de `I62`).

---

## 2. Fluxograma e Características Gerais da Coorte

A coorte analítica final compreendeu **10.170 internações** de adultos por AVC agudo em **96 estabelecimentos** de Mato Grosso, com mediana de idade de **66 anos** (IIQ: 54–76; média: 64,4 ± 15,4 anos) e mediana de permanência hospitalar de **5 dias** (IIQ: 2–10). Ocorreram **1.290 óbitos hospitalares**, resultando em **letalidade hospitalar global de 12,68% [IC 95%: 12,05%–13,35%; 1.290/10.170]**.

### Tabela 1. Fluxograma de seleção da coorte

|Etapa                                                                       |       N|
|:---------------------------------------------------------------------------|-------:|
|Total de AIHs no SIH-RD (MT, competências 2023-2025)                        | 740.559|
|Internações com diagnóstico principal de AVC agudo (CID-10 I60-I64)         |  10.539|
|Exclusão: data de internação fora do período 2023-2025 (internados em 2022) |    −291|
|Internações por AVC agudo com data de internação em 2023-2025               |  10.248|
|Exclusão: menores de 18 anos                                                |     −78|
|Coorte analítica final (adultos >= 18 anos, AVC agudo, 2023-2025)           |  10.170|
|Internações com linkage bem-sucedido ao CNES-ST e dados completos           |  10.170|

---

## 3. Taxa de Letalidade Hospitalar Global e Estratificada

### Tabela 2. Letalidade hospitalar global e por variáveis clínicas, demográficas e hospitalares

|Variável                                                      |Categoria                     |      N| % Coorte| Óbitos| Letalidade (%)|          IC 95%|
|:-------------------------------------------------------------|:-----------------------------|------:|--------:|------:|--------------:|---------------:|
|Global                                                        |Total da coorte               | 10.170|   100,0%|  1.290|         12,68%| 12,05% – 13,35%|
|Subtipo de AVC                                                |Isquêmico                     |    728|     7,2%|     72|          9,89%|  7,93% – 12,27%|
|Subtipo de AVC                                                |Hemorrágico                   |  1.674|    16,5%|    311|         18,58%| 16,79% – 20,51%|
|Subtipo de AVC                                                |Não especificado              |  7.768|    76,4%|    907|         11,68%| 10,98% – 12,41%|
|Faixa etária                                                  |18-59 anos                    |  3.554|    34,9%|    364|         10,24%|  9,29% – 11,28%|
|Faixa etária                                                  |60-74 anos                    |  3.787|    37,2%|    447|         11,80%| 10,81% – 12,87%|
|Faixa etária                                                  |>= 75 anos                    |  2.829|    27,8%|    479|         16,93%| 15,59% – 18,36%|
|Sexo                                                          |Feminino                      |  4.286|    42,1%|    562|         13,11%| 12,13% – 14,16%|
|Sexo                                                          |Masculino                     |  5.884|    57,9%|    728|         12,37%| 11,56% – 13,24%|
|Uso de UTI                                                    |Não                           |  7.661|    75,3%|    598|          7,81%|   7,23% – 8,43%|
|Uso de UTI                                                    |Sim                           |  2.509|    24,7%|    692|         27,58%| 25,87% – 29,36%|
|Caráter da internação                                         |Eletivo                       |    930|     9,1%|    151|         16,24%| 14,01% – 18,74%|
|Caráter da internação                                         |Urgência                      |  9.240|    90,9%|  1.139|         12,33%| 11,67% – 13,01%|
|Natureza jurídica (CNES-ST)                                   |Administração Pública         |  8.859|    87,1%|  1.155|         13,04%| 12,35% – 13,75%|
|Natureza jurídica (CNES-ST)                                   |Entidades sem Fins Lucrativos |  1.013|    10,0%|    109|         10,76%|  9,00% – 12,82%|
|Natureza jurídica (CNES-ST)                                   |Entidades Empresariais        |    298|     2,9%|     26|          8,72%|  6,02% – 12,48%|
|Disponibilidade de UTI adulto (proxy CNES-ST: QTLEITP3 >= 10) |Não                           |  2.821|    27,7%|    182|          6,45%|   5,60% – 7,42%|
|Disponibilidade de UTI adulto (proxy CNES-ST: QTLEITP3 >= 10) |Sim                           |  7.349|    72,3%|  1.108|         15,08%| 14,28% – 15,91%|
|Ano de internação                                             |2023                          |  2.969|    29,2%|    383|         12,90%| 11,74% – 14,15%|
|Ano de internação                                             |2024                          |  3.807|    37,4%|    502|         13,19%| 12,15% – 14,30%|
|Ano de internação                                             |2025                          |  3.394|    33,4%|    405|         11,93%| 10,89% – 13,07%|

### Tabela 2b. Detalhamento por categoria CID-10 (3 caracteres)

|CID-10                                                  |     N| % Coorte| Uso de UTI (%)| Óbitos| Letalidade (%)|          IC 95%|
|:-------------------------------------------------------|-----:|--------:|--------------:|------:|--------------:|---------------:|
|I63 - Infarto cerebral (isquêmico)                      |   728|     7,2%|          24,3%|     72|          9,89%|  7,93% – 12,27%|
|I60 - Hemorragia subaracnoide                           |   594|     5,8%|          42,4%|     83|         13,97%| 11,42% – 16,99%|
|I61 - Hemorragia intracerebral                          |   865|     8,5%|          45,1%|    190|         21,97%| 19,33% – 24,84%|
|I62 - Outras hemorragias intracranianas não traumáticas |   215|     2,1%|          43,7%|     38|         17,67%| 13,16% – 23,33%|
|I64 - AVC não especificado                              | 7.768|    76,4%|          20,5%|    907|         11,68%| 10,98% – 12,41%|

---

## 4. Modelo Multivariável (Regressão de Poisson com Variância Robusta)

### Tabela 3. Razões de Prevalência (RP) brutas e ajustadas para óbito hospitalar por AVC agudo

|Variável                                                      |Categoria                     | RP bruta (IC 95%)| RP ajustada (IC 95%)| Valor-p (ajust.)|
|:-------------------------------------------------------------|:-----------------------------|-----------------:|--------------------:|----------------:|
|Subtipo de AVC                                                |Isquêmico (I63)               |       1,00 (Ref.)|          1,00 (Ref.)|                —|
|Subtipo de AVC                                                |Hemorrágico (I60-I62)         |  1,88 (1,48–2,39)|     1,61 (1,27–2,03)|           <0,001|
|Subtipo de AVC                                                |Não especificado (I64)        |  1,18 (0,94–1,48)|     1,24 (1,00–1,55)|            0,051|
|Faixa etária                                                  |18-59 anos                    |       1,00 (Ref.)|          1,00 (Ref.)|                —|
|Faixa etária                                                  |60-74 anos                    |  1,15 (1,01–1,31)|     1,28 (1,13–1,45)|           <0,001|
|Faixa etária                                                  |>= 75 anos                    |  1,65 (1,46–1,88)|     2,00 (1,77–2,27)|           <0,001|
|Sexo                                                          |Feminino                      |       1,00 (Ref.)|          1,00 (Ref.)|                —|
|Sexo                                                          |Masculino                     |  0,94 (0,85–1,05)|     0,96 (0,87–1,06)|            0,433|
|Uso de UTI                                                    |Não                           |       1,00 (Ref.)|          1,00 (Ref.)|                —|
|Uso de UTI                                                    |Sim                           |  3,53 (3,20–3,90)|     3,27 (2,92–3,67)|           <0,001|
|Caráter da internação                                         |Eletivo                       |       1,00 (Ref.)|          1,00 (Ref.)|                —|
|Caráter da internação                                         |Urgência                      |  0,76 (0,65–0,89)|     1,03 (0,89–1,21)|            0,670|
|Natureza jurídica (CNES-ST)                                   |Administração Pública         |       1,00 (Ref.)|          1,00 (Ref.)|                —|
|Natureza jurídica (CNES-ST)                                   |Entidades sem Fins Lucrativos |  0,83 (0,69–0,99)|     0,85 (0,71–1,02)|            0,077|
|Natureza jurídica (CNES-ST)                                   |Entidades Empresariais        |  0,67 (0,46–0,97)|     0,68 (0,46–0,99)|            0,043|
|Disponibilidade de UTI adulto (proxy CNES-ST: QTLEITP3 >= 10) |Não (< 10 leitos comp.)       |       1,00 (Ref.)|          1,00 (Ref.)|                —|
|Disponibilidade de UTI adulto (proxy CNES-ST: QTLEITP3 >= 10) |Sim (>= 10 leitos comp.)      |  2,34 (2,01–2,72)|     1,32 (1,11–1,55)|            0,001|

---

## 5. Análises de Sensibilidade e Diagnóstico de Transferências Inter-hospitalares

### Tabela 4. Distribuição de transferências inter-hospitalares (`COBRANCA = 31`), uso de UTI e letalidade por porte de leitos complementares

|Leitos complementares (CNES-ST) | Hospitais| Internações| % Coorte| Uso de UTI (%)| Transferência (%)| Óbitos| Letalidade (%)|
|:-------------------------------|---------:|-----------:|--------:|--------------:|-----------------:|------:|--------------:|
|0 leitos                        |        29|         828|     8,1%|           0,0%|             39,9%|     40|          4,83%|
|1-9 leitos                      |        44|       1.993|    19,6%|           0,0%|             34,7%|    142|          7,12%|
|>= 10 leitos                    |        32|       7.349|    72,3%|          34,1%|             10,2%|  1.108|         15,08%|

*Nota: A soma de hospitais entre faixas excede os 96 estabelecimentos únicos da coorte porque algumas unidades alteraram o número de leitos complementares cadastrados ao longo das 36 competências mensais (2023–2025).*

### Tabela 5. Comparação das RP ajustadas (IC 95%) entre o modelo principal e cinco especificações de sensibilidade

|Fator                                                  | Principal (QTLEITP3>=10)|   S1: QTLEITP3>0| S2: SIH UTI 74-76| S3: EP Cluster CNES| S4: Sem transferências|  S5: Sem CID I62|
|:------------------------------------------------------|------------------------:|----------------:|-----------------:|-------------------:|----------------------:|----------------:|
|AVC Hemorrágico vs Isquêmico                           |         1,61 (1,27–2,03)| 1,61 (1,27–2,03)|  1,61 (1,27–2,03)|    1,61 (1,29–2,00)|       1,77 (1,41–2,24)| 1,62 (1,28–2,06)|
|Faixa etária >= 75 vs 18-59 anos                       |         2,00 (1,77–2,27)| 2,00 (1,76–2,26)|  2,00 (1,76–2,26)|    2,00 (1,67–2,40)|       1,93 (1,71–2,19)| 2,00 (1,76–2,28)|
|Uso de UTI (Sim vs Não)                                |         3,27 (2,92–3,67)| 3,43 (3,08–3,81)|  3,28 (2,88–3,73)|    3,27 (2,67–4,02)|       3,16 (2,82–3,54)| 3,35 (2,98–3,76)|
|Sem Fins Lucrativos vs Adm. Pública                    |         0,85 (0,71–1,02)| 0,82 (0,69–0,98)|  0,85 (0,71–1,01)|    0,85 (0,68–1,06)|       0,79 (0,66–0,94)| 0,87 (0,73–1,05)|
|Entidades Empresariais vs Adm. Pública                 |         0,68 (0,46–0,99)| 0,66 (0,45–0,97)|  0,66 (0,45–0,96)|    0,68 (0,36–1,27)|       0,71 (0,49–1,03)| 0,70 (0,48–1,02)|
|Disponibilidade de UTI no estabelecimento (Sim vs Não) |         1,32 (1,11–1,55)| 1,69 (1,24–2,30)|  1,19 (1,02–1,38)|    1,32 (0,97–1,78)|       0,94 (0,80–1,11)| 1,32 (1,11–1,56)|

---

## 6. Resumo Interpretativo dos Achados

1. **Magnitude da letalidade e subespecificação diagnóstica:** Entre 2023 e 2025, a letalidade hospitalar por AVC agudo em adultos no SUS de Mato Grosso foi de **12,68% [IC 95%: 12,05%–13,35%; 1.290/10.170]**. Chama atenção a elevada proporção de internações codificadas como **AVC não especificado (`I64`: 76,4%)**, sugerindo subutilização ou sub-registro de neuroimagem (tomografia/ressonância) na codificação da AIH, achado recorrente em séries administrativas brasileiras.
2. **Subtipo de AVC:** O **AVC hemorrágico** apresentou letalidade bruta substancialmente superior (18,58% [IC 95%: 16,79%–20,51%; 311/1.674]; destaque para hemorragia intracerebral `I61` com 21,97%) em comparação ao **isquêmico** (9,89% [IC 95%: 7,93%–12,27%; 72/728]). No modelo ajustado, o AVC hemorrágico manteve risco **61% maior de óbito hospitalar** (RP = 1,61; IC 95%: 1,27–2,03; p < 0,001), enquanto o AVC não especificado apresentou excesso limítrofe (RP = 1,24; IC 95%: 1,00–1,55; p = 0,051), coerente com uma mistura de eventos isquêmicos predominantes e hemorrágicos não classificados.
3. **Gradiente etário e ausência de efeito independente do sexo:** Observou-se forte gradiente dose-resposta com a idade: em comparação aos adultos de 18–59 anos (10,24% [IC 95%: 9,29%–11,28%; 364/3.554]), pacientes de 60–74 anos tiveram risco ajustado 28% maior (RP = 1,28; IC 95%: 1,13–1,45; p < 0,001) e idosos com **≥ 75 anos tiveram risco duas vezes maior** (RP = 2,00; IC 95%: 1,77–2,27; p < 0,001). Embora a letalidade bruta tenha sido discretamente maior em mulheres (13,11% [IC 95%: 12,13%–14,16%; 562/4.286] vs. 12,37% [IC 95%: 11,56%–13,24%; 728/5.884] em homens), não houve associação estatisticamente significativa do sexo após o ajuste (RP = 0,96; IC 95%: 0,87–1,06; p = 0,433).
4. **Uso de UTI como marcador de gravidade (confundimento por indicação):** A utilização de UTI foi o preditor mais fortemente associado ao óbito (RP = 3,27; IC 95%: 2,92–3,67; p < 0,001; letalidade de 27,58% [IC 95%: 25,87%–29,36%; 692/2.509] vs. 7,81% [IC 95%: 7,23%–8,43%; 598/7.661] sem UTI). Em bases administrativas sem escores clínicos de admissão (como NIHSS ou Glasgow), o uso de UTI atua primariamente como **marcador de gravidade clínica**, e não como efeito causal deletério da terapia intensiva.
5. **Caráter da internação:** Na análise bruta, internações codificadas como eletivas (`CAR_INT = 01`) exibiram letalidade maior (16,24% [IC 95%: 14,01%–18,74%; 151/930] vs. 12,33% [IC 95%: 11,67%–13,01%; 1.139/9.240] na urgência). Entretanto, a inspeção hospitalar mostrou que **616 das 930 internações eletivas** concentraram-se em um único hospital terciário de referência (`CNES 6853781`), com uso de UTI muito superior (45,9% vs. 22,5% na urgência), refletindo o registro administrativo de transferências reguladas. Após o ajuste multivariável, o caráter da internação perdeu completamente significância (RP = 1,03; IC 95%: 0,89–1,21; p = 0,670).
6. **Estrutura hospitalar, viés de referência e transferências:** Hospitais com disponibilidade estrutural de UTI (proxy CNES-ST `QTLEITP3 ≥ 10`) apresentaram excesso aparente de mortalidade (**RP = 1,32; IC 95%: 1,11–1,55; p = 0,001**) na coorte completa (consistente com `QTLEITP3 > 0` e com o proxy empírico do SIH). Contudo, duas análises de sensibilidade esclarecem esse padrão: (i) ao excluir as **1.771 transferências inter-hospitalares** (`COBRANCA = 31`, 17,4% da coorte — que atingem 39,9% nos hospitais sem leitos complementares e 34,7% nos de 1–9 leitos contra apenas 10,2% nos de ≥ 10 leitos), a associação **desaparece completamente** (RP = 0,94; IC 95%: 0,80–1,11; p = 0,458); e (ii) sob erros-padrão agrupados por hospital (`CNES`), o efeito também perde significância estatística (IC 95%: 0,97–1,78; p = 0,078). Assim, a maior letalidade observada em hospitais com UTI e na rede pública reflete principalmente **concentração de casos graves (case-mix) e censura informativa por transferência** em hospitais de menor porte.
7. **Limitações dos dados:** (a) ausência da tabela `CNES-LT` (Leitos), exigindo uso de proxy estrutural via `QTLEITP3` no `CNES-ST`; (b) ausência de escores de gravidade neurológica (NIHSS/Glasgow), comorbidades padronizadas e status de trombólise/trombectomia completa; (c) impossibilidade de rastrear o desfecho após transferência entre estabelecimentos por ausência de identificador determinístico de paciente no SIH-RD; e (d) **censura à direita nos últimos meses de 2025** (média de 310 internações/mês entre jan–set/2025 contra 185 em nov/2025 e 165 em dez/2025), decorrente do atraso de faturamento de AIHs apresentadas em competências de 2026.

---

*Relatório gerado automaticamente pelo script `scripts/analise_avc_mt.R`. Tabelas em formato CSV exportadas para o diretório `outputs/`.*
