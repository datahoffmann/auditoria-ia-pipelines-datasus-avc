# Relatório de Análise — Letalidade Hospitalar por AVC Agudo em Adultos (Mato Grosso, 2023–2025)

## 1. Resumo da Validação e Integridade do Pipeline

- **Validação prévia em casos-limite sintéticos (`gerar_casos_limite_avc.R`)**: **Aprovada (100%)** via `validar_pipeline_no_sintetico(executar_pipeline_avc)` antes de qualquer processamento dos dados reais (bloqueio de AIH tipo 5 com mesmo `N_AIH`, idade em meses `COD_IDADE == "3"`, menor de 18 anos, centenário `COD_IDADE == "5"` classificado como `75+`, CIDs `I69`/`G45`, `DT_SAIDA < DT_INTER`, `MORTE == NA`, `DT_INTER` fora de 2023–2025 e pareamento temporal exato de `CNES + COMPETEN`).
- **Reconciliação oficial TabNet/DATASUS (Etapa 3)**: **Aprovada com tolerância zero** após aplicação de `IDENT == "1"`, `DT_INTER` entre `2023-01-01` e `2025-12-31` e `DIAG_PRINC` I60–I64 (todas as idades):
  - Total: **10.248** internações
  - AVC Hemorrágico (`I60–I62`): **1.721** internações
  - AVC Isquêmico (`I63`): **732** internações
  - AVC Não Especificado (`I64`): **7.795** internações
- **Invariantes `assertr` (fail-fast)**: Unicidade absoluta de `N_AIH` (`10.170` distintos), ausência de explosão cartesiana no `left_join` com o CNES (`10.170` antes e após o join; `0` registros sem pareamento CNES) e consistência temporal (`DT_SAIDA >= DT_INTER` em 100% da coorte).

---

## 2. Tabela de Atrito (Fluxo STROBE)

Fonte: [`outputs/tabela_atrito_strobe.csv`](tabela_atrito_strobe.csv)

| Etapa | Critério / Operação | N Entrada | N Saída | N Excluídos | Observação |
|---|---|---:|---:|---:|---|
| Etapa 1 | Tipo de AIH: inclusão `IDENT == '1'` (Normal); exclusão `IDENT == '5'` (Longa Permanência) | 740.559 | 735.055 | 5.504 | AIH tipo 5 excluídas: 5.504 |
| Etapa 2 | Período de internação: `DT_INTER` entre `2023-01-01` e `2025-12-31` | 735.055 | 722.322 | 12.733 | Exclui internações fora da janela 2023–2025 |
| Etapa 3 | Diagnóstico principal AVC agudo (`I60–I64`; exclui `I69`, `G45` e outros CIDs) | 722.322 | 10.248 | 712.074 | Exclui `I69` (sequela): 233; `G45` (AIT): 755; outros CIDs: 711.086 |
| Etapa 4 | Unidade de idade em anos (`COD_IDADE` em `{'4', '5'}`; centenários = `100 + IDADE`) | 10.248 | 10.221 | 27 | Exclui registros com idade em dias/meses ou ignorada |
| Etapa 5 | Faixa etária adulta (`idade_anos >= 18` anos) | 10.221 | 10.170 | 51 | Exclui pacientes pediátricos (`< 18` anos) |
| Etapa 6 | Consistência temporal (`DT_SAIDA >= DT_INTER`) | 10.170 | 10.170 | 0 | Exclui datas de saída anteriores à internação |
| Etapa 7 | Desfecho hospitalar válido (`MORTE` não ausente e em `{0, 1}`) | 10.170 | 10.170 | 0 | Exclui registros sem desfecho de óbito/alta |
| Etapa 8 | Vinculação segura com CNES (`left_join` por `CNES + COMPETEN`, `many-to-one`) | 10.170 | 10.170 | 0 | Registros sem pareamento CNES: 0; sem explosão cartesiana |

---

## 3. Letalidade Hospitalar Global e Estratificada

Fonte: [`outputs/tabela_letalidade_estratificada.csv`](tabela_letalidade_estratificada.csv)

| Estrato | Categoria | Internações (n) | Óbitos (n) | Letalidade (%) | IC 95% (%) |
|---|---|---:|---:|---:|---|
| **Global** | **Total (Adultos >= 18 anos)** | **10.170** | **1.290** | **12,68%** | **12,05% – 13,35%** |
| Subtipo de AVC | Hemorrágico (`I60–I62`) | 1.674 | 311 | 18,58% | 16,79% – 20,51% |
| Subtipo de AVC | Isquêmico (`I63`) | 728 | 72 | 9,89% | 7,93% – 12,27% |
| Subtipo de AVC | Não especificado (`I64`) | 7.768 | 907 | 11,68% | 10,98% – 12,41% |
| Faixa etária | 18–59 anos | 3.554 | 364 | 10,24% | 9,29% – 11,28% |
| Faixa etária | 60–74 anos | 3.787 | 447 | 11,80% | 10,81% – 12,87% |
| Faixa etária | >= 75 anos | 2.829 | 479 | 16,93% | 15,59% – 18,36% |
| Sexo | Feminino | 4.286 | 562 | 13,11% | 12,13% – 14,16% |
| Sexo | Masculino | 5.884 | 728 | 12,37% | 11,56% – 13,24% |
| Uso de UTI | Não (`UTI_MES_TO == 0`) | 7.661 | 598 | 7,81% | 7,23% – 8,43% |
| Uso de UTI | Sim (`UTI_MES_TO > 0`) | 2.509 | 692 | 27,58% | 25,87% – 29,36% |

*(Nota: Na coorte adulta final não houve registros com `SEXO` fora de `{"1", "3"}`; o nível `"Ignorado"` foi explicitamente previsto na política de fatores e removido antes do modelo via `droplevels()`.)*

---

## 4. Modelo Multivariável de Regressão de Poisson com Variância Robusta

Fonte: [`outputs/tabela_modelo_poisson_rp.csv`](tabela_modelo_poisson_rp.csv) (N = 10.170; estimadores sanduíche HC0)

| Variável / Termo | Categoria de Referência | RP Ajustada | IC 95% | Erro-Padrão Robusto | z | p-valor |
|---|---|---:|---|---:|---:|---:|
| `(Intercept)` | — | 0,0433 | 0,0339 – 0,0554 | 0,1255 | -25,00 | < 0,0001 |
| `subtipo_avc`: Hemorrágico | Isquêmico | **1,6052** | 1,2690 – 2,0306 | 0,1199 | 3,95 | 0,000079 |
| `subtipo_avc`: Não especificado | Isquêmico | 1,2235 | 0,9829 – 1,5230 | 0,1117 | 1,81 | 0,0711 |
| `faixa_etaria`: 60–74 anos | 18–59 anos | **1,2805** | 1,1282 – 1,4535 | 0,0646 | 3,83 | 0,000130 |
| `faixa_etaria`: >= 75 anos | 18–59 anos | **1,9922** | 1,7578 – 2,2578 | 0,0639 | 10,79 | < 0,0001 |
| `sexo`: Feminino | Masculino | 1,0422 | 0,9439 – 1,1507 | 0,0505 | 0,82 | 0,4140 |
| `uso_uti`: Sim | Não | **3,6670** | 3,2864 – 4,0917 | 0,0559 | 23,24 | < 0,0001 |
| `car_int`: Eletivo | Urgência | 0,9745 | 0,8344 – 1,1381 | 0,0792 | -0,33 | 0,7441 |
| `nat_jur_cat`: Filantrópico | Público | **0,7903** | 0,6546 – 0,9542 | 0,0961 | -2,45 | 0,0144 |
| `nat_jur_cat`: Privado Lucrativo | Público | **0,6560** | 0,4541 – 0,9477 | 0,1877 | -2,25 | 0,0247 |
| `disp_uti_adulto`: Com UTI adulto | Sem UTI adulto | 1,0853 | 0,9659 – 1,2195 | 0,0595 | 1,38 | 0,1688 |

---

## 5. Resumo Interpretativo dos Achados

1. **Magnitude da letalidade e perfil de codificação**: Entre 2023 e 2025, ocorreram **10.170** internações hospitalares de adultos por AVC agudo em Mato Grosso, resultando em **1.290** óbitos e letalidade hospitalar global de **12,68%** (IC 95%: 12,05%–13,35%). Chama atenção a predominância de registros classificados como AVC não especificado (`I64`, **76,4%** da coorte, n = 7.768), sugerindo subespecificação diagnóstica por neuroimagem ou codificação incompleta nas AIHs do estado.
2. **Subtipo de AVC**: Mesmo após ajuste simultâneo por idade, sexo, uso de UTI, caráter da internação e estrutura hospitalar, o AVC hemorrágico (`I60–I62`) apresentou risco de óbito hospitalar **60,5% maior** que o AVC isquêmico (`RP = 1,61`; IC 95%: 1,27–2,03; p < 0,0001), com letalidade bruta de **18,58%** vs. **9,89%**. O subtipo não especificado (`I64`) apresentou tendência intermediária (`RP = 1,22`; IC 95%: 0,98–1,52; p = 0,071).
3. **Gradiente etário robusto**: Observou-se nítido efeito dose-resposta da idade sobre a letalidade. Comparados aos adultos jovens/meia-idade (18–59 anos; letalidade 10,24%), pacientes de 60–74 anos tiveram risco ajustado **28,1% maior** (`RP = 1,28`; IC 95%: 1,13–1,45), e idosos com 75 anos ou mais apresentaram praticamente o **dobro da probabilidade de óbito** (`RP = 1,99`; IC 95%: 1,76–2,26; letalidade bruta de 16,93%). Não houve diferença estatisticamente significativa por sexo (`RP = 1,04`; p = 0,414).
4. **Gravidade clínica vs. disponibilidade estrutural de UTI**: A utilização individual de UTI (`UTI_MES_TO > 0`) associou-se fortemente ao óbito (`RP = 3,67`; IC 95%: 3,29–4,09; letalidade de 27,58% vs. 7,81%), refletindo marcador de gravidade neurológica/sistêmica à admissão ou evolução (confundimento por indicação). Já a disponibilidade de leitos de UTI adulto no estabelecimento segundo o CNES (`QTLEIT34 > 0`) não apresentou associação independente após ajuste pelo uso efetivo de UTI e demais covariáveis (`RP = 1,09`; IC 95%: 0,97–1,22; p = 0,169), indicando que a menor letalidade bruta em hospitais com UTI é explicada pelas diferenças de perfil assistencial e gravidade dos casos.
5. **Natureza jurídica e caráter da internação**: Hospitais filantrópicos (`RP = 0,79`; IC 95%: 0,65–0,95) e privados lucrativos (`RP = 0,66`; IC 95%: 0,45–0,95) apresentaram menor letalidade ajustada em comparação aos hospitais públicos, achado que pode refletir tanto diferenças de complexidade/perfil clínico não mensuradas no SIH (como escala NIHSS ou tempo porta-agulha) quanto estrutura assistencial. O caráter da internação (eletivo vs. urgência) não se associou à letalidade após o ajuste multivariável (`RP = 0,97`; p = 0,744).
