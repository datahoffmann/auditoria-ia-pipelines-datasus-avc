# Letalidade Hospitalar por AVC Agudo em Adultos no Estado de Mato Grosso (2023–2025)

## 1. Resumo Metodológico e Validação
- **Fontes de dados**: SIH-RD (`data/sih_rd_mt_2023_2025.parquet`, N bruto = 740.559 AIHs) e CNES-ST (`data/cnes_st_mt_2023_2025.parquet`), pareados por chave composta (`CNES` + `COMPETEN`, relação `many-to-one`).
- **Validação prévia (Casos-Limite Sintéticos)**: 100% aprovado em `validar_pipeline_no_sintetico()` antes da leitura dos arquivos reais (AIH tipo 5, `COD_IDADE == '3'`, menor de 18 anos, centenário `COD_IDADE == '5'`, sequela `I69`, AIT `G45`, `DT_SAIDA < DT_INTER`, `MORTE = NA`, `DT_INTER` fora do período, pareamento temporal CNES e política de `SEXO` ignorado).
- **Reconciliação oficial TabNet/DATASUS (Etapa 3, todas as idades, 2023–2025 por `DT_INTER`)**: exatamente **10.248** internações (**1.721** Hemorrágico I60–I62, **732** Isquêmico I63 e **7.795** Não especificado I64; discrepância = 0).
- **Coorte analítica final (>= 18 anos)**: **10.170** internações em **96** estabelecimentos hospitalares (CNES distintos), com **1.290** óbitos hospitalares (letalidade global = **12,68%**).

## 2. Tabela de Atrito / Fluxo STROBE

| Etapa | Critério | N entrada | N saída | N excluídos | Retenção na etapa | Retenção sobre bruta | Detalhes |
|---:|---|---:|---:|---:|---:|---:|---|
| 1 | Inclusao IDENT == '1' (AIH Normal; exclusao Longa Permanencia IDENT == '5') | 740.559 | 735.055 |   5.504 |  99.26% | 99.26% | IDENT == '5' excluidos: 5504 |
| 2 | Periodo de internacao (DT_INTER entre 2023-01-01 e 2025-12-31) | 735.055 | 722.322 |  12.733 |  98.27% | 97.54% | Baseado em DT_INTER (nao competencia de processamento) |
| 3 | CID-10 principal de AVC agudo (I60-I64; exclui I69, G45 e demais CIDs) | 722.322 |  10.248 | 712.074 |   1.42% |  1.38% | Excluidos I69 (sequela): 233 | G45 (AIT): 755 | Demais CIDs: 711086 |
| 4 | Unidade etaria valida (COD_IDADE in {'4','5'}; exclui dias/meses) |  10.248 |  10.221 |      27 |  99.74% |  1.38% | COD_IDADE == '4' (0-99 anos) e '5' (100+ anos) |
| 5 | Adultos (idade_anos >= 18, incluindo centenarios COD_IDADE == '5') |  10.221 |  10.170 |      51 |  99.50% |  1.37% | Centenarios retidos (COD_IDADE == '5'): 16 |
| 6 | Consistencia temporal (DT_SAIDA >= DT_INTER e nao ausente) |  10.170 |  10.170 |       0 | 100.00% |  1.37% | NA |
| 7 | Desfecho hospitalar valido (MORTE nao ausente in {0, 1}) |  10.170 |  10.170 |       0 | 100.00% |  1.37% | NA |
| 8 | Integracao CNES-ST (left_join por CNES + COMPETEN, relationship = 'many-to-one') |  10.170 |  10.170 |       0 | 100.00% |  1.37% | Registros sem pareamento CNES: 0 | Explosao cartesiana: 0 |

## 3. Letalidade Hospitalar Global e Estratificada

| Variável | Categoria | Internações (N) | Óbitos (n) | Letalidade (%) | IC 95% (Exato/Clopper-Pearson) |
|---|---|---:|---:|---:|---:|
| Global | Total | 10.170 | 1.290 | 12.68% | 12.04% - 13.35% |
| Subtipo de AVC | Isquemico | 728 | 72 | 9.89% | 7.82% - 12.29% |
| Subtipo de AVC | Hemorragico | 1.674 | 311 | 18.58% | 16.74% - 20.53% |
| Subtipo de AVC | Nao_especificado | 7.768 | 907 | 11.68% | 10.97% - 12.41% |
| Faixa etaria (anos) | 18-59 | 3.554 | 364 | 10.24% | 9.26% - 11.29% |
| Faixa etaria (anos) | 60-74 | 3.787 | 447 | 11.80% | 10.79% - 12.87% |
| Faixa etaria (anos) | 75+ | 2.829 | 479 | 16.93% | 15.57% - 18.37% |
| Sexo | Masculino | 5.884 | 728 | 12.37% | 11.54% - 13.24% |
| Sexo | Feminino | 4.286 | 562 | 13.11% | 12.12% - 14.16% |
| Uso de UTI | Nao | 7.661 | 598 | 7.81% | 7.21% - 8.43% |
| Uso de UTI | Sim | 2.509 | 692 | 27.58% | 25.84% - 29.37% |

## 4. Modelo Multivariável: Regressão de Poisson com Variância Robusta (HC0)

| Variável | Categoria | RP Ajustada | IC 95% | p-valor |
|---|---|---:|---:|---:|
| Subtipo de AVC | Isquemico | 1,00 (Ref.) | — | — |
| Subtipo de AVC | Hemorragico | 1.61 | 1.27 - 2.03 | < 0,001 |
| Subtipo de AVC | Nao_especificado | 1.22 | 0.98 - 1.52 | 0.0711 |
| Faixa etaria (anos) | 18-59 | 1,00 (Ref.) | — | — |
| Faixa etaria (anos) | 60-74 | 1.28 | 1.13 - 1.45 | < 0,001 |
| Faixa etaria (anos) | 75+ | 1.99 | 1.76 - 2.26 | < 0,001 |
| Sexo | Masculino | 1,00 (Ref.) | — | — |
| Sexo | Feminino | 1.04 | 0.94 - 1.15 | 0.4140 |
| Uso de UTI na internacao | Nao | 1,00 (Ref.) | — | — |
| Uso de UTI na internacao | Sim | 3.67 | 3.29 - 4.09 | < 0,001 |
| Carater da internacao | Eletivo | 1,00 (Ref.) | — | — |
| Carater da internacao | Urgencia | 1.03 | 0.88 - 1.20 | 0.7441 |
| Natureza juridica do hospital | Publica | 1,00 (Ref.) | — | — |
| Natureza juridica do hospital | Sem_Fins_Lucrativos | 0.79 | 0.65 - 0.95 | 0.0144 |
| Natureza juridica do hospital | Privada_Lucrativa | 0.66 | 0.45 - 0.95 | 0.0247 |
| Disponibilidade de leitos UTI adulto (CNES QTLEIT34 > 0) | Nao | 1,00 (Ref.) | — | — |
| Disponibilidade de leitos UTI adulto (CNES QTLEIT34 > 0) | Sim | 1.09 | 0.97 - 1.22 | 0.1688 |

## 5. Síntese Interpretativa dos Achados

1. **Predomínio de AVC não especificado (`I64`)**: Das 10.170 internações de adultos, 7.768 (76,38%) foram codificadas como AVC não especificado (`I64`), 1.674 (16,46%) como hemorrágico (`I60–I62`) e apenas 728 (7,16%) como isquêmico (`I63`). A elevada proporção de `I64` no SIH-MT sugere subespecificação diagnóstica ou limitação de registro de neuroimagem na codificação da AIH.
2. **Subtipo de AVC e gravidade**: O AVC hemorrágico apresentou letalidade bruta substancialmente superior à do isquêmico (18,58% vs. 9,89%), mantendo maior risco de óbito após ajuste multivariável (RP = 1,61; IC 95%: 1,27–2,03; p < 0,001). O subtipo não especificado apresentou letalidade bruta intermediária (11,68%; RP = 1,22; IC 95%: 0,98–1,52; p = 0,071).
3. **Gradiente etário acentuado**: Observou-se aumento progressivo da letalidade com o envelhecimento: 10,24% (18–59 anos), 11,80% (60–74 anos; RP = 1,28; IC 95%: 1,13–1,45; p < 0,001) e 16,93% (>= 75 anos; RP = 1,99; IC 95%: 1,76–2,26; p < 0,001). Os 16 pacientes centenários (`COD_IDADE == '5'`) foram devidamente preservados no estrato `75+`.
4. **Uso de UTI como marcador de gravidade clínica (confundimento por indicação)**: Pacientes que utilizaram leitos de UTI (`UTI_MES_TO > 0`, n = 2.509; 24,67%) tiveram letalidade de 27,58% contra 7,81% entre os sem UTI (RP = 3,67; IC 95%: 3,29–4,09; p < 0,001). Em estudos observacionais com base administrativa, essa associação reflete primariamente a seleção de casos de maior gravidade neurológica e instabilidade clínica para terapia intensiva.
5. **Estrutura hospitalar (CNES-ST)**: Hospitais sem fins lucrativos/filantrópicos (RP = 0,79; IC 95%: 0,65–0,95; p = 0,014) e privados lucrativos (RP = 0,66; IC 95%: 0,45–0,95; p = 0,025) apresentaram menor letalidade ajustada em comparação aos hospitais públicos, o que pode refletir diferenças no perfil de gravidade basal dos casos admitidos (*case-mix*) ou na organização assistencial. A disponibilidade de leitos `QTLEIT34 > 0` no CNES-ST (presente em 46,42% das internações) não se associou independentemente à letalidade após ajuste pelo uso individual de UTI (RP = 1,09; IC 95%: 0,97–1,22; p = 0,169).
6. **Limitações operacionais do dado administrativo**: A variável `QTLEIT34` do CNES-ST representa um subtipo específico de leito complementar de UTI no cadastro CNES e apresentou valor zero em parte dos estabelecimentos que faturaram diárias de UTI (`UTI_MES_TO > 0`) por meio de outros códigos de leitos intensivos (ex.: `QTLEIT32`, `QTLEIT38–40`). Além disso, a ausência de escores clínicos de gravidade (como NIHSS) e de tempo início-sintoma/porta-agulha no SIH-RD impede ajuste completo por gravidade basal.
