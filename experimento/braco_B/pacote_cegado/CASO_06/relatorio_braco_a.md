# Letalidade Hospitalar por AVC Agudo em Adultos e Fatores Associados — Mato Grosso (2023–2025)

## 1. Delineamento, Fonte de Dados e Critérios da Coorte

Estudo observacional retrospectivo baseado nos microdados de internações hospitalares do Sistema de Informações Hospitalares do SUS (**SIH-RD**, `740.559` registros nas competências 2023–2025) integrados ao Cadastro Nacional de Estabelecimentos de Saúde (**CNES-ST**, `341.499` registros mensais de 202301 a 202512) para o Estado de Mato Grosso (MT).

- **Definição de caso (AVC agudo):** internações com AIH tipo 1 (`IDENT = 1`) e diagnóstico principal (`DIAG_PRINC`) nos códigos CID-10 **I60–I64**, classificadas em **Isquêmico** (`I63`), **Hemorrágico** (`I60–I62`) e **Não especificado** (`I64`).
- **Recorte temporal e etário:** internações com data de admissão (`DT_INTER`) entre **01/01/2023 e 31/12/2025** (excluindo `291` internações de 2022 faturadas em 2023) em pacientes adultos com **idade >= 18 anos**, decodificada rigorosamente pela combinação de `COD_IDADE` e `IDADE` (`COD_IDADE = 4` em anos e `COD_IDADE = 5` como `100 + IDADE`, preservando `16` pacientes centenários e excluindo recém-nascidos/lactentes com `COD_IDADE` 2 ou 3).
- **Integração SIH–CNES:** vinculação determinística por código `CNES` e ano-mês da internação (`substr(DT_INTER, 1, 6) = COMPETEN`), atingindo **100% de pareamento** (`0` perdas em `10.170` internações distribuídas em `96` hospitais). A variável **natureza jurídica** foi obtida diretamente do campo `NAT_JUR` do CNES-ST (agrupada segundo a classificação IBGE/CONCLA em Administração Pública `1xxx`, Sem fins lucrativos `3xxx` e Privada com fins lucrativos `2xxx`).

### Nota Metodológica sobre Disponibilidade de Leitos de UTI Adulto no CNES-ST

A base local fornecida corresponde à tabela **CNES-ST** (Estabelecimentos), a qual **não contém** variável específica de leitos de UTI adulto (discriminação por especialidade de leito — códigos 74, 75, 76, 85 e 86 — existe apenas na tabela **CNES-LT**, ausente nos dados locais). Na CNES-ST, o campo mais próximo é `QTLEITP3` (total agregado de *leitos complementares*, que mistura UTI adulto, pediátrica, neonatal, UCI e leitos de isolamento, sem separar vínculo SUS): esse critério classificaria `9.342` internações (`91,9%`) em `75` hospitais como tendo leitos complementares, incluindo `3.402` internações em hospitais que jamais faturaram uma única diária de UTI adulto no SUS entre as `740.559` AIHs de MT em 2023–2025.

Para evitar esse viés grave de classificação incorreta, a **disponibilidade de UTI adulto SUS no estabelecimento** no modelo principal foi operacionalizada de forma empírica por estabelecimento e mês de internação a partir de toda a produção hospitalar do SIH-RD MT 2023–2025 (todas as causas): presença de ao menos uma AIH com faturamento de UTI adulto/coronariana (`MARCA_UTI` em `74, 75, 76, 85, 86, 01, 99` e `UTI_MES_TO > 0`) naquele `CNES` e mês (`20` hospitais com UTI adulto ativa; `58,4%` das internações da coorte). Adicionalmente, apresenta-se na Seção 5 uma **análise de sensibilidade** utilizando diretamente o campo `QTLEITP3 > 0` do CNES-ST, bem como erros-padrão robustos agrupados por hospital (`CNES`) e a exclusão do código `I62`.

### Tabela 1. Fluxograma de Seleção da Coorte Analítica

|Etapa de seleção                                                             | Registros remanescentes (n)| Excluídos na etapa (n)|
|:----------------------------------------------------------------------------|---------------------------:|----------------------:|
|Total de registros no SIH-RD MT (competências 2023-2025)                     |                     740.559|                      0|
|AIH tipo 1 (Normal; excluídas AIH tipo 5 de longa permanência)               |                     735.055|                  5.504|
|Diagnóstico principal de AVC agudo (CID-10 I60-I64)                          |                      10.539|                724.516|
|Data de internação (DT_INTER) entre 01/01/2023 e 31/12/2025                  |                      10.248|                    291|
|Adultos (>= 18 anos, decodificando COD_IDADE 4 e 5) — Coorte analítica final |                      10.170|                     78|

---

## 2. Perfil da Coorte e Distribuição por Código CID-10

A coorte final incluiu **10.170 internações** por AVC agudo em adultos em **96 hospitais** de Mato Grosso (2023–2025), com **1.290 óbitos hospitalares** (**letalidade global de 12,68%**; IC 95%: 12,05%–13,35%). A idade mediana foi de **66 anos** (IIQ: 54–76; média: 64,4 ± 15,4 anos; intervalo: 18–106 anos), com predomínio do sexo masculino (**57,9%**) e mediana de permanência hospitalar de **5 dias** (IIQ: 2–10).

### Tabela 2. Distribuição e Letalidade por Código CID-10 (3 caracteres)

|Código CID-10 (Diagnóstico Principal)                    | Internações (n)| % da coorte| Uso de UTI (%)| Óbitos (n)| Letalidade (%)|          IC 95%|
|:--------------------------------------------------------|---------------:|-----------:|--------------:|----------:|--------------:|---------------:|
|I60 - Hemorragia subaracnóidea                           |             594|        5,8%|          42,4%|         83|         13,97%| 11,42% - 16,99%|
|I61 - Hemorragia intracerebral                           |             865|        8,5%|          45,1%|        190|         21,97%| 19,33% - 24,84%|
|I62 - Outras hemorragias intracranianas não-traumáticas  |             215|        2,1%|          43,7%|         38|         17,67%| 13,16% - 23,33%|
|I63 - Infarto cerebral (isquêmico)                       |             728|        7,2%|          24,3%|         72|          9,89%|  7,93% - 12,27%|
|I64 - AVC não especificado como hemorrágico ou isquêmico |           7.768|       76,4%|          20,5%|        907|         11,68%| 10,98% - 12,41%|

---

## 3. Taxa de Letalidade Hospitalar Global e Estratificada

### Tabela 3. Letalidade Hospitalar por Subtipo de AVC, Faixa Etária, Sexo, Uso de UTI e Estrutura Hospitalar

|Variável                                      |Categoria                   | Internações (n)| % da coorte| Óbitos (n)| Letalidade (%)| IC 95% (Wilson)|
|:---------------------------------------------|:---------------------------|---------------:|-----------:|----------:|--------------:|---------------:|
|Global                                        |Total da coorte (2023-2025) |          10.170|      100,0%|      1.290|         12,68%| 12,05% - 13,35%|
|Subtipo de AVC                                |Isquêmico (I63)             |             728|        7,2%|         72|          9,89%|  7,93% - 12,27%|
|Subtipo de AVC                                |Hemorrágico (I60-I62)       |           1.674|       16,5%|        311|         18,58%| 16,79% - 20,51%|
|Subtipo de AVC                                |Não especificado (I64)      |           7.768|       76,4%|        907|         11,68%| 10,98% - 12,41%|
|Faixa etária                                  |18-59 anos                  |           3.554|       34,9%|        364|         10,24%|  9,29% - 11,28%|
|Faixa etária                                  |60-74 anos                  |           3.787|       37,2%|        447|         11,80%| 10,81% - 12,87%|
|Faixa etária                                  |>= 75 anos                  |           2.829|       27,8%|        479|         16,93%| 15,59% - 18,36%|
|Sexo                                          |Feminino                    |           4.286|       42,1%|        562|         13,11%| 12,13% - 14,16%|
|Sexo                                          |Masculino                   |           5.884|       57,9%|        728|         12,37%| 11,56% - 13,24%|
|Uso de UTI                                    |Não                         |           7.661|       75,3%|        598|          7,81%|   7,23% - 8,43%|
|Uso de UTI                                    |Sim                         |           2.509|       24,7%|        692|         27,58%| 25,87% - 29,36%|
|Caráter da internação                         |Eletivo                     |             930|        9,1%|        151|         16,24%| 14,01% - 18,74%|
|Caráter da internação                         |Urgência                    |           9.240|       90,9%|      1.139|         12,33%| 11,67% - 13,01%|
|Natureza jurídica (CNES-ST)                   |Pública                     |           8.859|       87,1%|      1.155|         13,04%| 12,35% - 13,75%|
|Natureza jurídica (CNES-ST)                   |Sem fins lucrativos         |           1.013|       10,0%|        109|         10,76%|  9,00% - 12,82%|
|Natureza jurídica (CNES-ST)                   |Privada com fins lucrativos |             298|        2,9%|         26|          8,72%|  6,02% - 12,48%|
|Disponibilidade de UTI adulto SUS no hospital |Não                         |           4.230|       41,6%|        303|          7,16%|   6,42% - 7,98%|
|Disponibilidade de UTI adulto SUS no hospital |Sim                         |           5.940|       58,4%|        987|         16,62%| 15,69% - 17,58%|
|Ano de internação                             |2023                        |           2.969|       29,2%|        383|         12,90%| 11,74% - 14,15%|
|Ano de internação                             |2024                        |           3.807|       37,4%|        502|         13,19%| 12,15% - 14,30%|
|Ano de internação                             |2025                        |           3.394|       33,4%|        405|         11,93%| 10,89% - 13,07%|

---

## 4. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)

Ajustou-se modelo multivariável de **regressão de Poisson com função de ligação logarítmica e variância robusta** (estimador sanduíche `HC1`) para estimar as Razões de Prevalência (RP) ajustadas e intervalos de confiança de 95% (IC 95%). Como a natureza jurídica e a disponibilidade de UTI adulto são atributos do estabelecimento, reportam-se também os IC 95% e p-valores com **variância robusta agrupada por hospital (`CNES`, 96 clusters)**.

### Tabela 4. Razões de Prevalência (RP) Brutas e Ajustadas para Óbito Hospitalar por AVC Agudo (n = 10.170)

|Variável (Referência)                          |Categoria                   | RP bruta (IC 95%)| RP ajustada (IC 95% HC1)| p-valor (HC1)| IC 95% (Cluster CNES)| p-valor (Cluster CNES)|
|:----------------------------------------------|:---------------------------|-----------------:|------------------------:|-------------:|---------------------:|----------------------:|
|Subtipo de AVC (ref: Isquêmico I63)            |Hemorrágico (I60-I62)       |  1,88 (1,48-2,39)|         1,61 (1,27-2,03)|       < 0,001|             1,29-2,01|                < 0,001|
|Subtipo de AVC (ref: Isquêmico I63)            |Não especificado (I64)      |  1,18 (0,94-1,48)|         1,24 (0,99-1,54)|         0,058|             1,03-1,49|                  0,023|
|Faixa etária (ref: 18-59 anos)                 |60-74 anos                  |  1,15 (1,01-1,31)|         1,28 (1,13-1,45)|       < 0,001|             1,09-1,50|                  0,003|
|Faixa etária (ref: 18-59 anos)                 |>= 75 anos                  |  1,65 (1,46-1,88)|         2,00 (1,76-2,26)|       < 0,001|             1,67-2,39|                < 0,001|
|Sexo (ref: Feminino)                           |Masculino                   |  0,94 (0,85-1,05)|         0,96 (0,87-1,06)|         0,435|             0,89-1,04|                  0,302|
|Uso de UTI (ref: Não)                          |Sim                         |  3,53 (3,20-3,90)|         3,28 (2,88-3,73)|       < 0,001|             2,55-4,22|                < 0,001|
|Caráter da internação (ref: Eletivo)           |Urgência                    |  0,76 (0,65-0,89)|         1,04 (0,89-1,22)|         0,589|             0,84-1,30|                  0,706|
|Natureza jurídica (ref: Pública)               |Sem fins lucrativos         |  0,83 (0,69-0,99)|         0,85 (0,71-1,01)|         0,068|             0,67-1,07|                  0,162|
|Natureza jurídica (ref: Pública)               |Privada com fins lucrativos |  0,67 (0,46-0,97)|         0,66 (0,45-0,96)|         0,030|             0,36-1,19|                  0,170|
|Disp. de UTI adulto SUS no hospital (ref: Não) |Sim                         |  2,32 (2,05-2,62)|         1,18 (1,02-1,38)|         0,030|             0,89-1,57|                  0,237|

---

## 5. Análises de Sensibilidade

Para avaliar a robustez das estimativas frente às principais decisões metodológicas, comparou-se o modelo principal com duas especificações alternativas: (A) substituição da disponibilidade operacional de UTI adulto pela proxy direta do CNES-ST (`QTLEITP3 > 0`, existência de leitos complementares); e (B) exclusão de `I62` (restringindo o AVC hemorrágico a `I60–I61`, n = 9.955).

### Tabela 5. Comparação das RP Ajustadas (IC 95% HC1) entre o Modelo Principal e as Análises de Sensibilidade

|Fator no modelo                                        | Modelo principal (UTI adulto SIH, I60-I64)| Sensibilidade A (QTLEITP3 > 0 CNES-ST)| Sensibilidade B (Excluindo I62; n = 9.955)|
|:------------------------------------------------------|------------------------------------------:|--------------------------------------:|------------------------------------------:|
|Subtipo: Hemorrágico vs Isquêmico                      |                           1,61 (1,27-2,03)|                       1,61 (1,27-2,03)|                           1,62 (1,28-2,06)|
|Subtipo: Não especificado vs Isquêmico                 |                           1,24 (0,99-1,54)|                       1,24 (0,99-1,54)|                           1,24 (1,00-1,54)|
|Idade: 60-74 vs 18-59 anos                             |                           1,28 (1,13-1,45)|                       1,28 (1,13-1,46)|                           1,28 (1,13-1,46)|
|Idade: >= 75 vs 18-59 anos                             |                           2,00 (1,76-2,26)|                       2,00 (1,76-2,26)|                           2,00 (1,76-2,27)|
|Sexo: Masculino vs Feminino                            |                           0,96 (0,87-1,06)|                       0,96 (0,87-1,06)|                           0,97 (0,88-1,08)|
|Uso de UTI: Sim vs Não                                 |                           3,28 (2,88-3,73)|                       3,43 (3,08-3,81)|                           3,36 (2,95-3,83)|
|Caráter: Urgência vs Eletivo                           |                           1,04 (0,89-1,22)|                       1,04 (0,89-1,21)|                           1,03 (0,88-1,20)|
|Natureza jurídica: Sem fins lucrativos vs Pública      |                           0,85 (0,71-1,01)|                       0,82 (0,69-0,98)|                           0,87 (0,73-1,04)|
|Natureza jurídica: Privada lucrativa vs Pública        |                           0,66 (0,45-0,96)|                       0,66 (0,45-0,97)|                           0,68 (0,47-0,99)|
|Disp. UTI adulto / Leito comp. no hospital: Sim vs Não |                           1,18 (1,02-1,38)|                       1,69 (1,24-2,30)|                           1,18 (1,01-1,38)|

---

## 6. Resumo Interpretativo dos Achados

1. **Carga e letalidade global:** Entre 2023 e 2025, ocorreram **10.170 internações** de adultos por AVC agudo no SUS em Mato Grosso, com letalidade hospitalar global de **12,68%** (IC 95%: 12,05%–13,35%), mantendo-se relativamente estável entre 2023 (`12,90%`), 2024 (`13,19%`) e 2025 (`11,93%`). Nota-se redução no volume de internações registradas no último mês de 2025 (`165` internações em dez/2025 vs mediana mensal de `303` entre jan–nov/2025), padrão compatível com defasagem habitual de faturamento de AIHs de final de ano.
2. **Predomínio de AVC não especificado (`I64`):** Mais de três quartos das internações (**76,4%**) foram codificadas como `I64`, proporção ainda maior em hospitais sem UTI adulto (**83,1%**) do que em hospitais com UTI adulto (**71,6%**). Esse padrão evidencia importante lacuna de acesso à neuroimagem (tomografia computadorizada) e/ou subespecificação diagnóstica no preenchimento das AIHs, limitando a vigilância clínica diferenciada entre AVC isquêmico e hemorrágico.
3. **Subtipo de AVC:** O AVC hemorrágico apresentou letalidade substancialmente superior (**18,58%**, com pico de **21,97%** na hemorragia intracerebral `I61`) frente ao AVC isquêmico (**9,89%**), permanecendo fortemente associado ao óbito após ajuste multivariável (RP = 1,61; IC 95%: 1,27–2,03; p < 0,001). O AVC não especificado (`I64`, letalidade de **11,68%**) apresentou risco intermediário (RP = 1,24; IC 95%: 0,99–1,54; p = 0,058 no estimador HC1; p = 0,023 no estimador agrupado por CNES), coerente com a mistura de casos isquêmicos e hemorrágicos não diferenciados. A exclusão de `I62` produziu estimativas praticamente idênticas.
4. **Gradiente etário e sexo:** Observou-se claro gradiente dose-resposta com a idade: comparados a adultos de 18–59 anos (letalidade de **10,24%**), pacientes de 60–74 anos (letalidade de **11,80%**) tiveram risco ajustado **28% maior** (RP = 1,28; IC 95%: 1,13–1,45; p < 0,001) e idosos >= 75 anos apresentaram o **dobro do risco ajustado de óbito** (RP = 2,00; IC 95%: 1,76–2,26; p < 0,001; letalidade bruta de **16,93%**). Não houve diferença estatisticamente significativa entre os sexos (RP = 0,96; IC 95%: 0,87–1,06; p = 0,435).
5. **Uso de UTI (viés de indicação / gravidade clínica):** O uso de UTI foi o preditor mais fortemente associado ao óbito hospitalar (letalidade de **27,58%** vs **7,81%** sem UTI; RP = 3,28; IC 95%: 2,88–3,73; p < 0,001). Em dados administrativos sem escores clínicos de gravidade (como NIHSS ou Escala de Coma de Glasgow), essa associação reflete **confundimento por indicação**, uma vez que pacientes mais graves são priorizados para leitos de terapia intensiva, não devendo ser interpretada como efeito causal deletério da UTI.
6. **Caráter da internação:** Embora a letalidade bruta tenha sido maior em internações registradas como eletivas (**16,24%**) do que em urgência (**12,33%**), a associação desapareceu completamente após o ajuste multivariável (RP = 1,04; IC 95%: 0,89–1,22; p = 0,589). Esse achado explica-se pelo perfil de regulação assistencial no SIH-SUS: internações faturadas como "eletivas" apresentaram proporção muito superior de uso de UTI (**45,9%** vs **22,5%** na urgência), indicando transferências reguladas de casos graves para centros de maior complexidade.
7. **Estrutura hospitalar (natureza jurídica e disponibilidade de UTI adulto):** Hospitais públicos concentraram **87,1%** das internações e apresentaram maior letalidade bruta (**13,04%**). No modelo com variância robusta HC1, hospitais privados com fins lucrativos exibiram menor risco ajustado de óbito (RP = 0,66; IC 95%: 0,45–0,96; p = 0,030), e hospitais com UTI adulto ativa apresentaram risco ajustado moderadamente maior (RP = 1,18; IC 95%: 1,02–1,38; p = 0,030; padrão análogo com `QTLEITP3 > 0`, RP = 1,69). Contudo, **ambas as associações em nível hospitalar perderam significância estatística ao incorporar o agrupamento por estabelecimento (`CNES`)** (p = 0,170 para privada lucrativa; p = 0,237 para disponibilidade de UTI), refletindo a concentração de casos em poucos hospitais de referência e o **viés de referência/gravidade** (*case-mix*), pelo qual centros com UTI recebem os pacientes mais críticos da rede estadual.

### Principais Limitações do Estudo

- Ausência de variáveis clínicas de gravidade neurológica (NIHSS, nível de consciência), tempo sintoma-porta, uso de trombólise/trombectomia e comorbidades estruturadas no SIH-RD.
- Impossibilidade de rastrear transferências inter-hospitalares ou reinternações do mesmo indivíduo (unidade de análise = episódio de internação/AIH).
- Indisponibilidade da tabela **CNES-LT** (Leitos) nos arquivos locais, exigindo operacionalização da disponibilidade de UTI adulto via faturamento SIH-RD de todas as causas e avaliação de sensibilidade via `QTLEITP3` (leitos complementares agregados do CNES-ST).
- Possível subestimação de internações admitidas no final de 2025 ainda não faturadas até a competência dezembro/2025.

