# Letalidade Hospitalar por AVC Agudo em Adultos — Mato Grosso (2023–2025)

## 1. Fluxo da Coorte e Metodologia

- **Base SIH-RD total (MT, competências 2023–2025):** 740.559 registros.
- **AIH normais (`IDENT == "1"`):** 735.055 registros.
- **Internações com diagnóstico principal de AVC agudo (CID-10 `I60`–`I64`):** 10.539 registros.
- **Filtro temporal pela data de internação (`DT_INTER` entre 01/01/2023 e 31/12/2025):** 10.248 internações (excluídas 291 internações ocorridas em 2022 com competência em 2023).
- **Coorte final de adultos (`>= 18` anos):** **10.170 internações** em **96 estabelecimentos** distintos (0 duplicidades de `N_AIH`; mediana de idade 66 anos [IIQ: 54–76]; mediana de permanência 5 dias [IIQ: 2–10]).
- **Integração SIH–CNES:** 10.170/10.170 internações (100.0%) pareadas com sucesso ao cadastro mensal `CNES-ST` pela chave `(CNES, COMPETEN = AAAAMM da internação)`.

### Notas Metodológicas Importantes
1. **Cálculo da idade:** Considerou-se `COD_IDADE == "4"` (anos) e `COD_IDADE == "5"` (100 anos ou mais, somando `100 + IDADE`, preservando centenários da coorte).
2. **Classificação dos subtipos de AVC:** Isquêmico (`I63`), Hemorrágico (`I60`–`I62`: hemorragia subaracnoidea, intracerebral e outras hemorragias intracranianas não traumáticas) e Não especificado (`I64`).
3. **Natureza jurídica (`NAT_JUR` do CNES-ST):** Agrupada em *Pública* (`1xxx` Administração Pública e `2011` Empresa Pública, que no MT corresponde ao Hospital Universitário Júlio Müller/EBSERH e ao Hospital Municipal São Benedito, ambos 100% públicos), *Sem fins lucrativos* (`3xxx`: fundações e associações privadas) e *Privada com fins lucrativos* (`2062`: sociedade empresária limitada).
4. **Disponibilidade de leitos de UTI adulto (limitação da base `CNES-ST`):** O arquivo fornecido (`cnes_st_mt_2023_2025.parquet`) corresponde ao módulo de Estabelecimentos (`CNES-ST`), que **não desagrega leitos específicos de UTI adulto** dos demais leitos complementares (UTI pediátrica, UTI neonatal, UCI/isolamento) — essa desagregação consta apenas no módulo de Leitos (`CNES-LT`, não fornecido). Portanto, utilizou-se a variável `QTLEITP3 > 0` (*quantidade de leitos existentes tipo 3 — complementares* no `CNES-ST`) como proxy estrutural de disponibilidade de leitos complementares/UTI no estabelecimento, acompanhada de análise de sensibilidade usando o histórico de faturamento de UTI adulto no SIH (`MARCA_UTI` 74, 75, 76, 85, 86).
5. **Modelo estatístico:** Regressão de Poisson com variância robusta (sanduíche `HC0`) para estimar Razões de Prevalência (RP) brutas e ajustadas e IC 95%. Também são apresentados os IC 95% com erros-padrão robustos agrupados por estabelecimento (`CNES`), considerando a correlação intra-hospitalar das variáveis estruturais.

## 2. Taxa de Letalidade Hospitalar Global e Estratificada

| Variável | Categoria | Internações (% coorte) | Óbitos | Letalidade (IC 95% Wilson) |
|---|---|---:|---:|---:|
| Global | Total (MT, 2023-2025) | 10.170 (100.00%) | 1.290 | 12.68% (12.05%–13.35%) |
| Subtipo de AVC | Hemorrágico | 1.674 (16.46%) | 311 | 18.58% (16.79%–20.51%) |
| Subtipo de AVC | Isquêmico | 728 (7.16%) | 72 | 9.89% (7.93%–12.27%) |
| Subtipo de AVC | Não especificado | 7.768 (76.38%) | 907 | 11.68% (10.98%–12.41%) |
| Faixa etária | 18-59 anos | 3.554 (34.95%) | 364 | 10.24% (9.29%–11.28%) |
| Faixa etária | 60-74 anos | 3.787 (37.24%) | 447 | 11.80% (10.81%–12.87%) |
| Faixa etária | >= 75 anos | 2.829 (27.82%) | 479 | 16.93% (15.59%–18.36%) |
| Sexo | Feminino | 4.286 (42.14%) | 562 | 13.11% (12.13%–14.16%) |
| Sexo | Masculino | 5.884 (57.86%) | 728 | 12.37% (11.56%–13.24%) |
| Uso de UTI (SIH) | Não | 7.661 (75.33%) | 598 | 7.81% (7.23%–8.43%) |
| Uso de UTI (SIH) | Sim | 2.509 (24.67%) | 692 | 27.58% (25.87%–29.36%) |
| Caráter da internação | Eletivo | 930 (9.14%) | 151 | 16.24% (14.01%–18.74%) |
| Caráter da internação | Urgência | 9.240 (90.86%) | 1.139 | 12.33% (11.67%–13.01%) |
| Natureza jurídica (CNES) | Privada com fins lucrativos | 196 (1.93%) | 18 | 9.18% (5.89%–14.05%) |
| Natureza jurídica (CNES) | Pública | 8.961 (88.11%) | 1.163 | 12.98% (12.30%–13.69%) |
| Natureza jurídica (CNES) | Sem fins lucrativos | 1.013 (9.96%) | 109 | 10.76% (9.00%–12.82%) |
| Leitos complementares/UTI (CNES-ST) | Não | 828 (8.14%) | 40 | 4.83% (3.57%–6.51%) |
| Leitos complementares/UTI (CNES-ST) | Sim | 9.342 (91.86%) | 1.250 | 13.38% (12.71%–14.09%) |
| Ano da internação | 2023 | 2.969 (29.19%) | 383 | 12.90% (11.74%–14.15%) |
| Ano da internação | 2024 | 3.807 (37.43%) | 502 | 13.19% (12.15%–14.30%) |
| Ano da internação | 2025 | 3.394 (33.37%) | 405 | 11.93% (10.89%–13.07%) |

### Detalhamento por código CID-10 (3 caracteres)

| Código CID-10 | Internações (% coorte) | Óbitos | Letalidade (IC 95% Wilson) |
|---|---:|---:|---:|
| I60 - Hemorragia subaracnoidea | 594 (5.84%) | 83 | 13.97% (11.42%–16.99%) |
| I61 - Hemorragia intracerebral | 865 (8.51%) | 190 | 21.97% (19.33%–24.84%) |
| I62 - Outras hemorragias intracranianas | 215 (2.11%) | 38 | 17.67% (13.16%–23.33%) |
| I63 - Infarto cerebral | 728 (7.16%) | 72 | 9.89% (7.93%–12.27%) |
| I64 - AVC não especificado | 7.768 (76.38%) | 907 | 11.68% (10.98%–12.41%) |

## 3. Modelo Multivariável — Regressão de Poisson com Variância Robusta

Desfecho: óbito hospitalar (`MORTE == 1`). Convergência do modelo multivariável: **Sim** (n = 10.170, sem valores ausentes).

| Variável | Categoria | RP Bruta (IC 95%) | p (Bruto) | RP Ajustada (IC 95%, HC0) | p (Ajustado) | IC 95% Clusterizado por CNES |
|---|---|---:|---:|---:|---:|---:|
| Subtipo de AVC (ref: Isquêmico) | Hemorrágico (I60-I62) | 1.88 (1.48–2.39) | < 0.001 | 1.61 (1.27–2.03) | < 0.001 | 1.61 (1.29–2.00) |
| Subtipo de AVC (ref: Isquêmico) | Não especificado (I64) | 1.18 (0.94–1.48) | 0.153 | 1.23 (0.99–1.54) | 0.059 | 1.23 (1.03–1.48) |
| Faixa etária (ref: 18-59 anos) | 60-74 anos | 1.15 (1.01–1.31) | 0.033 | 1.29 (1.13–1.46) | < 0.001 | 1.29 (1.10–1.50) |
| Faixa etária (ref: 18-59 anos) | >= 75 anos | 1.65 (1.46–1.88) | < 0.001 | 2.00 (1.77–2.27) | < 0.001 | 2.00 (1.67–2.41) |
| Sexo (ref: Feminino) | Masculino | 0.94 (0.85–1.05) | 0.268 | 0.96 (0.87–1.06) | 0.426 | 0.96 (0.89–1.03) |
| Uso de UTI (ref: Não) | Sim | 3.53 (3.20–3.90) | < 0.001 | 3.43 (3.08–3.81) | < 0.001 | 3.43 (2.84–4.13) |
| Caráter da internação (ref: Eletivo) | Urgência | 0.76 (0.65–0.89) | < 0.001 | 1.07 (0.92–1.25) | 0.387 | 1.07 (0.80–1.43) |
| Natureza jurídica CNES (ref: Pública) | Sem fins lucrativos | 0.83 (0.69–1.00) | 0.047 | 0.82 (0.69–0.98) | 0.032 | 0.82 (0.64–1.06) |
| Natureza jurídica CNES (ref: Pública) | Privada com fins lucrativos | 0.71 (0.45–1.10) | 0.126 | 1.00 (0.64–1.57) | 0.985 | 1.00 (0.59–1.70) |
| Leitos complementares/UTI CNES-ST (ref: Não) | Sim (QTLEITP3 > 0) | 2.77 (2.04–3.76) | < 0.001 | 1.72 (1.26–2.34) | < 0.001 | 1.72 (1.02–2.90) |

## 4. Análises de Sensibilidade

1. **Substituição do proxy `CNES-ST` (`QTLEITP3 > 0`) por produção hospitalar de UTI adulto no SIH (`MARCA_UTI` 74/75/76/85/86):** A associação da disponibilidade hospitalar de UTI adulto passou para RP ajustada = 1.20 (1.03–1.40) (p = 0.020), sugerindo que parte da associação positiva observada com `QTLEITP3 > 0` reflete maior complexidade/gravidade referenciada dos hospitais gerais de referência em comparação a hospitais locais de pequeno porte sem leitos complementares.
2. **Exclusão de `I62` (restringindo hemorrágicos a `I60`–`I61`):** Os resultados permaneceram praticamente inalterados (ex.: AVC hemorrágico RP ajustada = 1.62 (1.28–2.06), p < 0.001).

## 5. Resumo Interpretativo dos Achados

- **Magnitude da letalidade e subnotificação de subtipo:** Entre 2023 e 2025, registraram-se **10.170 internações** de adultos por AVC agudo no SUS em Mato Grosso, com **1.290 óbitos hospitalares** e letalidade global de **12.68% (12.05%–13.35%)**. Observou-se elevada proporção de internações codificadas como AVC não especificado (`I64`: 76.4%), padrão recorrente no SIH-SUS que limita a vigilância por subtipo e pode refletir restrições de acesso ou registro de neuroimagem na AIH.
- **Subtipo de AVC:** O AVC hemorrágico apresentou a maior letalidade hospitalar (**18.58%**, chegando a **21.97%** na hemorragia intracerebral `I61`), permanecendo independentemente associado a maior risco de óbito em relação ao AVC isquêmico (`RP ajustada = 1.61 (1.27–2.03); p < 0.001`). O AVC não especificado (`I64`) apresentou letalidade de **11.68%** (`RP ajustada = 1.23 (0.99–1.54); p = 0.059`).
- **Idade e sexo:** Verificou-se forte gradiente etário na letalidade, passando de **10.24%** (18–59 anos) para **11.80%** (60–74 anos; `RP ajustada = 1.29 (1.13–1.46); p < 0.001`) e **16.93%** nos idosos com 75 anos ou mais (`RP ajustada = 2.00 (1.77–2.27); p < 0.001`). Não houve diferença estatisticamente significativa na letalidade entre homens e mulheres após ajuste (`RP ajustada = 0.96 (0.87–1.06); p = 0.426`).
- **Uso de UTI e estrutura hospitalar:** Pacientes com registro de uso de UTI tiveram letalidade muito superior (**27.58%** vs. **7.81%**; `RP ajustada = 3.43 (3.08–3.81); p < 0.001`), achado esperado em estudos observacionais administrativos por **confundimento por gravidade/indicação** (casos clinicamente mais graves são encaminhados para terapia intensiva). Da mesma forma, hospitais com leitos complementares/UTI no `CNES-ST` (`QTLEITP3 > 0`) exibiram maior letalidade ajustada (`RP ajustada = 1.72 (1.26–2.34); p < 0.001` com `HC0`; `IC 95% clusterizado por CNES: 1.02–2.90`), compatível com viés de referência para centros de maior complexidade. Hospitais sem fins lucrativos apresentaram menor risco ajustado de óbito em comparação aos públicos na análise `HC0` (`RP ajustada = 0.82 (0.69–0.98); p = 0.032`), embora essa associação perca significância estatística ao considerar a clusterização por hospital (`IC 95%: 0.64–1.06`; p = 0.126).
