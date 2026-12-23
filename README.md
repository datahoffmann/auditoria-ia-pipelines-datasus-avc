# Auditoria Upstream vs. Downstream de Agentes de IA em Pipelines Epidemiológicos em R (DATASUS)

Repositório oficial de reprodutibilidade e ciência aberta do estudo experimental controlado:

> **Auditoria upstream versus downstream de agentes de inteligência artificial em pipelines epidemiológicos em R com dados do DATASUS: estudo experimental controlado sobre letalidade hospitalar por acidente vascular cerebral em Mato Grosso (2023 a 2025)**
>
> **Autor:** Hugo Dias Hoffmann-Santos (Curso de Medicina, UNIVAG Centro Universitário, Várzea Grande, MT, Brasil) | ORCID: [0000-0001-9612-9164](https://orcid.org/0000-0001-9612-9164) | E-mail: hugo.santos@univag.edu.br

---

## Visão Geral

Este estudo compara três regimes de governança para a geração autônoma de pipelines analíticos em R por agentes baseados em grandes modelos de linguagem (Gemini 4 Neon e Gemini 4 Hydrogen; `k = 5` réplicas independentes por modelo em cada braço agêntico, totalizando 20 sessões isoladas via CLI):

- **Braço A (Agente Livre):** execução autônoma a partir de prompt epidemiológico realista e dos microdados brutos (`SIH-RD` e `CNES-ST`, Mato Grosso, 2023 a 2025).
- **Braço B (Triagem Cegada Downstream):** avaliação anonimizada (`CASO_01` a `CASO_10`) apenas dos relatórios Markdown e tabelas CSV do Braço A (sem acesso aos scripts R) por meio de checklist formal (`B1` a `B7`).
- **Braço C (Engenharia Upstream + Downstream):** execução guiada por arquitetura defensiva em cinco camadas (contrato declarativo, funções puras, tabela de atrito STROBE, travas *fail-fast* com reconciliação TabNet de tolerância zero e aprovação prévia em 100% do dataset sintético de casos-limite).

Os resultados distinguem **Nível 1** (validade semântica do contrato frente ao dicionário real da base) e **Nível 2** (fidelidade determinística de implementação e blindagem defensiva), contrastando todas as 20 réplicas frente ao **Padrão-Ouro v1** (contrato original) e ao **Padrão-Ouro v2b** (dicionário corrigido).

---

## Estrutura do Repositório

```text
.
├── protocolo.md                       # Protocolo experimental completo
├── prompts.md                         # Prompts oficiais congelados dos Braços A e C
├── DESCRIPTION                        # Metadados do projeto R
├── renv.lock                          # Dependências R travadas (R 4.6.2)
├── dados/
│   ├── checksums_sha256.txt           # Hashes SHA-256 dos Parquets brutos (SIH-RD e CNES-ST)
│   ├── manifesto_ingestao_sha256.csv  # Metadados de ingestão (740.559 SIH-RD; 341.499 CNES-ST)
│   └── tabnet/                        # Exportações oficiais do TabNet/DATASUS (Etapa 3 = 10.248)
├── scripts/
│   ├── 01_ingerir_dados_datasus.R     # Ingestão via microdatasus + Parquet + SHA-256
│   ├── gerar_casos_limite_avc.R       # Harness sintético com 14 casos-limite e gabarito
│   ├── pipeline_padrao_ouro_avc.R     # Pipeline Padrão-Ouro v1 (cinco camadas)
│   ├── 02_executar_braco_a_agy.sh     # Runner isolado (CLI headless) do Braço A
│   ├── 03_preparar_pacote_cegado_braco_b.R # Anonimização e embaralhamento determinístico (Braço B)
│   ├── 04_executar_braco_c_agy.sh     # Runner isolado (CLI headless) do Braço C
│   ├── 06_sensibilidade_padrao_ouro_v2.R # 7 cenários (v1, v2a, v2b, efeito total, sensibilidades) + diagnósticos semânticos
│   ├── 05_auditar_e_comparar_bracos.R # Auditoria estática funcional e comparação v1 vs. v2b
│   ├── 07_gerar_figuras_publicacao.R  # Figuras 300 DPI em formato retrato (zero hardcoding)
│   └── 08_gerar_manuscrito_docx.py    # Gerador sincronizado do manuscrito (.docx e .md)
├── experimento/
│   ├── braco_A/                       # 10 réplicas (scripts R, outputs, metadados e stream_bruto.ndjson)
│   ├── braco_B/pacote_cegado/         # Dossiês cegados CASO_01 a CASO_10 + checklist_avaliacao_braco_b.csv
│   └── braco_C/                       # 10 réplicas (scripts R, outputs, metadados e stream_bruto.ndjson)
└── resultados/
    ├── padrao_ouro/                   # Tabela de atrito STROBE, descritivas e modelos v1
    ├── analise_comparativa/           # Tabelas consolidadas das 20 réplicas, sensibilidades e tempos
    ├── figuras/                       # Figuras finais em alta resolução (300 DPI)
    ├── chave_cegamento_braco_b_NAO_ABRIR_ANTES.csv # Chave determinística de quebra de cegamento
    ├── manuscrito_preprint_auditoria_ia_avc_datasus.md
    └── manuscrito_preprint_auditoria_ia_avc_datasus.docx
```

> **Nota sobre privacidade e tamanho de arquivos:** os arquivos binários `dados/*.parquet` (27 MB no total) não são versionados diretamente no Git, mas podem ser reconstruídos integralmente via `scripts/01_ingerir_dados_datasus.R` (e verificados contra `dados/checksums_sha256.txt`) ou baixados no pacote de Release/Zenodo. Logs técnicos internos do servidor local CLI (`cli_tecnico.log` e `stderr.log`) são omitidos via `.gitignore` para evitar exposição de metadados pessoais de ambiente, preservando-se os transcripts de execução (`stream_bruto.ndjson`), metadados temporais (`metadados_execucao.csv`), scripts R e tabelas finais de todas as 20 réplicas.

---

## Como Reproduzir

### 1. Restaurar o ambiente R

```r
# Requer R 4.6.x e pacote renv
renv::restore()
```

### 2. Obter e validar os microdados do DATASUS

```bash
Rscript scripts/01_ingerir_dados_datasus.R
(cd dados && sha256sum -c checksums_sha256.txt)
```

### 3. Reexecutar todas as análises, figuras e manuscrito (Zero Hardcoding)

```bash
# 1. Sensibilidades do Padrão-Ouro (7 cenários), tabela basal e diagnósticos semânticos
Rscript scripts/06_sensibilidade_padrao_ouro_v2.R

# 2. Auditoria comparativa das 20 réplicas frente a Ouro v1 e Ouro v2b
Rscript scripts/05_auditar_e_comparar_bracos.R

# 3. Figuras de publicação (300 DPI, formato retrato)
Rscript scripts/07_gerar_figuras_publicacao.R

# 4. Manuscrito sincronizado (.docx e .md; requer Python 3 + pandas + python-docx)
python3 scripts/08_gerar_manuscrito_docx.py
```

---

## Principais Resultados Resumidos

- **Coorte de referência (SIH-RD + CNES-ST MT, 2023 a 2025):** `10.170` internações adultas (`>= 18` anos, incluindo `16` centenários) em `96` hospitais, `1.290` óbitos (letalidade global de `12,68%`; reconciliação TabNet exata na Etapa 3: `10.248`).
- **Triagem downstream (Braço B):** `7/10` (`70%`) réplicas livres aprovadas; entre elas, `7/7` omitiram checagem `DT_SAIDA >= DT_INTER` e trava nativa `relationship = "many-to-one"` (embora `7/7` adotassem controles funcionais equivalentes no CNES), e a RR ajustada de hospital privado oscilou de `0,66` (`p = 0,030`) a `1,07` (`p = 0,781`).
- **Engenharia upstream (Braço C):** `10/10` convergiram nas RRs pontuais ao Padrão-Ouro v1 e reduziram o tempo de inferência do agente em `38,5%` (`Wilcoxon p = 0,002`), mas `10/10` divergiram em significância frente ao Padrão-Ouro v2b (contra `2/7` entre as aprovadas no Braço B) devido ao erro imposto no harness sintético (`QTLEIT34`) e à lacuna de subespecificação contratual (`NAT_JUR == "2011"`).

---

## Como Citar

```bibtex
@misc{hoffmannsantos2026auditoria,
  author       = {Hoffmann-Santos, Hugo Dias},
  title        = {Auditoria upstream versus downstream de agentes de inteligência artificial em pipelines epidemiológicos em R com dados do DATASUS: estudo experimental controlado sobre letalidade hospitalar por acidente vascular cerebral em Mato Grosso (2023 a 2025)},
  year         = {2026},
  howpublished = {Preprint e repositório de ciência aberta},
  url          = {https://github.com/datahoffmann/auditoria-ia-pipelines-datasus-avc}
}
```
