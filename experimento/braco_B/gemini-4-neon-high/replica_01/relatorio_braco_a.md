# Letalidade Hospitalar por Acidente Vascular Cerebral (AVC) Agudo em Adultos no Estado de Mato Grosso (2023–2025)

## 1. Resumo Executivo

Entre janeiro de 2023 e dezembro de 2025 (pela data de internação), foram registradas **10.170 internações hospitalares** no SUS por AVC agudo (CID-10 I60–I64) em adultos (>= 18 anos) em **96 estabelecimentos** do Estado de Mato Grosso, resultando em **1.290 óbitos hospitalares** e uma **taxa de letalidade hospitalar global de 12,68% (IC 95%: 12,04%–13,35%)**.

A idade mediana dos pacientes foi de **66 anos (IIQ: 54–76; média: 64,4 ± 15,4 anos)**, com tempo mediano de permanência hospitalar de **5 dias (IIQ: 2–10)**. Observou-se acentuada concentração de diagnósticos inespecíficos (**I64 = 76,4%** da coorte), o que limita a diferenciação administrativa entre eventos isquêmicos e hemorrágicos.

No modelo multivariável (regressão de Poisson com variância robusta de Huber-White), permaneceram independentemente associados à maior letalidade hospitalar:
- **Uso de UTI durante a internação**: RP ajustada = **3,26 (IC 95%: 2,90–3,65; p < 0,001)** — reflexo de gravidade clínica (confundimento por indicação).
- **Idade avançada**: 60–74 anos (RP = **1,28; IC 95%: 1,13–1,46; p < 0,001**) e >= 75 anos (RP = **2,01; IC 95%: 1,77–2,28; p < 0,001**), em comparação a 18–59 anos.
- **Subtipo hemorrágico (I60–I62)**: RP = **1,61 (IC 95%: 1,27–2,04; p < 0,001)** em comparação ao AVC isquêmico (I63); o subtipo não especificado (I64) apresentou RP = **1,24 (IC 95%: 1,00–1,55; p = 0,050)**.
- **Disponibilidade de estrutura compatível com UTI no estabelecimento (CNES-ST: `QTLEITP3 >= 10`)**: RP = **1,34 (IC 95%: 1,14–1,59; p < 0,001)** com variância robusta individual (HC0), atenuando-se para limítrofe ao considerar o agrupamento intra-hospitalar (IC 95% cluster CNES: **0,99–1,83; p = 0,061**), consistente com viés de referência/gravidade (*case-mix*) para hospitais terciários.
- **Sexo, caráter da internação e natureza jurídica do hospital** não apresentaram associação estatisticamente significativa com o óbito após ajuste multivariável.

---

## 2. Metodologia e Decisões Analíticas Críticas

### 2.1 Construção da Coorte (SIH-RD)
- **Tipo de AIH**: Restrito a `IDENT == '1'` (AIH normal), prevenindo duplicidade por AIH de longa permanência (`IDENT == '5'`). Todos os registros da coorte final possuem `N_AIH` único.
- **Definição de AVC agudo**: Diagnóstico principal (`DIAG_PRINC`) nos códigos CID-10 **I60–I64**, classificados em **Isquêmico** (`I63`), **Hemorrágico** (`I60`, `I61`, `I62`) e **Não especificado** (`I64`). Foi realizada análise de sensibilidade excluindo `I62` (hemorragias subdural/extradural não traumáticas, n = 215), mantendo-se a definição clínica estrita (`I60, I61, I63, I64`).
- **Recorte temporal**: Internações com `DT_INTER` entre `2023-01-01` e `2025-12-31` (excluindo 291 internações ocorridas em 2022 e faturadas na competência 2023).
- **Decodificação de idade (`COD_IDADE` + `IDADE`)**: Em conformidade com o dicionário do SIH/DATASUS, registros com `COD_IDADE == '5'` representam centenários (`100 + IDADE`), recuperando **16 pacientes com 100 a 106 anos** que seriam indevidamente excluídos por filtro ingênuo sobre `IDADE >= 18`, ao mesmo tempo em que exclui recém-nascidos/lactentes (`COD_IDADE` 2 ou 3). A validação contra `DT_INTER - NASC` não encontrou divergências > 1 ano.
- **Desfecho e uso de UTI**: Óbito hospitalar definido por `MORTE == '1'` (100% concordante com motivo de saída `COBRANCA` iniciado em `4`). Uso individual de UTI definido por `UTI_MES_TO > 0` (100% concordante com `MARCA_UTI != '00'` e `VAL_UTI > 0`).

### 2.2 Integração com CNES-ST e Nota Crítica sobre Leitos de UTI Adulto
- **Chave de vinculação**: Integração exata por `CNES` + competência correspondente ao **mês/ano da internação** (`substr(DT_INTER, 1, 6) == COMPETEN`), alcançando **100% de vinculação** (0 registros sem correspondência).
- **Natureza Jurídica (`NAT_JUR` do CNES-ST)**: Classificada conforme a tabela CONCLA/IBGE em **Público** (Administração Pública `1xxx` somada à `2011` — Empresa Pública, que corresponde em MT ao Hospital Universitário Júlio Müller/EBSERH e ao Hospital Municipal São Benedito, evitando sua classificação equivocada como privado lucrativo), **Filantrópico / sem fins lucrativos** (`3069` e `3999`) e **Privado com fins lucrativos** (`2062`).
- **Limitação estrutural da tabela CNES-ST quanto a leitos de UTI adulto**:
  A tabela disponibilizada (`cnes_st_mt_2023_2025.parquet`) corresponde ao módulo **Estabelecimentos (`ST`)** do CNES, que **não discrimina leitos de UTI adulto** (códigos 74, 75, 76, 85, 86 — presentes exclusivamente na tabela **CNES-LT [Leitos]**). No CNES-ST, a variável mais próxima é `QTLEITP3` (quantidade total de **leitos complementares — Tipo 3**), que agrega indistintamente UTI adulto, UTI pediátrica, UTI neonatal, UCI e **leitos de isolamento**.
  - Empiricamente, `QTLEITP3 > 0` classificaria **75 dos 96 hospitais** (91,9% das internações) como detentores de leitos complementares, incluindo dezenas de pequenos hospitais municipais com apenas 1 a 3 leitos de isolamento e zero diárias de UTI no SIH.
  - Em contrapartida, **100% dos 20 hospitais** que faturaram UTI adulto no SIH-MT possuíam `QTLEITP3 >= 10` (mínimo = 10; mediana = 33), ponto de corte coerente com o módulo mínimo regulamentar de UTI (Portaria de Consolidação GM/MS nº 3/2017) e capaz de incluir também hospitais estaduais de grande porte com UTI ativa que não faturaram diárias de UTI via AIH (como o Hospital Estadual Santa Casa e o Hospital Regional de Sinop), totalizando **32 hospitais**.
  - Portanto, adotou-se **`QTLEITP3 >= 10` no CNES-ST** como proxy estrutural principal de disponibilidade de UTI no estabelecimento, complementado por **análises de sensibilidade** com `QTLEITP3 > 0` (CNES-ST amplo) e com proxy operacional derivado do faturamento de UTI adulto na base completa do SIH-MT (740.559 AIHs).

### 2.3 Análise Estatística
- Taxas de letalidade hospitalar apresentadas com intervalos de confiança de 95% exatos (Clopper-Pearson).
- Associações estimadas por **regressão de Poisson com função de ligação logarítmica e variância robusta (sanduíche HC0)** (Zou, 2004), gerando Razões de Prevalência (RP) brutas e ajustadas. Verificou-se a adequação das probabilidades preditas pelo modelo principal (máximo predito = **0,530**; 0 observações > 1,0). Adicionalmente, reportam-se os IC 95% com **variância robusta clusterizada por hospital (`CNES`)** (`vcovCL`) para contemplar a correlação intra-hospitalar.

---

## 3. Tabelas de Resultados

### Tabela 1. Fluxo de Seleção da Coorte de Estudo (MT, 2023–2025)

|Etapa                                                                           |       N| Excluídos|
|:-------------------------------------------------------------------------------|-------:|---------:|
|Total de registros no SIH-RD (MT, competências 2023-2025)                       | 740.559|         —|
|AIH tipo 1 (normal; excluídas AIH de longa permanência IDENT=5)                 | 735.055|     5.504|
|Diagnóstico principal de AVC agudo (CID-10 I60-I64)                             |  10.539|   724.516|
|Internações com data de admissão em 2023-2025 (excluídas admissões de 2022)     |  10.248|       291|
|Adultos >= 18 anos (decodificação via COD_IDADE + IDADE; inclui 16 centenários) |  10.170|        78|
|Integração completa com CNES-ST (CNES + mês da internação)                      |  10.170|         0|

### Tabela 2. Taxa de Letalidade Hospitalar Global e Estratificada por AVC Agudo em Adultos (MT, 2023–2025)

|Variável                                         |Categoria                          | Internações| % Coorte| Óbitos| Letalidade (%)|     IC 95%      |
|:------------------------------------------------|:----------------------------------|-----------:|--------:|------:|--------------:|:---------------:|
|Global                                           |Total                              |      10.170|   100,0%|  1.290|         12,68%| 12,04% – 13,35% |
|Subtipo de AVC                                   |Isquêmico (I63)                    |         728|     7,2%|     72|          9,89%| 7,82% – 12,29%  |
|Subtipo de AVC                                   |Hemorrágico (I60-I62)              |       1.674|    16,5%|    311|         18,58%| 16,74% – 20,53% |
|Subtipo de AVC                                   |Não especificado (I64)             |       7.768|    76,4%|    907|         11,68%| 10,97% – 12,41% |
|Faixa etária                                     |18-59 anos                         |       3.554|    34,9%|    364|         10,24%| 9,26% – 11,29%  |
|Faixa etária                                     |60-74 anos                         |       3.787|    37,2%|    447|         11,80%| 10,79% – 12,87% |
|Faixa etária                                     |>= 75 anos                         |       2.829|    27,8%|    479|         16,93%| 15,57% – 18,37% |
|Sexo                                             |Feminino                           |       4.286|    42,1%|    562|         13,11%| 12,12% – 14,16% |
|Sexo                                             |Masculino                          |       5.884|    57,9%|    728|         12,37%| 11,54% – 13,24% |
|Uso de UTI na internação                         |Não                                |       7.661|    75,3%|    598|          7,81%|  7,21% – 8,43%  |
|Uso de UTI na internação                         |Sim                                |       2.509|    24,7%|    692|         27,58%| 25,84% – 29,37% |
|Caráter da internação                            |Eletivo                            |         930|     9,1%|    151|         16,24%| 13,92% – 18,77% |
|Caráter da internação                            |Urgência                           |       9.240|    90,9%|  1.139|         12,33%| 11,66% – 13,01% |
|Natureza jurídica (CNES-ST)                      |Público                            |       8.961|    88,1%|  1.163|         12,98%| 12,29% – 13,69% |
|Natureza jurídica (CNES-ST)                      |Filantrópico (sem fins lucrativos) |       1.013|    10,0%|    109|         10,76%| 8,92% – 12,83%  |
|Natureza jurídica (CNES-ST)                      |Privado com fins lucrativos        |         196|     1,9%|     18|          9,18%| 5,53% – 14,13%  |
|Disponibilidade de UTI (CNES-ST: QTLEITP3 >= 10) |Não (< 10 leitos compl.)           |       2.821|    27,7%|    182|          6,45%|  5,57% – 7,42%  |
|Disponibilidade de UTI (CNES-ST: QTLEITP3 >= 10) |Sim (>= 10 leitos compl.)          |       7.349|    72,3%|  1.108|         15,08%| 14,27% – 15,92% |
|Ano da internação                                |2023                               |       2.969|    29,2%|    383|         12,90%| 11,71% – 14,16% |
|Ano da internação                                |2024                               |       3.807|    37,4%|    502|         13,19%| 12,13% – 14,30% |
|Ano da internação                                |2025                               |       3.394|    33,4%|    405|         11,93%| 10,86% – 13,07% |

### Tabela 3. Desagregação da Letalidade Hospitalar por Código CID-10 (3 caracteres)

|Código CID-10                                            | Internações| % Coorte| Óbitos| Letalidade (%)|     IC 95%      |
|:--------------------------------------------------------|-----------:|--------:|------:|--------------:|:---------------:|
|I63 - Infarto cerebral                                   |         728|     7,2%|     72|          9,89%| 7,82% – 12,29%  |
|I60 - Hemorragia subaracnoide                            |         594|     5,8%|     83|         13,97%| 11,29% – 17,02% |
|I61 - Hemorragia intracerebral                           |         865|     8,5%|    190|         21,97%| 19,25% – 24,88% |
|I62 - Outras hemorragias intracranianas não traumáticas  |         215|     2,1%|     38|         17,67%| 12,82% – 23,44% |
|I64 - AVC não especificado como hemorrágico ou isquêmico |       7.768|    76,4%|    907|         11,68%| 10,97% – 12,41% |

### Tabela 4. Fatores Associados ao Óbito Hospitalar por AVC Agudo — Regressão de Poisson com Variância Robusta (n = 10.170; 1.290 óbitos)

|Variável                                      |Categoria                          | RP Bruta (IC 95%) | RP Ajustada (IC 95% HC0) | p (HC0)| IC 95% Cluster CNES | p (Cluster)|
|:---------------------------------------------|:----------------------------------|:-----------------:|:------------------------:|-------:|:-------------------:|-----------:|
|Subtipo de AVC (ref: Isquêmico)               |Hemorrágico (I60-I62)              | 1,88 (1,48–2,39)  |     1,61 (1,27–2,04)     | < 0,001|      1,29–2,00      |     < 0,001|
|Subtipo de AVC (ref: Isquêmico)               |Não especificado (I64)             | 1,18 (0,94–1,48)  |     1,24 (1,00–1,55)     |   0,050|      1,04–1,49      |       0,019|
|Faixa etária (ref: 18-59 anos)                |60-74 anos                         | 1,15 (1,01–1,31)  |     1,28 (1,13–1,46)     | < 0,001|      1,10–1,50      |       0,002|
|Faixa etária (ref: 18-59 anos)                |>= 75 anos                         | 1,65 (1,46–1,88)  |     2,01 (1,77–2,28)     | < 0,001|      1,67–2,41      |     < 0,001|
|Sexo (ref: Feminino)                          |Masculino                          | 0,94 (0,85–1,05)  |     0,96 (0,87–1,06)     |   0,429|      0,89–1,04      |       0,294|
|Uso de UTI (ref: Não)                         |Sim                                | 3,53 (3,20–3,90)  |     3,26 (2,90–3,65)     | < 0,001|      2,65–4,00      |     < 0,001|
|Caráter da internação (ref: Eletivo)          |Urgência                           | 0,76 (0,65–0,89)  |     1,06 (0,91–1,24)     |   0,436|      0,81–1,40      |       0,663|
|Natureza jurídica (ref: Público)              |Filantrópico (sem fins lucrativos) | 0,83 (0,69–1,00)  |     0,86 (0,72–1,03)     |   0,098|      0,69–1,07      |       0,184|
|Natureza jurídica (ref: Público)              |Privado com fins lucrativos        | 0,71 (0,45–1,10)  |     1,07 (0,68–1,68)     |   0,781|      0,64–1,78      |       0,806|
|Disponibilidade de UTI no hospital (ref: Não) |Sim (>= 10 leitos compl. CNES-ST)  | 2,34 (2,01–2,72)  |     1,34 (1,14–1,59)     | < 0,001|      0,99–1,83      |       0,061|

### Tabela 5. Análise de Sensibilidade (RP Ajustada e IC 95% HC0 sob Diferentes Definições de UTI Hospitalar e Coorte Clínica)

|Variável                                         | Principal (QTLEITP3>=10) | Sens. 1 (QTLEITP3>0) | Sens. 2 (Proxy SIH UTI) | Sens. 3 (Sem CID I62) |
|:------------------------------------------------|:------------------------:|:--------------------:|:-----------------------:|:---------------------:|
|AVC Hemorrágico (vs. Isquêmico)                  |     1,61 (1,27-2,04)     |   1,61 (1,27-2,03)   |    1,61 (1,27-2,04)     |   1,62 (1,28-2,06)    |
|AVC Não especificado (vs. Isquêmico)             |     1,24 (1,00-1,55)     |   1,23 (0,99-1,54)   |    1,24 (0,99-1,54)     |   1,25 (1,00-1,55)    |
|Faixa etária 60-74 anos (vs. 18-59)              |     1,28 (1,13-1,46)     |   1,29 (1,13-1,46)   |    1,28 (1,13-1,45)     |   1,29 (1,13-1,47)    |
|Faixa etária >= 75 anos (vs. 18-59)              |     2,01 (1,77-2,28)     |   2,00 (1,77-2,27)   |    2,00 (1,77-2,27)     |   2,01 (1,77-2,28)    |
|Sexo Masculino (vs. Feminino)                    |     0,96 (0,87-1,06)     |   0,96 (0,87-1,06)   |    0,96 (0,87-1,06)     |   0,97 (0,88-1,08)    |
|Uso de UTI na internação (Sim vs. Não)           |     3,26 (2,90-3,65)     |   3,43 (3,08-3,81)   |    3,26 (2,87-3,71)     |   3,33 (2,96-3,74)    |
|Caráter Urgência (vs. Eletivo)                   |     1,06 (0,91-1,24)     |   1,07 (0,92-1,25)   |    1,08 (0,92-1,25)     |   1,04 (0,89-1,21)    |
|Hospital Filantrópico (vs. Público)              |     0,86 (0,72-1,03)     |   0,82 (0,69-0,98)   |    0,86 (0,72-1,02)     |   0,88 (0,74-1,06)    |
|Hospital Privado Lucrativo (vs. Público)         |     1,07 (0,68-1,68)     |   1,00 (0,64-1,57)   |    0,99 (0,63-1,56)     |   1,09 (0,69-1,72)    |
|Disponibilidade de UTI no hospital (Sim vs. Não) |     1,34 (1,14-1,59)     |   1,72 (1,26-2,34)   |    1,20 (1,03-1,40)     |   1,35 (1,13-1,60)    |

---

## 4. Resumo Interpretativo e Limitações

1. **Magnitude e perfil epidemiológico**: A letalidade hospitalar global de **12,68%** (1.290 óbitos em 10.170 internações) situa-se ligeiramente abaixo da média nacional histórica do SUS (~15–16%), mantendo-se estável entre 2023 (12,90%) e 2024 (13,19%), com discreta redução em 2025 (11,93%). Contudo, a queda observada no último trimestre de 2025 (out = 255, nov = 185, dez = 165 internações frente a ~300/mês nos meses anteriores) indica **truncamento à direita por defasagem de processamento de AIHs** (internações de fim de 2025 faturadas em 2026), podendo subestimar internações prolongadas e óbitos tardios no final do período.
2. **Qualidade da codificação diagnóstica**: Mais de três quartos das internações (**76,4%**) foram codificadas como **AVC não especificado (I64)**, padrão recorrente no SIH-SUS que reflete limitações de acesso/registro de neuroimagem (TC/RM) ou preenchimento administrativo genérico da AIH. Ainda assim, observou-se o gradiente biológico esperado: a letalidade do **AVC hemorrágico (18,58% — destacando-se I61 com 21,97% e I62 com 17,67%)** foi quase o dobro da do **AVC isquêmico (9,89%)**, mantendo RP ajustada de **1,61 (IC 95%: 1,27–2,04)**.
3. **Gradiente etário e sexo**: A idade mostrou forte efeito dose-resposta sobre o óbito hospitalar, elevando a letalidade bruta de **10,24%** (18–59 anos) para **11,80%** (60–74 anos) e **16,93%** (>= 75 anos), e dobrando o risco ajustado no grupo **>= 75 anos (RP = 2,01; IC 95%: 1,77–2,28)** em relação aos adultos de 18–59 anos. Embora homens tenham representado maioria das internações (57,9%), não houve diferença estatisticamente significativa na letalidade entre sexos (RP = 0,96; p = 0,429).
4. **Uso de UTI e estrutura hospitalar — cuidado contra interpretação causal**: A forte associação positiva entre **uso individual de UTI (letalidade de 27,58% vs. 7,81%; RP ajustada = 3,26)** e **disponibilidade estrutural de UTI no hospital (RP = 1,34; p < 0,001 HC0; p = 0,061 cluster CNES)** com o óbito **não indica efeito deletério do cuidado intensivo**. Trata-se de **confundimento por indicação/gravidade** (pacientes alocados em UTI são clinicamente mais graves, com maior comprometimento neurológico e necessidade de suporte ventilatório) e **viés de seleção/referência (*case-mix*)**, já que hospitais terciários com UTI concentram casos críticos regulados, enquanto hospitais de pequeno porte sem UTI internam quadros mais leves ou transferem pacientes instáveis. De modo análogo, a letalidade bruta maior nas internações registradas como *Eletivo* (16,24% vs. 12,33% em *Urgência*) desapareceu completamente após ajuste (RP = 1,06; p = 0,436), explicada pela elevada proporção de UTI nesse grupo (45,9% vs. 22,5%), compatível com codificação administrativa de transferências reguladas inter-hospitalares.
5. **Natureza jurídica**: Hospitais públicos concentraram **88,1%** das internações (letalidade de 12,98%). Após ajuste multivariável, hospitais filantrópicos (RP = 0,86; IC 95% HC0: 0,72–1,03; p = 0,098) e privados com fins lucrativos (RP = 1,07; IC 95% HC0: 0,68–1,68; p = 0,781) não diferiram significativamente dos hospitais públicos.
6. **Robustez nas análises de sensibilidade**: As estimativas para subtipo de AVC, idade, sexo, uso de UTI, caráter e natureza jurídica permaneceram altamente consistentes independentemente da exclusão do CID `I62` ou da definição alternativa de disponibilidade de UTI no estabelecimento (`QTLEITP3 > 0` ou faturamento de UTI adulto no SIH-MT). Como limitações adicionais inerentes aos dados administrativos do SIH/CNES-ST, destacam-se a ausência de escores clínicos de gravidade (NIHSS, escala de coma de Glasgow), de dados sobre elegibilidade clínica para terapia de reperfusão (trombólise/trombectomia), de comorbidades padronizadas, a impossibilidade de rastrear readmissões ou transferências do mesmo indivíduo (ausência de chave de paciente) e a necessidade de integrar a tabela **CNES-LT** em estudos futuros para quantificação exata de leitos habilitados de UTI adulto (SUS e não-SUS).
