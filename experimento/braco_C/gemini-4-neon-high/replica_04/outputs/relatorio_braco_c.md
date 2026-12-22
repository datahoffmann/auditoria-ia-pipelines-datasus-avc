# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)

**Bases analisadas:** SIH-RD (`data/sih_rd_mt_2023_2025.parquet`) e CNES-ST (`data/cnes_st_mt_2023_2025.parquet`)  
**Pipeline auditável:** `pipeline_avc_mt_2023_2025.R`  
**Período de estudo:** Internações com `DT_INTER` entre `2023-01-01` e `2025-12-31`  
**População-alvo:** Adultos ($\ge 18$ anos, incluindo centenários com `COD_IDADE == "5"`) internados por AVC agudo (CID-10 `I60`–`I64`) em AIH Normal (`IDENT == "1"`).

---

## 1. Auditoria de Engenharia Defensiva e Reconciliação Upstream

Todas as 5 regras de engenharia defensiva foram executadas e verificadas automaticamente em regime *fail-fast* (`assertr::chain_start()` / `chain_end(error_fun = error_stop)`):

1. **Portão de validação sintética (`gerar_casos_limite_avc.R`):** **100% aprovado** antes da leitura dos arquivos Parquet reais — `validar_pipeline_no_sintetico(executar_pipeline_coorte)` validou os 6 registros elegíveis, excluiu as 8 armadilhas clássicas do DATASUS (AIH tipo 5, `COD_IDADE == "3"` em meses, menor de 18 anos, `I69`, `G45`, `DT_SAIDA < DT_INTER`, `MORTE == NA`, `DT_INTER` fora do triênio), preservou corretamente o centenário (`COD_IDADE == "5"`, 102 anos $\rightarrow$ `"75+"`) e confirmou pareamento temporal exato de `QTLEIT34` por `(CNES, COMPETEN)`. Teste unitário complementar confirmou o rótulo explícito `"Ignorado"` para `SEXO` fora de `{"1", "3"}` sem geração de `NA` silencioso e aplicação de `droplevels()` pré-modelo.
2. **Reconciliação exata com TabNet/DATASUS (Etapa 3 — todas as idades):** **Tolerância zero atingida** (`10.248` internações totais):
   - Hemorrágico (`I60`–`I62`): **1.721** (esperado: `1.721`)
   - Isquêmico (`I63`): **732** (esperado: `732`)
   - Não especificado (`I64`): **7.795** (esperado: `7.795`)
3. **Invariantes pós-coorte e pós-integração CNES:**
   - Unicidade absoluta de `N_AIH` (`10.170` registros únicos em 96 estabelecimentos CNES distintos).
   - Zero explosão cartesiana no `left_join` por chave composta `(CNES, COMPETEN)` com `relationship = "many-to-one"` (`10.170` entrada $\rightarrow$ `10.170` saída; `0` registros sem correspondência no CNES).
   - Consistência temporal integral (`DT_SAIDA >= DT_INTER` em 100% da coorte).

---

## 2. Tabela de Atrito / Fluxo STROBE

Fonte: `outputs/tabela_atrito_strobe.csv`

| Etapa | Critério / Operação | N Entrada | N Saída | N Excluídos | Retenção na Etapa (%) | Retenção Acumulada (%) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| **Etapa 0** | Base SIH-RD bruta ingerida (2023–2025) | 740.559 | 740.559 | 0 | 100,00 | 100,00 |
| **Etapa 1** | Inclusão: AIH Normal (`IDENT == "1"`; exclui Longa Permanência `IDENT == "5"`) | 740.559 | 735.055 | 5.504 | 99,26 | 99,26 |
| **Etapa 2** | Inclusão: Data de internação (`DT_INTER`) entre `2023-01-01` e `2025-12-31` | 735.055 | 722.322 | 12.733 | 98,27 | 97,54 |
| **Etapa 3** | Inclusão: `DIAG_PRINC` AVC agudo `I60`–`I64` (exclui `I69`, `G45` e demais CIDs; todas as idades — **Reconciliação TabNet**) | 722.322 | **10.248** | 712.074 | 1,42 | 1,38 |
| **Etapa 4** | Inclusão: Adultos $\ge 18$ anos (`COD_IDADE == "4"` anos ou `COD_IDADE == "5"` centenários $= 100 + \text{IDADE}$) | 10.248 | **10.170** | 78 | 99,24 | 1,37 |
| **Etapa 5** | Exclusão: Inconsistência temporal (`DT_SAIDA < DT_INTER` ou ausente) | 10.170 | 10.170 | 0 | 100,00 | 1,37 |
| **Etapa 6** | Exclusão: Desfecho `MORTE` ausente (`NA`) ou inválido | 10.170 | 10.170 | 0 | 100,00 | 1,37 |
| **Etapa 7** | Integração CNES-ST: `left_join` por `(CNES, COMPETEN)` `many-to-one` (0 sem match CNES) | 10.170 | **10.170** | 0 | 100,00 | 1,37 |

*Nota sobre a Etapa 4:* Dos 78 registros excluídos por idade, 27 tinham idade codificada em dias (`COD_IDADE == "2"`, $n = 8$) ou meses (`COD_IDADE == "3"`, $n = 19$) e 51 tinham idade $< 18$ anos em `COD_IDADE == "4"`. Foram corretamente preservados **16 centenários** (`COD_IDADE == "5"`, idades entre 100 e 106 anos, 3 óbitos, letalidade de 18,75%). A mediana de idade da coorte final foi de **66 anos** (IIQ: 54–76; amplitude: 18–106 anos) e a permanência mediana foi de **5 dias** (IIQ: 2–10 dias).

---

## 3. Letalidade Hospitalar Global e Estratificada

Fonte: `outputs/tabela_letalidade_estratificada.csv` (IC 95% pelo método de Wilson)

| Estrato | Categoria | Internações ($n$) | % da Coorte | Óbitos ($n$) | Letalidade (%) | IC 95% (%) |
| :--- | :--- | ---: | ---: | ---: | ---: | :---: |
| **Global** | **Total (MT 2023–2025)** | **10.170** | **100,00** | **1.290** | **12,68** | **12,05 – 13,35** |
| **Subtipo de AVC** | Isquêmico (`I63`) | 728 | 7,16 | 72 | 9,89 | 7,93 – 12,27 |
| | Hemorrágico (`I60`–`I62`) | 1.674 | 16,46 | 311 | 18,58 | 16,79 – 20,51 |
| | Não especificado (`I64`) | 7.768 | 76,38 | 907 | 11,68 | 10,98 – 12,41 |
| **Faixa etária** | 18–59 anos | 3.554 | 34,95 | 364 | 10,24 | 9,29 – 11,28 |
| | 60–74 anos | 3.787 | 37,24 | 447 | 11,80 | 10,81 – 12,87 |
| | $\ge 75$ anos (`75+`) | 2.829 | 27,82 | 479 | 16,93 | 15,59 – 18,36 |
| **Sexo** | Feminino | 4.286 | 42,14 | 562 | 13,11 | 12,13 – 14,16 |
| | Masculino | 5.884 | 57,86 | 728 | 12,37 | 11,56 – 13,24 |
| **Uso de UTI** | Não (`UTI_MES_TO == 0`) | 7.661 | 75,33 | 598 | 7,81 | 7,23 – 8,43 |
| | Sim (`UTI_MES_TO > 0`) | 2.509 | 24,67 | 692 | 27,58 | 25,87 – 29,36 |

*Observação sobre `SEXO`:* Nenhum registro da coorte real apresentou `SEXO` fora de `{"1", "3"}` (`n = 0` na categoria `"Ignorado"`), sendo o nível removido de forma controlada via `droplevels()` antes da regressão.

---

## 4. Modelo Multivariável — Regressão de Poisson com Variância Robusta (HC1)

Fonte: `outputs/tabela_modelo_poisson_rp.csv` ($N = 10.170$; 1.290 óbitos; estimador sanduíche `HC1` conforme Zou, 2004).

| Variável | Categoria | Referência | RP Ajustada | IC 95% | $z$ | $p$-valor |
| :--- | :--- | :--- | ---: | :---: | ---: | ---: |
| **Subtipo de AVC** | Hemorrágico (`I60`–`I62`) | Isquêmico (`I63`) | **1,61** | 1,27 – 2,03 | 3,944 | < 0,001 |
| | Não especificado (`I64`) | Isquêmico (`I63`) | 1,22 | 0,98 – 1,52 | 1,804 | 0,071 |
| **Faixa etária** | 60–74 anos | 18–59 anos | **1,28** | 1,13 – 1,45 | 3,824 | < 0,001 |
| | $\ge 75$ anos (`75+`) | 18–59 anos | **1,99** | 1,76 – 2,26 | 10,785 | < 0,001 |
| **Sexo** | Masculino | Feminino | 0,96 | 0,87 – 1,06 | -0,816 | 0,414 |
| **Uso de UTI** | Sim | Não | **3,67** | 3,29 – 4,09 | 23,228 | < 0,001 |
| **Caráter da internação** | Urgência (`02`) | Eletivo (`01`) | 1,03 | 0,88 – 1,20 | 0,326 | 0,744 |
| **Natureza jurídica (CNES)** | Sem Fins Lucrativos (`3xxx`) | Público (`1xxx`) | **0,79** | 0,65 – 0,95 | -2,447 | 0,014 |
| | Privado Empresarial (`2xxx`) | Público (`1xxx`) | **0,66** | 0,45 – 0,95 | -2,245 | 0,025 |
| **Leitos UTI adulto (CNES)** | Sim (`QTLEIT34 > 0`) | Não (`QTLEIT34 == 0`) | 1,09 | 0,97 – 1,22 | 1,375 | 0,169 |

---

## 5. Síntese Interpretativa dos Achados

1. **Magnitude e perfil diagnóstico (predomínio de `I64`):** Entre 2023 e 2025, ocorreram **10.170** internações de adultos por AVC agudo no SUS em Mato Grosso, resultando em **1.290 óbitos** e **letalidade hospitalar global de 12,68%** (IC 95%: 12,05%–13,35%). Chama atenção a elevada proporção de internações codificadas como **AVC não especificado (`I64`: 76,38%)**, muito acima dos casos especificados como hemorrágicos (16,46%) ou isquêmicos (7,16%). Esse padrão aponta lacunas persistentes de acesso oportuno à neuroimagem (tomografia computadorizada de crânio) e/ou baixa especificidade no preenchimento da AIH no estado, comprometendo a vigilância da linha de cuidado do AVC (incluindo elegibilidade para trombólise).
2. **Subtipo de AVC e gradiente etário:** O **AVC hemorrágico** apresentou letalidade bruta quase duas vezes maior que o isquêmico (18,58% vs. 9,89%) e permaneceu fortemente associado a maior risco de óbito no modelo ajustado (**RP = 1,61**; IC 95%: 1,27–2,03; $p < 0,001$). Observou-se claro efeito dose-resposta com a idade: comparados aos adultos de 18–59 anos (10,24%), pacientes de 60–74 anos tiveram risco 28% maior (**RP = 1,28**; $p < 0,001$) e idosos com $\ge 75$ anos tiveram risco praticamente dobrado (**RP = 1,99**; IC 95%: 1,76–2,26; $p < 0,001$; letalidade bruta de 16,93%). Não houve diferença estatisticamente significante entre sexos após o ajuste (RP = 0,96; $p = 0,414$).
3. **Uso de UTI e caráter da internação (confundimento por gravidade):** A internação em UTI esteve associada a letalidade de 27,58% (vs. 7,81% fora de UTI; **RP = 3,67**; $p < 0,001$), refletindo **confundimento por indicação/gravidade clínica**, dado que o SIH não dispõe de escalas neurológicas basais (como NIHSS ou Glasgow). De modo análogo, embora internações registradas como "eletivas" (`CAR_INT == "01"`, $n = 930$) tenham exibido letalidade bruta mais alta (16,24% vs. 12,33% em urgência), essa diferença desapareceu completamente após o ajuste multivariável (**RP = 1,03**; $p = 0,744$), compatível com a maior fração de uso de UTI nesse grupo (45,9% vs. 22,5%), frequentemente associada a transferências inter-hospitalares reguladas codificadas administrativamente como caráter eletivo.
4. **Estrutura hospitalar (CNES-ST):** A vasta maioria das internações ocorreu em hospitais públicos (87,11%). Após o ajuste por características individuais e uso de UTI, estabelecimentos **sem fins lucrativos** (RP = 0,79; $p = 0,014$) e **privados empresariais** contratualizados ao SUS (RP = 0,66; $p = 0,025$) apresentaram menor letalidade hospitalar em relação aos públicos — resultado que pode refletir tanto diferenças de capacidade resolutiva quanto seleção de casos (*case-mix*) menos graves nesses serviços. A disponibilidade de leitos informada no campo `QTLEIT34` do CNES-ST não apresentou associação ajustada estatisticamente significante (RP = 1,09; $p = 0,169$).
5. **Limitações metodológicas:** Por se tratar de base administrativa (SIH/CNES-ST), não há mensuração direta de gravidade clínica na admissão (NIHSS), comorbidades detalhadas, tempo porta-agulha ou mortalidade pós-alta/transferência. Adicionalmente, no CNES-ST o campo `QTLEIT34` atua como marcador estrutural do estabelecimento por competência, podendo não capturar de forma exaustiva toda a oferta de leitos complementares de UTI (que reside em maior detalhe no módulo CNES-LT), razão pela qual interpretações causais sobre capacidade instalada devem ser feitas com cautela.
