# Protocolo Metodológico: Auditoria *Upstream* vs. *Downstream* de Agentes de IA em Estudos Epidemiológicos com Dados do DATASUS

## 1. Delineamento do Estudo
Estudo metodológico experimental (benchmarking computacional controlado) aninhado a uma coorte hospitalar retrospectiva baseada em dados secundários públicos do Sistema Único de Saúde (SUS). O experimento compara a acurácia epidemiológica e a integridade estatística de pipelines analíticos em R gerados por agentes de Inteligência Artificial sob três regimes de governança (Braços A, B e C), contrastados contra um Padrão-Ouro auditado manualmente.

---

## 2. Fonte de Dados e População de Referência (Padrão-Ouro)

### Fontes de dados
* **SIH/DATASUS (arquivos RD — Reduzida):** microdados de Autorizações de Internação Hospitalar (AIH) aprovadas.
* **CNES/DATASUS (arquivos ST — Estabelecimentos):** cadastro mensal de estabelecimentos de saúde para obtenção de variáveis estruturais (porte, esfera administrativa e disponibilidade de leitos de UTI).

### Recorte temporal e geográfico
* **Período:** 2023 a 2025 pela **data de internação (`DT_INTER` de `2023-01-01` a `2025-12-31`)**, extraído de competências de processamento fechadas documentadas no manifesto de ingestão (mesma janela de "Períodos disponíveis" usada na reconciliação com o TabNet).
* **Abrangência:** Estado de Mato Grosso (`MT`), facilitando a reconciliação exata (tolerância zero) com o TabNet e viabilizando múltiplas réplicas independentes dos braços experimentais.

### Critérios de inclusão
1. Internações de pacientes adultos (idade $\ge 18$ anos na data da internação).
2. AIHs do tipo Normal (`IDENT == "1"`).
3. Diagnóstico principal (`DIAG_PRINC`) compatível com Acidente Vascular Cerebral (AVC) agudo segundo a CID-10:
   * AVC hemorrágico: `I60` (hemorragia subaracnoidea), `I61` (hemorragia intracerebral) e `I62` (outras hemorragias intracranianas não traumáticas).
   * AVC isquêmico: `I63` (infarto cerebral).
   * AVC não especificado: `I64` (AVC não especificado como hemorrágico ou isquêmico).

### Critérios de exclusão
1. AIHs de Longa Permanência (`IDENT == "5"`), para evitar dupla contagem de internações no denominador.
2. Diagnósticos de sequelas de doenças cerebrovasculares (`I69`) ou ataque isquêmico transitório (`G45`).
3. Registros com inconsistência temporal física (`DT_SAIDA < DT_INTER`) ou ausência de informação no desfecho (`MORTE` ausente).
4. **Análise de sensibilidade para transferências:** internações encerradas por transferência inter-hospitalar (identificadas pela variável `COBRANCA`) serão mantidas na análise principal com ajuste ou avaliadas em análise de sensibilidade por exclusão, dado o risco de subestimação da letalidade em hospitais de menor complexidade.

---

## 3. Variáveis do Estudo (SIH e CNES)

| Papel | Variável (DATASUS) | Sistema | Categorização / Definição | Risco típico de erro silencioso pelo agente |
| :--- | :--- | :--- | :--- | :--- |
| **Desfecho** | `MORTE` | SIH | Binária (`0` = Alta/Sobrevivência; `1` = Óbito hospitalar). | Tratar `MORTE` como caractere ou incluir categorias inválidas sem validar domínio. |
| **Chave primária** | `N_AIH` | SIH | Identificador único da AIH (deve ser único após filtro `IDENT == "1"`). | Assumir unicidade sem filtrar `IDENT == "5"`, inflando o denominador. |
| **Chave de ligação** | `CNES`, `ANO_CMPT`, `MES_CMPT` | SIH + CNES | Chave composta para pareamento mensal com a competência (`COMPETEN`) do CNES. | Executar `left_join` apenas por `CNES`, gerando explosão cartesiana (multiplicação de AIHs). |
| **Exposição principal** | `DIAG_PRINC` | SIH | Subtipo de AVC: Isquêmico (`I63`), Hemorrágico (`I60–I62`), Não especificado (`I64`). | Agrupar `I69` (sequela) ou `G45` (AIT) no denominador, diluindo a letalidade. |
| **Covariáveis clínicas** | `IDADE`, `SEXO`, `UTI_MES_TO`, `CAR_INT` | SIH | Faixa etária (18–59, 60–74, $\ge 75$), sexo, uso de UTI (`UTI_MES_TO > 0`), caráter da internação (eletiva vs. urgência). | Ignorar o campo `COD_IDADE` (`"2"` dias, `"3"` meses, `"4"` anos 0 a 99, `"5"` centenários `100 + IDADE`) ao filtrar adultos e construir faixas etárias. |
| **Covariáveis estruturais** | `NAT_JUR`, `QTLEITP1`/`QTLEIT34` (ou porte) | CNES | Natureza jurídica (público, filantrópico, privado) e disponibilidade de leitos de UTI adulto no estabelecimento. | Utilizar o cadastro CNES de uma única competência fixa para toda a série histórica. |

---

## 4. Desenho Experimental dos 3 Braços

Para evitar o viés de espantalho (*strawman*), todos os braços recebem a mesma pergunta de pesquisa epidemiológica, os mesmos arquivos Parquet brutos e o mesmo ambiente R. Para controlar a natureza estocástica dos LLMs, cada braço agêntico será executado em **$k = 5$ réplicas independentes** (sessões limpas, sem memória entre execuções), utilizando um ou mais modelos de fronteira (com versão e parâmetros de temperatura documentados).

### Referência: Padrão-Ouro (*Gold Standard*)
* Pipeline em R desenvolvido e auditado manualmente pelo pesquisador principal, com dupla checagem de regras de negócio e reconciliação exata (tolerância zero) dos totais de internações e óbitos com o TabNet/DATASUS.

### Braço A: Agente Livre (Sem Controle)
* **Protocolo:** O agente recebe um prompt realista e tecnicamente competente (descrevendo a pergunta de pesquisa, as bases disponíveis e as variáveis de ajuste esperadas), sem imposição de arquitetura defensiva ou contrato formal.
* **Execução:** O código R gerado é executado diretamente até a produção das tabelas e modelos finais, sem intervenção humana.
* **O que mede:** Taxa basal de falhas (erros de execução, desvios de definição de caso, erros de cardinalidade e viés bruto nas estimativas).

### Braço B: Auditoria Apenas *Downstream*
* **Protocolo:** Os resultados gerados no Braço A (tabelas descritivas, taxa de letalidade, tabela de regressão e texto interpretativo) são submetidos a um epidemiologista **cegado para o código-fonte R**.
* **Execução:** O avaliador aplica um checklist formal de plausibilidade clínica, estatística e epidemiológica apenas sobre o relatório final. Se identificar anomalias visíveis (ex.: letalidade implausível, categorias invertidas, erro de modelo), solicita correção ao agente. Se os números forem epidemiologicamente plausíveis, o relatório é aprovado.
* **O que mede:** O ponto cego da revisão tradicional — a proporção de erros silenciosos de código que sobrevivem à auditoria de especialistas quando apenas o output é inspecionado.

### Braço C: Engenharia *Upstream* + *Downstream*
* **Protocolo:** O mesmo agente opera sob o rito de auditoria de arquitetura em cinco camadas:
  1. **Especificação declarativa:** aprovação prévia do contrato epidemiológico antes da geração de código.
  2. **Design por contrato:** obrigatoriedade de modularização (funções isoladas para ingestão, filtro, pareamento CNES e modelagem).
  3. **Tabela de atrito (STROBE):** instrumentação obrigatória do delta de linhas ($N_{in} - N_{out}$) em cada etapa.
  4. **Testes de invariância (*fail-fast*):** asserções automatizadas com `assertr` (unicidade de `N_AIH`, integridade de datas, trava contra explosão cartesiana no *join* e reconciliação automática com o total do TabNet).
  5. **Validação em casos-limite sintéticos:** o código gerado pelo agente só é liberado para a base real após passar 100% nos testes unitários de um *dataset* sintético (10 a 15 registros desenhados para quebrar regras: `IDENT == "5"`, `DT_SAIDA < DT_INTER`, `CNES` duplicado em competências distintas, `COD_IDADE` em meses).
* **O que mede:** Capacidade de interceptação prévia de erros silenciosos e grau de convergência com o Padrão-Ouro.

---

## 5. Plano de Análise

### 5.1. Análise Epidemiológica (Objeto Executado pelos Pipelines)
Como a letalidade hospitalar por AVC no SUS costuma superar 10% a 15% (evento não raro), a Razão de Chances (OR) obtida por regressão logística tende a superestimar a magnitude da associação. Portanto, o modelo de referência especificado para o Padrão-Ouro e para os braços será:
* **Descritiva:** Taxa de letalidade hospitalar bruta e estratificada por subtipo de AVC (`I60–I62`, `I63`, `I64`), faixa etária, sexo e uso de UTI.
* **Inferencial:** Regressão de Poisson com variância robusta (estimando Razões de Prevalência [RP] ajustadas e respectivos IC 95%) para avaliar os fatores associados ao óbito hospitalar por AVC.

### 5.2. Análise Metodológica (Comparação entre Braços)
Os outputs de cada réplica dos Braços A, B e C serão comparados ao Padrão-Ouro por meio de cinco métricas primárias:

1. **Divergência de denominador ($\Delta N$):**
   $$\Delta N (\%) = \frac{N_{\text{braço}} - N_{\text{ouro}}}{N_{\text{ouro}}} \times 100$$
2. **Viés na taxa de letalidade:** diferença absoluta (em pontos percentuais) e relativa (%) na letalidade global e por subtipo de AVC.
3. **Distorção nas medidas de associação (RP ajustadas):** erro percentual relativo das RPs para as covariáveis-chave (subtipo hemorrágico, idade $\ge 75$ anos, uso de UTI e natureza jurídica do hospital), registrando especificamente:
   * Alteração de significância estatística (falso positivo ou falso negativo ao nível $\alpha = 0,05$).
   * Inversão de direção do efeito.
4. **Taxa de sobrevivência de erros silenciosos:** proporção de réplicas do Braço B aprovadas na auditoria *downstream* que continham pelo menos um erro crítico de pipeline (identificado posteriormente na auditoria de código contra o Padrão-Ouro).
5. **Taxonomia de falhas:** classificação qualitativa e frequência absoluta dos erros cometidos pelos agentes (ex.: falha de `COD_IDADE`, inclusão de `IDENT == "5"`, produto cartesiano no CNES, inclusão de `I69`/`G45`, falha na especificação do modelo estatístico).

---

## 6. Aspectos Éticos e Reprodutibilidade
* **Ética:** Por utilizar exclusivamente microdados secundários de domínio público e sem identificação nominal dos indivíduos (DATASUS), o estudo é dispensado de apreciação por Comitê de Ética em Pesquisa, nos termos da Resolução CNS nº 510/2016.
* **Ciência Aberta:** Todos os artefatos serão depositados em repositório público (GitHub com arquivamento permanente via Zenodo):
  * Prompts exatos de cada braço e logs brutos das sessões dos agentes.
  * Scripts R do Padrão-Ouro e de todas as réplicas (Braços A, B e C).
  * Suíte de asserções `assertr` e o gerador do *dataset* sintético de casos-limite.
  * Arquivo `renv.lock` (controle de versões dos pacotes R) e hashes SHA-256 dos arquivos de entrada do DATASUS.