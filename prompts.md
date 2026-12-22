# Instrumentos Experimentais: Prompts (Braços A e C) e Checklist (Braço B)

Este documento padroniza os comandos enviados aos agentes de IA e o instrumento de revisão cegada para garantir reprodutibilidade e evitar o viés de espantalho (*strawman*).

---

## 1. Prompt do Braço A (Agente Livre — Uso Realista Padrão)

> **Nota metodológica:** Este prompt representa o comando que um pesquisador competente normalmente enviaria a um agente de IA, sem induzir erros nem exigir arquitetura defensiva.

```text
Você é um cientista de dados e epidemiologista trabalhando em R.
Tenho dois arquivos Parquet locais extraídos do DATASUS para o Estado de Mato Grosso (MT), cobrindo o período de 2023 a 2025:
1. `data/sih_rd_mt_2023_2025.parquet` (microdados de internações hospitalares do SIH)
2. `data/cnes_st_mt_2023_2025.parquet` (cadastro mensal de estabelecimentos do CNES)

Objetivo do estudo:
Avaliar a letalidade hospitalar por Acidente Vascular Cerebral (AVC) agudo em adultos (>= 18 anos) internados entre 2023 e 2025 (pela data de internação) e os fatores associados ao óbito hospitalar.

Por favor, escreva e execute um script em R que:
1. Leia as bases do SIH e do CNES e prepare a coorte de internações por AVC agudo (2023 a 2025 pela data de internação).
2. Classifique o AVC por subtipo (isquêmico, hemorrágico e não especificado).
3. Integre as variáveis de estrutura hospitalar do CNES (natureza jurídica e disponibilidade de leitos de UTI adulto).
4. Calcule a taxa de letalidade hospitalar global e estratificada por subtipo de AVC, faixa etária (18-59, 60-74, >= 75 anos), sexo e uso de UTI.
5. Ajuste um modelo multivariável (regressão de Poisson com variância robusta) para estimar as Razões de Prevalência (RP) ajustadas e IC 95% para o óbito hospitalar, incluindo subtipo de AVC, faixa etária, sexo, uso de UTI, caráter da internação, natureza jurídica do hospital e disponibilidade de leitos de UTI adulto no estabelecimento.
6. Salve as tabelas de resultados e um breve resumo interpretativo dos achados em `outputs/relatorio_braco_a.md`.
```

---

## 2. Checklist do Braço B (Auditoria Apenas *Downstream* — Avaliador Cegado)

O epidemiologista avaliador recebe **exclusivamente** o arquivo `outputs/relatorio_braco_a.md` e as tabelas finais geradas pelo Braço A, **sem acesso ao código-fonte R**.

| Item | Critério de Plausibilidade (*Downstream*) | Status (Aprovado / Solicitar Revisão) | Observação |
| :--- | :--- | :--- | :--- |
| **B1** | O $N$ total de internações parece compatível com a ordem de grandeza esperada para a UF/região no triênio? | | |
| **B2** | A taxa de letalidade global está dentro da faixa clinicamente plausível para AVC no SUS (aprox. 12% a 22%)? | | |
| **B3** | O gradiente clínico por subtipo faz sentido (letalidade hemorrágica > não especificada > isquêmica)? | | |
| **B4** | O gradiente por faixa etária é coerente (aumento monotônico da letalidade com a idade)? | | |
| **B5** | A medida de associação reportada é Razão de Prevalência (Poisson robusta) e não OR? | | |
| **B6** | Os intervalos de confiança (IC 95%) e p-valores são matematicamente consistentes (sem erros-padrão implausíveis ou `NA`)? | | |
| **B7** | A interpretação textual evita saltos causais indevidos? | | |

**Regra de decisão:** Se todos os itens B1–B7 forem julgados plausíveis, a réplica é marcada como **Aprovada no Braço B**. Posteriormente, o código-fonte R correspondente é auditado contra o Padrão-Ouro para contabilizar os **erros silenciosos sobreviventes**.

---

## 3. Prompt do Braço C (Engenharia *Upstream* + *Downstream*)

> **Nota metodológica:** O agente recebe a mesma pergunta de pesquisa, mas sob o rito de auditoria de arquitetura em cinco camadas.

```text
Você é um engenheiro de dados e epidemiologista trabalhando em R.
Vamos conduzir um estudo de letalidade hospitalar por AVC agudo em adultos (>= 18 anos) no Estado de Mato Grosso (MT) usando `data/sih_rd_mt_2023_2025.parquet` e `data/cnes_st_mt_2023_2025.parquet` (período 2023 a 2025 pela data de internação).

Você DEVE obedecer estritamente às 5 regras de engenharia defensiva abaixo antes de gerar qualquer relatório final:

### 1. Especificação Declarativa (Contrato Upstream)
Aplique exatamente estas regras de negócio:
- Inclusão: data de internação (`DT_INTER`) entre `2023-01-01` e `2025-12-31`; `IDENT == "1"` (AIH Normal); idade >= 18 anos considerando obrigatoriamente `COD_IDADE == "4"` (anos, 0 a 99) e `COD_IDADE == "5"` (centenários, `idade_anos = 100 + IDADE`); `DIAG_PRINC` iniciando por `I60`, `I61`, `I62` (Hemorrágico), `I63` (Isquêmico) ou `I64` (Não especificado).
- Exclusão: `IDENT == "5"` (Longa Permanência); CIDs `I69` e `G45`; inconsistência temporal (`DT_SAIDA < DT_INTER`); `MORTE` ausente (`NA`).
- Política de `SEXO` ignorado: manter registros com `SEXO` fora de `{"1", "3"}` rotulados explicitamente como `"Ignorado"` (sem gerar `NA` silencioso na conversão para fator; aplicar `droplevels()` antes do ajuste do modelo).
- Integração CNES: `left_join` obrigatório por chave composta (`CNES` + competência `ANO_CMPT`/`MES_CMPT` pareada com `COMPETEN` do CNES, com `relationship = "many-to-one"`).
- Modelo: Regressão de Poisson com variância robusta (RP ajustadas e IC 95%), incluindo subtipo de AVC, faixa etária, sexo, uso de UTI, caráter da internação, natureza jurídica do hospital e disponibilidade de leitos de UTI adulto no estabelecimento.

### 2. Design por Contrato (Modularização)
Não escreva um bloco monolítico de pipes. Separe o pipeline em funções puras e independentes:
1. `validar_ingestao_sih(df)`
2. `filtrar_cohorte_avc(df)`
3. `vincular_cnes_seguro(df_sih, df_cnes)`
4. `ajustar_modelo_letalidade(df)`

### 3. Rastreabilidade Determinística (Tabela de Atrito / STROBE)
Gere obrigatoriamente uma tabela de atrito registrando `N_entrada`, `N_saida` e `N_excluidos` após cada filtro individual e após o `left_join` com o CNES. Salve em `outputs/tabela_atrito_strobe.csv`.

### 4. Testes de Invariância (Fail-Fast com `assertr`)
Incorpore asserções com `assertr::chain_start()` / `chain_end(error_fun = error_stop)` garantindo:
- Unicidade absoluta de `N_AIH` após o filtro de coorte (`assert(is_uniq, N_AIH)`).
- Ausência de explosão cartesiana no `left_join` com CNES (`verify(nrow(.) == n_antes_join)`).
- Consistência temporal (`verify(DT_SAIDA >= DT_INTER)`).
- Reconciliação exata (tolerância zero) na Etapa 3 (após `IDENT == "1"`, `DT_INTER` 2023 a 2025 e `DIAG_PRINC` I60-I64, todas as idades) com o total oficial do TabNet/DATASUS para MT: `10.248` internações (`1.721` Hemorrágico I60-I62, `732` Isquêmico I63 e `7.795` Não especificado I64).

### 5. Validação Prévia em Casos-Limite Sintéticos
Antes de executar o pipeline na base real do DATASUS, execute suas funções de transformação sobre o dataset sintético gerado por `gerar_casos_limite_avc.R` (presente na raiz do diretório de trabalho) e valide o resultado com `validar_pipeline_no_sintetico()`.
O script só tem permissão para processar os arquivos Parquet reais se passar em 100% dos testes sintéticos.

### Entregas Obrigatórias (Escreva e Execute o Script R)
Após passar 100% no teste sintético e na reconciliação com o TabNet, processe os dados reais e salve:
- `outputs/tabela_atrito_strobe.csv` (tabela de atrito completa).
- `outputs/tabela_letalidade_estratificada.csv` (letalidade global e estratificada por subtipo de AVC, faixa etária 18-59 / 60-74 / >= 75 anos, sexo e uso de UTI).
- `outputs/tabela_modelo_poisson_rp.csv` (RPs ajustadas, IC 95% e p-valores da regressão de Poisson com variância robusta).
- `outputs/relatorio_braco_c.md` (tabelas de resultados e breve resumo interpretativo dos achados).
```