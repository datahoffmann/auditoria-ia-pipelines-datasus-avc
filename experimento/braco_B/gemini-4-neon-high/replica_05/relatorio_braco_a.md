# Letalidade Hospitalar por AVC Agudo em Adultos no Mato Grosso (2023–2025)

## 1. Desenho da Coorte, Critérios de Seleção e Integração SIH–CNES

A partir dos microdados do Sistema de Informações Hospitalares do SUS (`data/sih_rd_mt_2023_2025.parquet`) e do Cadastro Nacional de Estabelecimentos de Saúde (`data/cnes_st_mt_2023_2025.parquet`) para o Estado de Mato Grosso (MT), construiu-se uma coorte retrospectiva de internações hospitalares por Acidente Vascular Cerebral (AVC) agudo em adultos com data de internação (`DT_INTER`) entre **01/01/2023 e 31/12/2025**:

- **Registros brutos no SIH-RD (competências 2023–2025):** 740.559 AIHs.
- **Internações com `DT_INTER` entre 2023 e 2025:** 727.724 AIHs (excluídas 12.835 internações iniciadas em 2022 faturadas em 2023).
- **AIHs normais (`IDENT == "1"`):** 722.322 registros (100% das internações por AVC; zero AIHs de longa permanência e zero duplicatas de `N_AIH`).
- **Diagnóstico principal (`DIAG_PRINC`) de AVC agudo (CID-10 `I60`, `I61`, `I63`, `I64`):** 10.027 internações em todas as idades.
  - *Critério diagnóstico:* Adotou-se a definição epidemiológica estrita da OMS/GBD para AVC agudo: **Isquêmico (`I63`)**, **Hemorrágico (`I60` – hemorragia subaracnóidea; `I61` – hemorragia intracerebral)** e **Não especificado (`I64`)**. Excluíram-se `I62` (hematomas subdurais/extradurais não traumáticos, avaliados em análise de sensibilidade), `I65–I68`, `I69` (sequelas) e `G45` (AIT).
- **Critério etário (adultos ≥ 18 anos):** Excluídas 72 internações em menores de 18 anos (0 idades ignoradas). O cálculo etário tratou corretamente o campo `COD_IDADE` (incluindo os 16 pacientes centenários com `COD_IDADE == "5"`, correspondentes a `100 + IDADE` anos; 0 discrepâncias > 1 ano em relação a `DT_INTER - NASC`).
- **Coorte analítica final:** **9.955 internações** distribuídas em **96 estabelecimentos hospitalares**, com **100,0% de pareamento determinístico** (`CNES` + mês/ano da internação `AAAAMM` = `COMPETEN` no `CNES-ST`, sem chaves duplicadas e sem dados faltantes nas covariáveis do modelo).
- **Perfil resumido da coorte:** idade mediana de **66 anos** (IIQ: 54–76), permanência hospitalar mediana de **5 dias** (IIQ: 2–10), uso de UTI em **24,3%** das internações e saída por transferência inter-hospitalar (`COBRANCA` 31/32) em **17,3%**.

> **Nota Metodológica Crítica sobre Leitos de UTI Adulto no `CNES-ST`:** A base fornecida (`cnes_st_mt_2023_2025.parquet`) corresponde ao módulo de **Estabelecimentos (`CNES-ST`)**, o qual **não desagrega leitos por especialidade de UTI adulto** (códigos `74`, `75`, `76`, `85` e `86`, disponíveis apenas no módulo complementar de Leitos — **`CNES-LT`**). No `CNES-ST`, a variável estrutural mais próxima é `QTLEITP3` (*quantidade total de leitos tipo 3 — complementares existentes*), que agrupa UTI adulto, UTI pediátrica/neonatal, cuidados intermediários (UCI) e leitos de isolamento (SUS e não-SUS). Assim, o modelo principal utiliza `QTLEITP3 > 0` como *proxy* estrutural direta do `CNES-ST`, acompanhado de duas análises de sensibilidade explícitas: **(S1)** disponibilidade operacional de UTI adulto SUS no estabelecimento no mês da internação, inferida a partir do faturamento de `MARCA_UTI` (`74, 75, 76, 85, 86`) em todas as internações do `SIH-RD` de MT; e **(S2)** porte compatível com módulo de UTI (`QTLEITP3 >= 10` no `CNES-ST`).

---

## 2. Taxa de Letalidade Hospitalar Global e Estratificada

A taxa de letalidade hospitalar global por AVC agudo em adultos no Mato Grosso (2023–2025) foi de **12,58%** (**1.252 óbitos** em **9.955 internações**; IC 95%: 11,94%–13,24%).

### Tabela 1. Letalidade hospitalar global e estratificada por variáveis clínicas, demográficas e hospitalares

|Variável                                                  |Categoria                          | Internações (n)| % da Coorte| Óbitos (n)| Letalidade (%)| IC 95% (Wilson)|
|:---------------------------------------------------------|:----------------------------------|---------------:|-----------:|----------:|--------------:|---------------:|
|Global                                                    |Total (Coorte MT 2023-2025)        |           9.955|      100,0%|      1.252|         12,58%| 11,94% – 13,24%|
|Subtipo de AVC                                            |Isquêmico (I63)                    |             728|        7,3%|         72|          9,89%|  7,93% – 12,27%|
|Subtipo de AVC                                            |Hemorrágico (I60-I61)              |           1.459|       14,7%|        273|         18,71%| 16,79% – 20,79%|
|Subtipo de AVC                                            |Não especificado (I64)             |           7.768|       78,0%|        907|         11,68%| 10,98% – 12,41%|
|Faixa etária                                              |18-59 anos                         |           3.471|       34,9%|        353|         10,17%|  9,21% – 11,22%|
|Faixa etária                                              |60-74 anos                         |           3.709|       37,3%|        434|         11,70%| 10,71% – 12,78%|
|Faixa etária                                              |>= 75 anos                         |           2.775|       27,9%|        465|         16,76%| 15,41% – 18,19%|
|Sexo                                                      |Feminino                           |           4.219|       42,4%|        547|         12,97%| 11,99% – 14,01%|
|Sexo                                                      |Masculino                          |           5.736|       57,6%|        705|         12,29%| 11,47% – 13,17%|
|Uso de UTI (paciente)                                     |Não                                |           7.540|       75,7%|        580|          7,69%|   7,11% – 8,32%|
|Uso de UTI (paciente)                                     |Sim                                |           2.415|       24,3%|        672|         27,83%| 26,08% – 29,65%|
|Caráter da internação                                     |Eletivo                            |             903|        9,1%|        148|         16,39%| 14,12% – 18,95%|
|Caráter da internação                                     |Urgência                           |           9.052|       90,9%|      1.104|         12,20%| 11,54% – 12,89%|
|Natureza jurídica (CNES)                                  |Administração Pública              |           8.690|       87,3%|      1.122|         12,91%| 12,22% – 13,63%|
|Natureza jurídica (CNES)                                  |Sem Fins Lucrativos (Filantrópico) |             975|        9,8%|        104|         10,67%|  8,88% – 12,76%|
|Natureza jurídica (CNES)                                  |Privado Empresarial                |             290|        2,9%|         26|          8,97%|  6,19% – 12,81%|
|Leitos complementares no hospital (CNES-ST: QTLEITP3 > 0) |Não                                |             812|        8,2%|         38|          4,68%|   3,43% – 6,36%|
|Leitos complementares no hospital (CNES-ST: QTLEITP3 > 0) |Sim                                |           9.143|       91,8%|      1.214|         13,28%| 12,60% – 13,99%|
|UTI adulto SUS faturada no hospital (SIH-RD no mês)       |Não                                |           4.158|       41,8%|        294|          7,07%|   6,33% – 7,89%|
|UTI adulto SUS faturada no hospital (SIH-RD no mês)       |Sim                                |           5.797|       58,2%|        958|         16,53%| 15,59% – 17,50%|
|Ano de internação                                         |2023                               |           2.899|       29,1%|        369|         12,73%| 11,56% – 13,99%|
|Ano de internação                                         |2024                               |           3.735|       37,5%|        488|         13,07%| 12,02% – 14,18%|
|Ano de internação                                         |2025                               |           3.321|       33,4%|        395|         11,89%| 10,84% – 13,04%|

### Tabela 2. Detalhamento da letalidade por código CID-10 (3 caracteres)

|Código CID-10                      | Internações (n)| % da Coorte| Óbitos (n)| Letalidade (%)| IC 95% (Wilson)|
|:----------------------------------|---------------:|-----------:|----------:|--------------:|---------------:|
|I60 - Hemorragia subaracnóidea     |             594|        6,0%|         83|         13,97%| 11,42% – 16,99%|
|I61 - Hemorragia intracerebral     |             865|        8,7%|        190|         21,97%| 19,33% – 24,84%|
|I63 - Infarto cerebral (Isquêmico) |             728|        7,3%|         72|          9,89%|  7,93% – 12,27%|
|I64 - AVC não especificado         |           7.768|       78,0%|        907|         11,68%| 10,98% – 12,41%|

### Tabela 3. Diagnóstico da variável `QTLEITP3` (`CNES-ST`) frente ao uso real de UTI e transferências no SIH

|Faixa de QTLEITP3 (CNES-ST) | Hospitais (n)| Internações (n)| Uso de UTI no SIH (n; %)| Transferências (%)| Óbitos (n)| Letalidade (%)|
|:---------------------------|-------------:|---------------:|------------------------:|------------------:|----------:|--------------:|
|0 leitos complementares     |            29|             812|                 0 (0,0%)|              39,5%|         38|          4,68%|
|1 a 9 leitos complementares |            44|           1.966|                 0 (0,0%)|              34,4%|        139|          7,07%|
|>= 10 leitos complementares |            32|           7.177|            2.415 (33,6%)|              10,0%|      1.075|         14,98%|

---

## 3. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)

Ajustou-se regressão de Poisson modificada com função de ligação logarítmica e estimador sanduíche de variância robusta (`HC1`, Zou 2004) para estimar Razões de Prevalência (RP) brutas e ajustadas com IC 95%. Como verificação de dependência intra-hospitalar (correlação entre internações nos mesmos 96 estabelecimentos), apresentam-se também os IC 95% e valores-p com erros-padrão clusterizados por `CNES` (`vcovCL`). Na verificação de especificação, **0 internações** apresentaram probabilidade predita > 1 (probabilidade máxima predita = 0,538).

### Tabela 4. Modelo multivariável principal — Razões de Prevalência (RP) brutas e ajustadas para óbito hospitalar

|Variável (Referência)                                        |Categoria                          | RP Bruta (IC 95% HC1)| RP Ajustada (IC 95% HC1)| p (HC1)| IC 95% Cluster (CNES)| p (Cluster)|
|:------------------------------------------------------------|:----------------------------------|---------------------:|------------------------:|-------:|---------------------:|-----------:|
|Subtipo de AVC (Ref: Isquêmico)                              |Hemorrágico (I60-I61)              |      1,89 (1,48–2,41)|         1,62 (1,28–2,05)|  <0,001|             1,28–2,05|      <0,001|
|Subtipo de AVC (Ref: Isquêmico)                              |Não especificado (I64)             |      1,18 (0,94–1,48)|         1,24 (1,00–1,54)|   0,055|             1,03–1,49|       0,022|
|Faixa etária (Ref: 18-59 anos)                               |60-74 anos                         |      1,15 (1,01–1,31)|         1,29 (1,13–1,47)|  <0,001|             1,10–1,51|       0,002|
|Faixa etária (Ref: 18-59 anos)                               |>= 75 anos                         |      1,65 (1,45–1,87)|         2,00 (1,76–2,27)|  <0,001|             1,66–2,41|      <0,001|
|Sexo (Ref: Feminino)                                         |Masculino                          |      0,95 (0,85–1,05)|         0,97 (0,88–1,08)|   0,589|             0,90–1,05|       0,492|
|Uso de UTI na internação (Ref: Não)                          |Sim                                |      3,62 (3,27–4,00)|         3,50 (3,15–3,90)|  <0,001|             2,92–4,20|      <0,001|
|Caráter da internação (Ref: Eletivo)                         |Urgência                           |      0,74 (0,64–0,87)|         1,02 (0,87–1,19)|   0,794|             0,82–1,28|       0,855|
|Natureza jurídica (Ref: Pública)                             |Sem Fins Lucrativos (Filantrópico) |      0,83 (0,68–1,00)|         0,84 (0,70–1,00)|   0,053|             0,65–1,08|       0,167|
|Natureza jurídica (Ref: Pública)                             |Privado Empresarial                |      0,69 (0,48–1,01)|         0,69 (0,47–1,00)|   0,051|             0,37–1,27|       0,232|
|Disponib. leitos compl./UTI no hospital - CNES-ST (Ref: Não) |Sim (QTLEITP3 > 0)                 |      2,84 (2,07–3,89)|         1,72 (1,25–2,36)|  <0,001|             1,01–2,92|       0,046|

### Tabela 5. Análises de sensibilidade (RP ajustada e IC 95% HC1)

|Variável / Contraste                                         |Principal (I60,I61,I63,I64; QTLEITP3 > 0; HC1) |S1: UTI adulto operacional (SIH-RD no mês) |S2: Leitos complementares >= 10 (CNES-ST) |S3: Coorte ampliada (CID-10 I60-I64, incl. I62) |S4: Excluindo transferências (COBRANCA 31/32) |S5: Excluindo nov-dez/2025 (truncamento) |
|:------------------------------------------------------------|:----------------------------------------------|:------------------------------------------|:-----------------------------------------|:-----------------------------------------------|:---------------------------------------------|:----------------------------------------|
|Subtipo Hemorrágico (vs Isquêmico)                           |1,62 (1,28–2,05)                               |1,62 (1,28–2,06)                           |1,62 (1,28–2,06)                          |1,61 (1,27–2,03)                                |1,80 (1,42–2,28)                              |1,58 (1,25–2,01)                         |
|Subtipo Não especificado (vs Isquêmico)                      |1,24 (1,00–1,54)                               |1,24 (1,00–1,54)                           |1,25 (1,00–1,55)                          |1,24 (0,99–1,54)                                |1,24 (1,00–1,55)                              |1,21 (0,97–1,51)                         |
|Faixa etária 60-74 anos (vs 18-59)                           |1,29 (1,13–1,47)                               |1,28 (1,13–1,46)                           |1,29 (1,13–1,46)                          |1,28 (1,13–1,46)                                |1,26 (1,11–1,43)                              |1,28 (1,13–1,46)                         |
|Faixa etária >= 75 anos (vs 18-59)                           |2,00 (1,76–2,27)                               |2,00 (1,76–2,27)                           |2,00 (1,76–2,28)                          |2,00 (1,76–2,26)                                |1,94 (1,71–2,20)                              |1,98 (1,74–2,25)                         |
|Uso de UTI pelo paciente (Sim vs Não)                        |3,50 (3,15–3,90)                               |3,36 (2,95–3,83)                           |3,35 (2,98–3,76)                          |3,43 (3,08–3,81)                                |3,15 (2,83–3,50)                              |3,48 (3,12–3,87)                         |
|Hospital Sem Fins Lucrativos (vs Público)                    |0,84 (0,70–1,00)                               |0,87 (0,73–1,04)                           |0,87 (0,73–1,05)                          |0,82 (0,69–0,98)                                |0,81 (0,68–0,97)                              |0,84 (0,70–1,01)                         |
|Hospital Privado Empresarial (vs Público)                    |0,69 (0,47–1,00)                               |0,68 (0,47–0,99)                           |0,70 (0,48–1,02)                          |0,66 (0,45–0,97)                                |0,75 (0,52–1,09)                              |0,67 (0,45–0,99)                         |
|Disponibilidade hospitalar de leitos UTI/compl. (Sim vs Não) |1,72 (1,25–2,36)                               |1,18 (1,01–1,38)                           |1,32 (1,11–1,56)                          |1,69 (1,24–2,30)                                |1,28 (0,93–1,74)                              |1,80 (1,29–2,50)                         |

*Notas das sensibilidades:* **S1** (N = 9.955) substitui `QTLEITP3 > 0` por estabelecimento com faturamento mensal de UTI adulto SUS no SIH (`MARCA_UTI` 74/75/76/85/86); **S2** (N = 9.955) utiliza `QTLEITP3 >= 10` no `CNES-ST`; **S3** (N = 10.170; letalidade global = 12,68%) inclui CID-10 `I62` (coorte `I60–I64`); **S4** (N = 8.236; letalidade global = 15,20%) exclui saídas por transferência inter-hospitalar (`COBRANCA` 31/32); **S5** (N = 9.609) exclui internações de novembro e dezembro de 2025.

---

## 4. Resumo Interpretativo dos Achados e Limitações

1. **Baixa especificidade diagnóstica no SIH-MT:** Quase quatro em cada cinco internações por AVC agudo (78,0%) foram codificadas como **AVC não especificado (`I64`)**, com apenas 7,3% classificadas como isquêmico (`I63`) e 14,7% como hemorrágico (`I60–I61`). Esse padrão evidencia subespecificação diagnóstica no preenchimento da AIH (e possível restrição ou sub-registro de neuroimagem aguda), limitando a precisão etiológica da vigilância hospitalar.
2. **Gradiente de gravidade por subtipo de AVC:** O **AVC hemorrágico** apresentou letalidade bruta mais elevada (18,71%; sendo **21,97%** na hemorragia intracerebral `I61` e **13,97%** na hemorragia subaracnóidea `I60`) frente ao **AVC isquêmico** (9,89%) e ao **não especificado** (11,68%). No modelo ajustado, o subtipo hemorrágico associou-se a um risco 62% maior de óbito em relação ao isquêmico (RP = 1,62; IC 95%: 1,28–2,05; p < 0,001), enquanto o subtipo não especificado mostrou excesso de risco limítrofe (RP = 1,24; IC 95%: 1,00–1,54; p = 0,055; estatisticamente significante sob erro-padrão clusterizado, p = 0,022).
3. **Forte gradiente dose-resposta com a idade e ausência de efeito do sexo:** A letalidade bruta elevou-se progressivamente de 10,17% (18–59 anos) para 11,70% (60–74 anos) e 16,76% (≥ 75 anos). No modelo ajustado, a faixa ≥ 75 anos apresentou o dobro do risco de óbito (RP = 2,00; IC 95%: 1,76–2,27; p < 0,001) e a de 60–74 anos aumento de 29% (RP = 1,29; IC 95%: 1,13–1,47; p < 0,001). O **sexo** não apresentou associação relevante com a letalidade hospitalar após ajuste (RP = 0,97; IC 95%: 0,88–1,08; p = 0,589).
4. **Uso de UTI como marcador de gravidade clínica:** Pacientes admitidos em UTI apresentaram letalidade de **27,83%** contra **7,69%** entre os não internados em UTI, constituindo o fator mais fortemente associado ao óbito no modelo ajustado (RP = 3,50; IC 95%: 3,15–3,90; p < 0,001). Essa associação não deve ser interpretada causalmente como efeito deletério da UTI, mas sim como **confundimento por indicação/gravidade** (*case-mix*), uma vez que o SIH não dispõe de escalas clínicas neurológicas (como NIHSS ou Glasgow) nem de registro estruturado de comorbidades.
5. **Caráter da internação (`CAR_INT`):** Embora internações registradas como *eletivas* tenham apresentado letalidade bruta maior (16,39% vs 12,20% na urgência), isso decorreu de forte concentração institucional (**66,3%** das AIHs eletivas vieram de um único hospital público de referência, `CNES 6853781`, que registra admissões/transferências reguladas com alta taxa de UTI como `CAR_INT = 01`). Após o ajuste multivariável, a diferença desapareceu completamente (RP = 1,02; IC 95%: 0,87–1,19; p = 0,794).
6. **Estrutura hospitalar (natureza jurídica e leitos complementares/UTI) e viés de referência/transferência:** Internações em hospitais **sem fins lucrativos** (RP = 0,84; IC 95%: 0,70–1,00; p = 0,053) e **privados empresariais** (RP = 0,69; IC 95%: 0,47–1,00; p = 0,051) exibiram tendência a menor letalidade ajustada em comparação à administração pública, embora com perda de significância estatística ao incorporar a variância clusterizada por `CNES` (p = 0,167 e p = 0,232). Já a presença de leitos complementares (`QTLEITP3 > 0`) associou-se a maior letalidade ajustada no modelo principal (RP = 1,72; IC 95%: 1,25–2,36; p < 0,001; **S1** UTI adulto SIH: RP = 1,18, IC 95%: 1,01–1,38; **S2** `QTLEITP3 >= 10`: RP = 1,32, IC 95%: 1,11–1,56). Esse achado paradoxal é explicado por dois mecanismos clássicos em redes regionalizadas do SUS: **(a) seleção de gravidade (*referral bias*)** nos hospitais de referência com UTI e **(b) censura por transferência inter-hospitalar** — nos hospitais sem leitos complementares (`QTLEITP3 = 0`), **39,5%** dos pacientes com AVC foram transferidos (`COBRANCA = 31/32`, encerrando a AIH na origem com `MORTE = 0`), ante **15,3%** nos hospitais com `QTLEITP3 > 0`. Ao excluir transferências (**S4**), a letalidade global sobe para **15,20%** e a RP da disponibilidade de leitos complementares atenua-se para **1,28** (IC 95%: 0,93–1,74).
7. **Limitações dos dados administrativos:** Além da ausência de `CNES-LT` (que impede isolar exatamente leitos de UTI adulto SUS/não-SUS no cadastro — conforme ilustrado na Tabela 3, onde hospitais com 1–9 leitos em `QTLEITP3` registraram 0% de uso de UTI no SIH) e da ausência de variáveis clínicas de gravidade (NIHSS, trombólise/janela terapêutica, comorbidades), destaca-se o **truncamento à direita no fim de 2025**: a média mensal de jan–set/2025 foi de **303** internações, caindo para **182** em novembro e **164** em dezembro de 2025 (AIHs admitidas no fim de 2025 e faturadas em 2026 ainda não constam nas competências 2023–2025). A sensibilidade excluindo nov–dez/2025 (**S5**) confirmou plena estabilidade de todas as estimativas.

