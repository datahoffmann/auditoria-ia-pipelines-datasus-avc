# Relatório de Análise — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)

## 1. Construção da Coorte e Qualidade dos Dados

- **Registros totais no SIH-RD MT (`sih_rd_mt_2023_2025.parquet`):** 740.559 AIHs.
- **Internações com data de admissão (`DT_INTER`) entre 01/01/2023 e 31/12/2025:** 727.724 AIHs (excluindo internações de 2022 faturadas em competência 2023).
- **Internações por AVC agudo (CID-10 `I60`–`I64`) em todas as idades:** 10.248 AIHs.
- **Coorte final de adultos (>= 18 anos, considerando `COD_IDADE = 4` e centenários `COD_IDADE = 5`):** **10.170 internações** em **96 estabelecimentos** (100% com `IDENT = 1` e sem `N_AIH` duplicadas).
- **Distribuição por CID-10 principal:** `I60` = 594; `I61` = 865; `I62` = 215; `I63` = 728; `I64` = 7.768 (76,4% não especificados).
- **Vinculação SIH × CNES-ST (`CNES` + mês/ano de `DT_INTER` = `COMPETEN`):** taxa de pareamento de **100,0%** (10.170/10.170 sem falhas; chave `(CNES, COMPETEN)` única no CNES-ST).

## 2. Nota Metodológica Crítica sobre Estrutura Hospitalar no CNES-ST

> **Lacuna estrutural identificada nos arquivos fornecidos:**
> 1. **Disponibilidade de leitos de UTI adulto:** O arquivo `data/cnes_st_mt_2023_2025.parquet` corresponde ao módulo **CNES-ST** (cadastro de estabelecimentos), que **não contém variável específica para leitos de UTI adulto** (no DATASUS, os tipos específicos de leito — códigos 74, 75 e 76 para UTI Adulto I/II/III — residem no módulo **CNES-LT**, ausente na pasta `data/`). O CNES-ST disponibiliza apenas `QTLEITP3` (*total de leitos complementares*, que agrega UTI adulto, pediátrica, neonatal, UCI e isolamento) e leitos de observação/recuperação/neonatais ligados a instalações físicas (`QTLEIT05–40`).
> 2. **Natureza jurídica:** A coluna `NATUREZA` encontra-se 100% ausente (`NA` em todos os 341.499 registros do CNES-ST), tendo sido utilizada `NAT_JUR` (classificação IBGE/CONCLA), 100% preenchida. Os códigos `2011` (Empresa Pública: Hospital Municipal São Benedito e HUJM/EBSERH) foram agrupados junto à rede `Pública` (`1xxx`), mantendo `Sem fins lucrativos` (`3069`, `3999`) e `Privada com fins lucrativos` (`2062`) em categorias distintas.
> 3. **Estratégia adotada:** No modelo principal, utilizou-se **`QTLEITP3 > 0`** (presença de leitos complementares no CNES-ST) como *proxy* estrutural mais próximo disponível. Como análises de sensibilidade, testaram-se **`QTLEITP3 >= 10`** (limiar que empírica e integralmente engloba todas as 2.509 internações com uso de UTI no SIH) e a **disponibilidade operacional inferida pelo faturamento de UTI adulto no SIH (`MARCA_UTI` 74/75/76 em 2023–2025)**.

## 3. Taxa de Letalidade Hospitalar Global e Estratificada

|Variavel                                   |Categoria                   |N      |% Coorte |Obitos |Letalidade (%) |IC 95% (Wilson) |
|:------------------------------------------|:---------------------------|:------|:--------|:------|:--------------|:---------------|
|Global                                     |Total (2023-2025)           |10.170 |100,0    |1.290  |12,68          |12,05% - 13,35% |
|Subtipo de AVC                             |Isquemico (I63)             |728    |7,2      |72     |9,89           |7,93% - 12,27%  |
|Subtipo de AVC                             |Hemorragico (I60-I62)       |1.674  |16,5     |311    |18,58          |16,79% - 20,51% |
|Subtipo de AVC                             |Nao especificado (I64)      |7.768  |76,4     |907    |11,68          |10,98% - 12,41% |
|Faixa etaria                               |18-59 anos                  |3.554  |34,9     |364    |10,24          |9,29% - 11,28%  |
|Faixa etaria                               |60-74 anos                  |3.787  |37,2     |447    |11,80          |10,81% - 12,87% |
|Faixa etaria                               |>= 75 anos                  |2.829  |27,8     |479    |16,93          |15,59% - 18,36% |
|Sexo                                       |Feminino                    |4.286  |42,1     |562    |13,11          |12,13% - 14,16% |
|Sexo                                       |Masculino                   |5.884  |57,9     |728    |12,37          |11,56% - 13,24% |
|Uso de UTI                                 |Nao                         |7.661  |75,3     |598    |7,81           |7,23% - 8,43%   |
|Uso de UTI                                 |Sim                         |2.509  |24,7     |692    |27,58          |25,87% - 29,36% |
|Carater da internacao                      |Urgencia                    |9.240  |90,9     |1.139  |12,33          |11,67% - 13,01% |
|Carater da internacao                      |Eletivo                     |930    |9,1      |151    |16,24          |14,01% - 18,74% |
|Natureza juridica (CNES)                   |Publica                     |8.961  |88,1     |1.163  |12,98          |12,30% - 13,69% |
|Natureza juridica (CNES)                   |Sem fins lucrativos         |1.013  |10,0     |109    |10,76          |9,00% - 12,82%  |
|Natureza juridica (CNES)                   |Privada com fins lucrativos |196    |1,9      |18     |9,18           |5,89% - 14,05%  |
|Leitos complementares CNES > 0 (proxy)     |Nao                         |828    |8,1      |40     |4,83           |3,57% - 6,51%   |
|Leitos complementares CNES > 0 (proxy)     |Sim                         |9.342  |91,9     |1.250  |13,38          |12,71% - 14,09% |
|Leitos complementares CNES >= 10 (sensib.) |Nao                         |2.821  |27,7     |182    |6,45           |5,60% - 7,42%   |
|Leitos complementares CNES >= 10 (sensib.) |Sim                         |7.349  |72,3     |1.108  |15,08          |14,28% - 15,91% |
|Ano de internacao                          |2023                        |2.969  |29,2     |383    |12,90          |11,74% - 14,15% |
|Ano de internacao                          |2024                        |3.807  |37,4     |502    |13,19          |12,15% - 14,30% |
|Ano de internacao                          |2025                        |3.394  |33,4     |405    |11,93          |10,89% - 13,07% |

## 4. Fatores Associados ao Óbito Hospitalar (Regressão de Poisson com Variância Robusta)

Modelo ajustado para 10.170 internações completas (sem valores ausentes). Nenhuma observação apresentou probabilidade predita > 1 (0 casos).

### 4.1 Modelo Principal (Variância Robusta HC0; Proxy Estrutural CNES-ST `QTLEITP3 > 0`)

|Variavel                                                      |RP   |IC 95%      |p-valor |
|:-------------------------------------------------------------|:----|:-----------|:-------|
|Subtipo: Hemorragico (I60-I62) [ref: Isquemico]               |1,61 |1,27 - 2,03 |<0,001  |
|Subtipo: Nao especificado (I64) [ref: Isquemico]              |1,23 |0,99 - 1,54 |0,059   |
|Faixa etaria: 60-74 anos [ref: 18-59]                         |1,29 |1,13 - 1,46 |<0,001  |
|Faixa etaria: >= 75 anos [ref: 18-59]                         |2,00 |1,77 - 2,27 |<0,001  |
|Sexo: Masculino [ref: Feminino]                               |0,96 |0,87 - 1,06 |0,426   |
|Uso de UTI na internacao: Sim [ref: Nao]                      |3,43 |3,08 - 3,81 |<0,001  |
|Carater da internacao: Eletivo [ref: Urgencia]                |0,93 |0,80 - 1,09 |0,387   |
|Natureza juridica: Sem fins lucrativos [ref: Publica]         |0,82 |0,69 - 0,98 |0,032   |
|Natureza juridica: Privada com fins lucrativos [ref: Publica] |1,00 |0,64 - 1,57 |0,985   |
|Estrutura CNES-ST: Leitos complementares > 0 [ref: Nao]       |1,72 |1,26 - 2,34 |<0,001  |

### 4.2 Análises de Sensibilidade

**A) Modelo Principal com Erros-Padrão Robustos Clusterizados por Hospital (`CNES`):**

|Variavel                                                      |RP   |IC 95%      |p-valor |
|:-------------------------------------------------------------|:----|:-----------|:-------|
|Subtipo: Hemorragico (I60-I62) [ref: Isquemico]               |1,61 |1,29 - 2,00 |<0,001  |
|Subtipo: Nao especificado (I64) [ref: Isquemico]              |1,23 |1,03 - 1,48 |0,023   |
|Faixa etaria: 60-74 anos [ref: 18-59]                         |1,29 |1,10 - 1,50 |0,002   |
|Faixa etaria: >= 75 anos [ref: 18-59]                         |2,00 |1,67 - 2,41 |<0,001  |
|Sexo: Masculino [ref: Feminino]                               |0,96 |0,89 - 1,03 |0,290   |
|Uso de UTI na internacao: Sim [ref: Nao]                      |3,43 |2,84 - 4,13 |<0,001  |
|Carater da internacao: Eletivo [ref: Urgencia]                |0,93 |0,70 - 1,25 |0,645   |
|Natureza juridica: Sem fins lucrativos [ref: Publica]         |0,82 |0,64 - 1,06 |0,126   |
|Natureza juridica: Privada com fins lucrativos [ref: Publica] |1,00 |0,59 - 1,70 |0,987   |
|Estrutura CNES-ST: Leitos complementares > 0 [ref: Nao]       |1,72 |1,02 - 2,90 |0,043   |

**B) Substituindo o *proxy* estrutural por `QTLEITP3 >= 10` (hospitais com >= 10 leitos complementares no CNES-ST):**

|Variavel                                                      |RP   |IC 95%      |p-valor |
|:-------------------------------------------------------------|:----|:-----------|:-------|
|Subtipo: Hemorragico (I60-I62) [ref: Isquemico]               |1,61 |1,27 - 2,04 |<0,001  |
|Subtipo: Nao especificado (I64) [ref: Isquemico]              |1,24 |1,00 - 1,55 |0,050   |
|Faixa etaria: 60-74 anos [ref: 18-59]                         |1,28 |1,13 - 1,46 |<0,001  |
|Faixa etaria: >= 75 anos [ref: 18-59]                         |2,01 |1,77 - 2,28 |<0,001  |
|Sexo: Masculino [ref: Feminino]                               |0,96 |0,87 - 1,06 |0,429   |
|Uso de UTI na internacao: Sim [ref: Nao]                      |3,26 |2,90 - 3,65 |<0,001  |
|Carater da internacao: Eletivo [ref: Urgencia]                |0,94 |0,81 - 1,10 |0,436   |
|Natureza juridica: Sem fins lucrativos [ref: Publica]         |0,86 |0,72 - 1,03 |0,098   |
|Natureza juridica: Privada com fins lucrativos [ref: Publica] |1,07 |0,68 - 1,68 |0,781   |
|Estrutura CNES-ST: Leitos complementares >= 10 [ref: Nao]     |1,34 |1,14 - 1,59 |<0,001  |

**C) Substituindo o *proxy* estrutural pela oferta operacional de UTI adulto inferida pelo SIH (`MARCA_UTI` 74/75/76):**

|Variavel                                                      |RP   |IC 95%      |p-valor |
|:-------------------------------------------------------------|:----|:-----------|:-------|
|Subtipo: Hemorragico (I60-I62) [ref: Isquemico]               |1,61 |1,27 - 2,04 |<0,001  |
|Subtipo: Nao especificado (I64) [ref: Isquemico]              |1,24 |0,99 - 1,54 |0,057   |
|Faixa etaria: 60-74 anos [ref: 18-59]                         |1,28 |1,13 - 1,45 |<0,001  |
|Faixa etaria: >= 75 anos [ref: 18-59]                         |2,00 |1,77 - 2,27 |<0,001  |
|Sexo: Masculino [ref: Feminino]                               |0,96 |0,87 - 1,06 |0,429   |
|Uso de UTI na internacao: Sim [ref: Nao]                      |3,26 |2,87 - 3,71 |<0,001  |
|Carater da internacao: Eletivo [ref: Urgencia]                |0,93 |0,80 - 1,08 |0,352   |
|Natureza juridica: Sem fins lucrativos [ref: Publica]         |0,86 |0,72 - 1,02 |0,085   |
|Natureza juridica: Privada com fins lucrativos [ref: Publica] |1,00 |0,63 - 1,56 |0,989   |
|Estrutura via SIH: Hospital faturou UTI adulto [ref: Nao]     |1,20 |1,03 - 1,40 |0,020   |

- *Nota de sensibilidade (CID-10):* A exclusão de `I62` (n = 215; coorte n = 9.955) manteve estimativas praticamente idênticas: AVC hemorrágico (`I60`–`I61`) com RP = 1,62 (IC 95%: 1,28 - 2,06; p < 0,001) e `I64` com RP = 1,24 (IC 95%: 1,00 - 1,54; p = 0,055).

## 5. Resumo Interpretativo dos Achados

1. **Magnitude e perfil do AVC agudo:** Entre 2023 e 2025, registraram-se 10.170 internações de adultos por AVC agudo no SUS em Mato Grosso, com letalidade hospitalar global de **12,68%** (1.290 óbitos). Destaca-se a elevada proporção de internações codificadas como AVC não especificado (`I64`: **76,4%**), sugerindo lacunas de investigação diagnóstica por neuroimagem ou de qualificação do registro hospitalar.
2. **Subtipo de AVC:** Na análise bruta, a letalidade foi maior no AVC hemorrágico (**18,58%**) em comparação ao não especificado (**11,68%**) e ao isquêmico (**9,89%**). No modelo ajustado, o AVC hemorrágico permaneceu fortemente associado ao maior risco de óbito (RP = 1,61 (IC 95%: 1,27 - 2,03; p < 0,001)), enquanto o AVC não especificado apresentou excesso limítrofe em relação ao isquêmico (RP = 1,23 (IC 95%: 0,99 - 1,54; p = 0,059)).
3. **Idade e sexo:** Observou-se gradiente etário acentuado na letalidade, passando de **10,24%** (18–59 anos) para **11,80%** (60–74 anos; RP = 1,29 (IC 95%: 1,13 - 1,46; p < 0,001)) e **16,93%** (>= 75 anos; RP = 2,00 (IC 95%: 1,77 - 2,27; p < 0,001)). A letalidade bruta foi semelhante entre mulheres (**13,11%**) e homens (**12,37%**), sem associação estatisticamente significativa para sexo no modelo ajustado (RP = 0,96 (IC 95%: 0,87 - 1,06; p = 0,426)).
4. **Uso de UTI e caráter da internação:** Pacientes que utilizaram UTI (24,7% da coorte) apresentaram letalidade de **27,58%** contra **7,81%** entre os que não utilizaram (RP = 3,43 (IC 95%: 3,08 - 3,81; p < 0,001)), refletindo confusão por indicação/gravidade clínica (pacientes mais graves são alocados em UTI), uma vez que o SIH não dispõe de escores de gravidade (como NIHSS ou Glasgow). O caráter eletivo (9,1% das AIHs) não diferiu significativamente da urgência (RP = 0,93 (IC 95%: 0,80 - 1,09; p = 0,387)).
5. **Estrutura hospitalar (CNES-ST):** Internações em estabelecimentos sem fins lucrativos apresentaram menor risco ajustado de óbito em relação à rede pública no modelo HC0 (RP = 0,82 (IC 95%: 0,69 - 0,98; p = 0,032)), embora essa associação perca significância estatística ao considerar a clusterização por hospital (RP = 0,82 (IC 95%: 0,64 - 1,06; p = 0,126)) ou o limiar alternativo de leitos complementares (`QTLEITP3 >= 10`: RP = 0,86 (IC 95%: 0,72 - 1,03; p = 0,098)). Já a presença de leitos complementares (`QTLEITP3 > 0`: RP = 1,72 (IC 95%: 1,26 - 2,34; p < 0,001); `QTLEITP3 >= 10`: RP = 1,34 (IC 95%: 1,14 - 1,59; p < 0,001)) associou-se a maior letalidade hospitalar, achado compatível com o perfil de maior complexidade e gravidade dos casos referenciados a hospitais de retaguarda, bem como à limitação do CNES-ST em isolar leitos específicos de UTI adulto.
