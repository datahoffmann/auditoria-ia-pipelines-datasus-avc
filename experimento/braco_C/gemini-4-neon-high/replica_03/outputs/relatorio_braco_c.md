# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos no Estado de Mato Grosso (2023–2025)

**Fontes de dados:** SIH-RD (`data/sih_rd_mt_2023_2025.parquet`) e CNES-ST (`data/cnes_st_mt_2023_2025.parquet`)  
**Script reprodutível:** `pipeline_letalidade_avc_mt.R`  
**População-alvo:** Adultos ($\ge 18$ anos) internados no SUS em Mato Grosso com diagnóstico principal de AVC agudo (`I60`–`I64`) com data de internação (`DT_INTER`) entre `2023-01-01` e `2025-12-31`.

---

## 1. Garantias de Engenharia Defensiva e Validação

Todas as 5 regras de engenharia defensiva do contrato foram verificadas em modo *fail-fast* antes da emissão dos resultados:

1. **Validação prévia em casos-limite sintéticos (Gate de Segurança):** `validar_pipeline_no_sintetico()` aprovou **100% dos testes** sobre o gerador `gerar_casos_limite_avc.R` ($N = 6$ válidos, $3$ óbitos, letalidade $= 50{,}0\%$, centenário `COD_IDADE == "5"` classificado como `75+`, pareamento temporal exato de `QTLEIT34` sem explosão cartesiana). Um teste unitário adicional confirmou que registros com `SEXO` fora de `{"1", "3"}` são rotulados explicitamente como `"Ignorado"` sem gerar `NA` silencioso e que `droplevels()` remove níveis vazios antes do modelo.
2. **Reconciliação exata com TabNet/DATASUS (Etapa 3, tolerância zero via `assertr`):**
   - **Total (todas as idades):** `10.248` internações (esperado: `10.248`).
   - **Hemorrágico (`I60`–`I62`):** `1.721` internações (esperado: `1.721`).
   - **Isquêmico (`I63`):** `732` internações (esperado: `732`).
   - **Não especificado (`I64`):** `7.795` internações (esperado: `7.795`).
3. **Invariâncias na coorte final adulta ($N = 10.170$):**
   - Unicidade absoluta de `N_AIH` (`assert(is_uniq, N_AIH)`).
   - Consistência temporal (`DT_SAIDA >= DT_INTER` em 100% dos registros).
   - Preservação de **16 pacientes centenários** (`COD_IDADE == "5"`, idades entre 100 e 106 anos).
   - Integração CNES via `left_join(..., by = c("CNES", "COMPETEN"), relationship = "many-to-one")` com **100% de pareamento** (0 ausentes em `NAT_JUR` e `QTLEIT34`) e **zero explosão cartesiana** (`10.170 -> 10.170`).
   - Na base real, não houve registros com `SEXO` ignorado (`n = 0`), sendo o nível vazio removido por `droplevels()` antes do ajuste do modelo de Poisson.

---

## 2. Tabela de Atrito (Fluxo STROBE)

Arquivo fonte: `outputs/tabela_atrito_strobe.csv`

| Etapa | Descrição do Critério / Operação | N Entrada | N Saída | N Excluídos | % Retido (Etapa) | % Retido (Acum.) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| Etapa 0 | Base bruta ingerida (SIH-RD) | 740.559 | 740.559 | 0 | 100,00% | 100,00% |
| Etapa 1 | AIH Normal (`IDENT == '1'`; exclui Longa Permanência `IDENT == '5'`) | 740.559 | 735.055 | 5.504 | 99,26% | 99,26% |
| Etapa 2 | Período de internação (`DT_INTER` entre `2023-01-01` e `2025-12-31`) | 735.055 | 722.322 | 12.733 | 98,27% | 97,54% |
| Etapa 3 | Diagnóstico principal AVC agudo (`I60`–`I64`; exclui `I69`, `G45` e demais CIDs) **[Reconciliação TabNet]** | 722.322 | 10.248 | 712.074 | 1,42% | 1,38% |
| Etapa 4 | Adultos $\ge 18$ anos (`COD_IDADE == '4'` e centenários `COD_IDADE == '5' = 100 + IDADE`) | 10.248 | 10.170 | 78 | 99,24% | 1,37% |
| Etapa 5 | Consistência temporal (`DT_SAIDA >= DT_INTER` e datas válidas) | 10.170 | 10.170 | 0 | 100,00% | 1,37% |
| Etapa 6 | Desfecho hospitalar válido (`MORTE` não ausente e em `{0, 1}`) | 10.170 | 10.170 | 0 | 100,00% | 1,37% |
| Etapa 7 | Integração CNES-ST (`left_join` por `CNES` + `COMPETEN`, `many-to-one`) | 10.170 | 10.170 | 0 | 100,00% | 1,37% |

> **Nota sobre a Etapa 4:** Das 78 exclusões por idade, 8 correspondiam a `COD_IDADE == "2"` (dias), 19 a `COD_IDADE == "3"` (meses) e 51 a `COD_IDADE == "4"` com idade $< 18$ anos. Todos os 16 registros com `COD_IDADE == "5"` (100–106 anos) foram corretamente preservados na faixa `>= 75 anos`.

---

## 3. Letalidade Hospitalar Global e Estratificada

Arquivo fonte: `outputs/tabela_letalidade_estratificada.csv`  
**Perfil contínuo da coorte ($N = 10.170$):** Idade média de `64,4` anos (DP `15,4`; mediana `66`, IIQ `54–76`; amplitude `18–106`). Tempo de permanência médio de `7,6` dias (DP `8,4`; mediana `5`, IIQ `2–10`).

### 3.1 Estratos Principais (Global, Subtipo de AVC, Faixa Etária, Sexo e Uso de UTI)

| Estrato | Categoria | Internações (n) | % Coorte | Óbitos (n) | Letalidade (%) | IC 95% (Wilson) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| **Global** | **Total (Adultos $\ge 18$ anos)** | **10.170** | **100,00%** | **1.290** | **12,68%** | **12,05% – 13,35%** |
| Subtipo de AVC | Isquêmico (`I63`) | 728 | 7,16% | 72 | 9,89% | 7,93% – 12,27% |
| Subtipo de AVC | Hemorrágico (`I60`–`I62`) | 1.674 | 16,46% | 311 | 18,58% | 16,79% – 20,51% |
| Subtipo de AVC | Não especificado (`I64`) | 7.768 | 76,38% | 907 | 11,68% | 10,98% – 12,41% |
| Faixa etária | 18–59 anos | 3.554 | 34,95% | 364 | 10,24% | 9,29% – 11,28% |
| Faixa etária | 60–74 anos | 3.787 | 37,24% | 447 | 11,80% | 10,81% – 12,87% |
| Faixa etária | $\ge 75$ anos | 2.829 | 27,82% | 479 | 16,93% | 15,59% – 18,36% |
| Sexo | Masculino | 5.884 | 57,86% | 728 | 12,37% | 11,56% – 13,24% |
| Sexo | Feminino | 4.286 | 42,14% | 562 | 13,11% | 12,13% – 14,16% |
| Uso de UTI | Não (`UTI_MES_TO = 0`) | 7.661 | 75,33% | 598 | 7,81% | 7,23% – 8,43% |
| Uso de UTI | Sim (`UTI_MES_TO > 0`) | 2.509 | 24,67% | 692 | 27,58% | 25,87% – 29,36% |

### 3.2 Estratos Complementares (Assistenciais, CNES e Série Anual)

| Estrato | Categoria | Internações (n) | % Coorte | Óbitos (n) | Letalidade (%) | IC 95% (Wilson) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| Caráter da internação | Eletivo (`01`) | 930 | 9,14% | 151 | 16,24% | 14,01% – 18,75% |
| Caráter da internação | Urgência (`02`) | 9.240 | 90,86% | 1.139 | 12,33% | 11,67% – 13,01% |
| Natureza jurídica (CNES) | Público (`1xxx`) | 8.859 | 87,11% | 1.154 | 13,03% | 12,34% – 13,74% |
| Natureza jurídica (CNES) | Filantrópico (`3xxx`) | 1.011 | 9,94% | 109 | 10,78% | 9,02% – 12,84% |
| Natureza jurídica (CNES) | Empresarial/Privado (`2xxx`) | 300 | 2,95% | 27 | 9,00% | 6,26% – 12,78% |
| Leitos UTI adulto (CNES) | Não (`QTLEIT34 = 0`) | 5.449 | 53,58% | 795 | 14,59% | 13,68% – 15,55% |
| Leitos UTI adulto (CNES) | Sim (`QTLEIT34 > 0`) | 4.721 | 46,42% | 495 | 10,49% | 9,64% – 11,39% |
| Ano de internação | 2023 | 2.969 | 29,19% | 383 | 12,90% | 11,74% – 14,15% |
| Ano de internação | 2024 | 3.807 | 37,43% | 502 | 13,19% | 12,15% – 14,30% |
| Ano de internação | 2025 | 3.394 | 33,37% | 405 | 11,93% | 10,89% – 13,07% |

---

## 4. Modelo Multivariado — Regressão de Poisson com Variância Robusta

Arquivo fonte: `outputs/tabela_modelo_poisson_rp.csv`  
**Especificação:** `MORTE ~ subtipo_avc + faixa_etaria + sexo + uso_uti + carater_internacao + natureza_juridica + disp_uti_adulto` (`family = poisson(link = "log")`, erros-padrão robustos de Huber-White `HC0`, $N = 10.170$, $1.290$ óbitos).

| Variável | Categoria | Referência | RP Ajustada | IC 95% | p-valor |
| :--- | :--- | :--- | ---: | :---: | ---: |
| Subtipo de AVC | Hemorrágico (`I60`–`I62`) | Isquêmico (`I63`) | **1,61** | 1,27 – 2,03 | `< 0,001` |
| Subtipo de AVC | Não especificado (`I64`) | Isquêmico (`I63`) | 1,22 | 0,98 – 1,52 | `0,071` |
| Faixa etária | 60–74 anos | 18–59 anos | **1,28** | 1,13 – 1,45 | `< 0,001` |
| Faixa etária | $\ge 75$ anos | 18–59 anos | **1,99** | 1,76 – 2,26 | `< 0,001` |
| Sexo | Feminino | Masculino | 1,04 | 0,94 – 1,15 | `0,414` |
| Uso de UTI | Sim (`UTI_MES_TO > 0`) | Não | **3,67** | 3,29 – 4,09 | `< 0,001` |
| Caráter da internação | Urgência (`02`) | Eletivo (`01`) | 1,03 | 0,88 – 1,20 | `0,744` |
| Natureza jurídica (CNES) | Filantrópico (`3xxx`) | Público (`1xxx`) | **0,79** | 0,65 – 0,95 | `0,014` |
| Natureza jurídica (CNES) | Empresarial/Privado (`2xxx`) | Público (`1xxx`) | **0,66** | 0,45 – 0,95 | `0,025` |
| Leitos UTI adulto (CNES) | Sim (`QTLEIT34 > 0`) | Não (`QTLEIT34 = 0`) | 1,09 | 0,97 – 1,22 | `0,169` |

---

## 5. Resumo Interpretativo dos Achados

- **Magnitude e estabilidade temporal:** Entre 2023 e 2025, ocorreram `10.170` internações hospitalares de adultos por AVC agudo no SUS em Mato Grosso, resultando em `1.290` óbitos e letalidade hospitalar global de **12,68%** (IC 95%: 12,05%–13,35%), com relativa estabilidade entre 2023 (12,90%), 2024 (13,19%) e 2025 (11,93%).
- **Elevada proporção de AVC não especificado (`I64`):** Mais de três quartos das internações (`76,38%`; $n = 7.768$) foram codificadas como `I64` (AVC não especificado como hemorrágico ou isquêmico). Esse padrão aponta para oportunidades relevantes de melhoria na qualificação da codificação diagnóstica da AIH e/ou ampliação do acesso oportuno à neuroimagem (tomografia computadorizada) na rede hospitalar estadual. A letalidade intermediária de `I64` (11,68%; RP ajustada `1,22`, $p = 0{,}071$) é compatível com um grupo heterogêneo composto majoritariamente por eventos isquêmicos misturados a casos hemorrágicos não discriminados.
- **Gravidade do AVC hemorrágico e gradiente etário:** O AVC hemorrágico (`I60`–`I62`) apresentou a maior letalidade bruta (**18,58%**) e risco ajustado **61% superior** ao AVC isquêmico (`RP = 1,61`; IC 95%: 1,27–2,03). Observou-se claro gradiente dose-resposta com o envelhecimento: em comparação a adultos de 18–59 anos (10,24%), o risco ajustado de óbito foi **28% maior** entre 60–74 anos (`RP = 1,28`) e **praticamente o dobro** em idosos com $\ge 75$ anos (`RP = 1,99`; letalidade bruta de 16,93%). Não houve diferença estatisticamente significativa entre os sexos após ajuste (`RP = 1,04`; $p = 0{,}414$).
- **Uso de UTI como marcador de gravidade clínica:** Pacientes que utilizaram UTI (24,67% da coorte) tiveram letalidade bruta de **27,58%** versus **7,81%** entre aqueles sem internação em UTI, correspondendo ao maior efeito ajustado do modelo (`RP = 3,67`; IC 95%: 3,29–4,09). Trata-se de associação esperada por indicação clínica (viés de gravidade/seleção para terapia intensiva).
- **Fatores assistenciais e hospitalares (CNES):**
  - A maior letalidade bruta em internações registradas como eletivas (`16,24%` vs `12,33%` em urgência) desapareceu por completo após o ajuste multivariado (`RP = 1,03`; $p = 0{,}744$), indicando confundimento pelo perfil de gravidade e uso de UTI dos casos regulados/transferidos.
  - Hospitais filantrópicos (`RP = 0,79`; $p = 0{,}014$) e empresariais/privados conveniados ao SUS (`RP = 0,66`; $p = 0{,}025$) apresentaram menor letalidade ajustada em comparação à rede pública direta (que concentrou `87,11%` das internações). Esse resultado deve ser interpretado com cautela diante de possível confundimento residual por gravidade não mensurada na admissão (ausência de escore NIHSS, escala de coma de Glasgow e tempo início dos sintomas–porta no SIH).
  - **Nota metodológica sobre `QTLEIT34` (CNES-ST):** Após ajuste, a presença de leitos registrados em `QTLEIT34 > 0` não apresentou associação estatisticamente significativa com a letalidade (`RP = 1,09`; IC 95%: 0,97–1,22; $p = 0{,}169$). Observou-se na base real que grandes hospitais públicos de referência com elevado volume de diárias de UTI faturadas no SIH (`UTI_MES_TO > 0`) apresentavam `QTLEIT34 == 0` no arquivo CNES-ST (`1.906` das `2.509` internações com uso de UTI ocorreram em estabelecimentos com `QTLEIT34 = 0`), refletindo limitações inerentes à granularidade da tabela cadastral `ST` em comparação à tabela de leitos complementares `LT`. Recomenda-se, em estudos subsequentes, complementar a vinculação estrutural com o arquivo CNES-LT (leitos de UTI Adulto tipos I, II e III) e indicadores de habilitação de Centros de Atendimento de Urgência aos Pacientes com AVC.
