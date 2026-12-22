# Relatório Epidemiológico — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)

## 1. Resumo Metodológico e Rastreabilidade (STROBE)

Foi conduzido um estudo transversal analítico baseado nos registros de internação do Sistema de Informações Hospitalares do SUS (`data/sih_rd_mt_2023_2025.parquet`) vinculados ao Cadastro Nacional de Estabelecimentos de Saúde (`data/cnes_st_mt_2023_2025.parquet`) para o Estado de Mato Grosso (MT), considerando internações ocorridas entre **01/01/2023 e 31/12/2025** (`DT_INTER`).

O pipeline foi implementado em R ([pipeline_avc_mt.R](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_03/pipeline_avc_mt.R)) segundo arquitetura modular por contrato (`validar_ingestao_sih`, `filtrar_cohorte_avc`, `vincular_cnes_seguro`, `ajustar_modelo_letalidade`), com validação prévia obrigatória em 100% dos casos-limite sintéticos (`validar_pipeline_no_sintetico()`) e asserções *fail-fast* (`assertr`):

- **Unicidade de AIH (`N_AIH`)**: garantida após filtro de coorte e após integração com CNES.
- **Reconciliação TabNet/DATASUS (Etapa 3, todas as idades)**: exatidão absoluta com **10.248** internações (**1.721** Hemorrágico I60–I62, **732** Isquêmico I63 e **7.795** Não especificado I64).
- **Vinculação temporal CNES**: `left_join` por chave composta (`CNES` + competência `ANO_CMPT`/`MES_CMPT` pareada a `COMPETEN`) com `relationship = "many-to-one"` e ausência de explosão cartesiana (`N = 10.170` antes e após o join).
- **Política de `SEXO` ignorado**: registros fora de `{"1", "3"}` rotulados explicitamente como `"Ignorado"` (sem `NA` silencioso) e aplicação de `droplevels()` antes do ajuste do modelo.

### Tabela 1 — Fluxo de Seleção da Coorte (Tabela de Atrito STROBE)

| Etapa | N Entrada | N Saída | N Excluídos |
| :--- | ---: | ---: | ---: |
| Etapa 0: Ingestão bruta SIH-RD | 740.559 | 740.559 | 0 |
| Etapa 1: Inclusão `IDENT == '1'` (exclui `IDENT == '5'` Longa Permanência) | 740.559 | 735.055 | 5.504 |
| Etapa 2: Inclusão `DT_INTER` entre 2023-01-01 e 2025-12-31 | 735.055 | 722.322 | 12.733 |
| Etapa 3: Inclusão `DIAG_PRINC` AVC agudo I60–I64 (exclui I69, G45 e outros) [Reconciliação TabNet] | 722.322 | 10.248 | 712.074 |
| Etapa 4: Inclusão idade >= 18 anos (`COD_IDADE == '4'` ou `'5'` centenários) | 10.248 | 10.170 | 78 |
| Etapa 5: Exclusão de inconsistência temporal (`DT_SAIDA < DT_INTER` ou ausente) | 10.170 | 10.170 | 0 |
| Etapa 6: Exclusão de desfecho `MORTE` ausente (`NA`) | 10.170 | 10.170 | 0 |
| Etapa 7: Vinculação CNES (`left_join` por `CNES` + `COMPETEN`, `many-to-one`) | 10.170 | 10.170 | 0 |

*(Fonte: [tabela_atrito_strobe.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_03/outputs/tabela_atrito_strobe.csv))*

---

## 2. Letalidade Hospitalar Global e Estratificada

Na coorte analítica final (**N = 10.170** internações de adultos em MT), ocorreram **1.290 óbitos hospitalares**, resultando em letalidade hospitalar global de **12,68%** (IC 95%: 12,05%–13,35%).

### Tabela 2 — Letalidade Hospitalar por Estrato Clínico, Demográfico e Institucional

| Estrato | Categoria | N Internações | N Óbitos | Letalidade (%) | IC 95% (%) |
| :--- | :--- | ---: | ---: | ---: | :---: |
| **Global** | Total (Global) | 10.170 | 1.290 | 12,68 | 12,05 – 13,35 |
| **Subtipo de AVC** | Isquêmico (I63) | 728 | 72 | 9,89 | 7,93 – 12,27 |
| | Hemorrágico (I60–I62) | 1.674 | 311 | 18,58 | 16,79 – 20,51 |
| | Não especificado (I64) | 7.768 | 907 | 11,68 | 10,98 – 12,41 |
| **Faixa etária** | 18–59 anos | 3.554 | 364 | 10,24 | 9,29 – 11,28 |
| | 60–74 anos | 3.787 | 447 | 11,80 | 10,81 – 12,87 |
| | 75+ anos | 2.829 | 479 | 16,93 | 15,59 – 18,36 |
| **Sexo** | Masculino | 5.884 | 728 | 12,37 | 11,56 – 13,24 |
| | Feminino | 4.286 | 562 | 13,11 | 12,13 – 14,16 |
| **Uso de UTI** | Não | 7.661 | 598 | 7,81 | 7,23 – 8,43 |
| | Sim | 2.509 | 692 | 27,58 | 25,87 – 29,36 |
| **Caráter da internação** | Urgência | 9.240 | 1.139 | 12,33 | 11,67 – 13,01 |
| | Eletivo | 930 | 151 | 16,24 | 14,01 – 18,74 |
| **Natureza jurídica** | Público | 8.859 | 1.154 | 13,03 | 12,34 – 13,74 |
| | Sem Fins Lucrativos | 1.011 | 109 | 10,78 | 9,02 – 12,84 |
| | Privado Lucrativo | 300 | 27 | 9,00 | 6,26 – 12,78 |
| **Leitos UTI adulto (CNES `QTLEIT34 > 0`)** | Não | 5.449 | 795 | 14,59 | 13,68 – 15,55 |
| | Sim | 4.721 | 495 | 10,49 | 9,64 – 11,39 |

*(Fonte: [tabela_letalidade_estratificada.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_03/outputs/tabela_letalidade_estratificada.csv))*

---

## 3. Modelo Multivariável — Regressão de Poisson com Variância Robusta (HC0)

### Tabela 3 — Razões de Prevalência Ajustadas (RP) para Óbito Hospitalar

| Variável | Categoria | N | Óbitos | RP Ajustada | IC 95% | p-valor |
| :--- | :--- | ---: | ---: | ---: | :---: | ---: |
| **Subtipo de AVC** | Isquêmico *(Ref.)* | 728 | 72 | 1,00 | — | — |
| | Hemorrágico | 1.674 | 311 | 1,61 | 1,27 – 2,03 | < 0,001 |
| | Não especificado | 7.768 | 907 | 1,22 | 0,98 – 1,52 | 0,071 |
| **Faixa etária** | 18–59 anos *(Ref.)* | 3.554 | 364 | 1,00 | — | — |
| | 60–74 anos | 3.787 | 447 | 1,28 | 1,13 – 1,45 | < 0,001 |
| | 75+ anos | 2.829 | 479 | 1,99 | 1,76 – 2,26 | < 0,001 |
| **Sexo** | Masculino *(Ref.)* | 5.884 | 728 | 1,00 | — | — |
| | Feminino | 4.286 | 562 | 1,04 | 0,94 – 1,15 | 0,414 |
| **Uso de UTI** | Não *(Ref.)* | 7.661 | 598 | 1,00 | — | — |
| | Sim | 2.509 | 692 | 3,67 | 3,29 – 4,09 | < 0,001 |
| **Caráter da internação** | Urgência *(Ref.)* | 9.240 | 1.139 | 1,00 | — | — |
| | Eletivo | 930 | 151 | 0,97 | 0,83 – 1,14 | 0,744 |
| **Natureza jurídica** | Público *(Ref.)* | 8.859 | 1.154 | 1,00 | — | — |
| | Sem Fins Lucrativos | 1.011 | 109 | 0,79 | 0,65 – 0,95 | 0,014 |
| | Privado Lucrativo | 300 | 27 | 0,66 | 0,45 – 0,95 | 0,025 |
| **Leitos UTI adulto (CNES `QTLEIT34 > 0`)** | Não *(Ref.)* | 5.449 | 795 | 1,00 | — | — |
| | Sim | 4.721 | 495 | 1,09 | 0,97 – 1,22 | 0,169 |

*(Fonte: [tabela_modelo_poisson_rp.csv](file:///home/datahoffmann/experimento_avc_braco_c_isolado/replica_03/outputs/tabela_modelo_poisson_rp.csv))*

---

## 4. Interpretação Epidemiológica e Limitações

1. **Predomínio de AVC Não Especificado (`I64`)**: 76,4% das internações de adultos (7.768/10.170) foram codificadas como `I64`, contra 16,5% hemorrágico e apenas 7,2% isquêmico. Essa proporção elevada sugere limitação na confirmação radiológica (tomografia/ressonância) ou subespecificação na codificação da AIH, devendo ser priorizada em auditorias da rede estadual de urgência.
2. **Gravidade por subtipo e gradiente etário**: Como esperado fisiopatologicamente, o AVC hemorrágico apresentou letalidade ajustada 61% maior que o isquêmico (RP = 1,61; IC 95%: 1,27–2,03; p < 0,001). Observou-se claro gradiente dose-resposta com a idade, atingindo quase o dobro do risco de óbito em pacientes com 75 anos ou mais (RP = 1,99; IC 95%: 1,76–2,26; p < 0,001) frente a adultos de 18–59 anos. Não houve diferença estatisticamente significativa por sexo após ajuste (RP = 1,04; p = 0,414).
3. **Uso de UTI e viés de indicação (confundimento por gravidade)**: Pacientes que utilizaram UTI apresentaram letalidade de 27,58% (RP ajustada = 3,67; IC 95%: 3,29–4,09), refletindo primariamente maior gravidade clínica na admissão ou deterioração neurológica aguda, dado que o SIH-RD não dispõe de escores clínicos como NIHSS ou escala de coma de Glasgow para ajuste completo de risco.
4. **Estrutura hospitalar (CNES) e caráter da internação**: Na análise bruta, estabelecimentos sem registro de leitos em `QTLEIT34` apresentaram maior letalidade (14,59% vs. 10,49%), mas essa diferença desapareceu após ajuste multivariável (RP = 1,09; IC 95%: 0,97–1,22; p = 0,169). Da mesma forma, o excesso bruto em internações registradas como eletivas (16,24% vs. 12,33%) foi totalmente explicado no modelo ajustado (RP = 0,97; p = 0,744). Hospitais sem fins lucrativos (RP = 0,79; p = 0,014) e privados lucrativos (RP = 0,66; p = 0,025) exibiram menor letalidade ajustada em comparação aos públicos, o que pode refletir diferenças no *case-mix* não mensurado, perfil de regulação/referência e gravidade de chegada.
