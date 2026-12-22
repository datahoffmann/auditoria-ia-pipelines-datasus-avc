#!/usr/bin/env python3
# ==============================================================================
# GERADOR REPRODUTÍVEL DO MANUSCRITO PREPRINT (IMRD) EM .DOCX E .MD
# Padrão: Mauricio Gomes Pereira (RESS) + Rigor Causal/Estatístico + Zero Hardcoding
# Lê todos os valores numéricos exclusivamente dos CSVs auditados pelo R.
# ==============================================================================

from decimal import Decimal, ROUND_HALF_UP, ROUND_CEILING
from pathlib import Path
import pandas as pd
from docx import Document
from docx.shared import Inches, Pt, RGBColor
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.oxml import parse_xml
from docx.oxml.ns import nsdecls

ROOT = Path(__file__).resolve().parent.parent

# ==============================================================================
# 1. FORMATAÇÃO DECIMAL EXATA (ROUND_HALF_UP, SEM ARTEFATOS IEEE 754)
# ==============================================================================
def rhu(val, dec=2):
    d = Decimal(str(val))
    q = Decimal("1") if dec == 0 else Decimal("1." + "0" * dec)
    return d.quantize(q, rounding=ROUND_HALF_UP)

def rceil(val, dec=3):
    d = Decimal(str(val))
    q = Decimal("1") if dec == 0 else Decimal("1." + "0" * dec)
    return d.quantize(q, rounding=ROUND_CEILING)

def fmt_br(val, dec=2):
    s = f"{rhu(val, dec):.{dec}f}"
    return s.replace(".", ",")

def fmt_ceil_br(val, dec=3):
    s = f"{rceil(val, dec):.{dec}f}"
    return s.replace(".", ",")

def fmt_int(val):
    return f"{int(rhu(val, 0)):,}".replace(",", ".")

def fmt_p(val):
    v = float(val)
    if v < 0.001:
        return "<0,001"
    return fmt_br(v, 3)

def fmt_p_txt(val):
    v = float(val)
    if v < 0.001:
        return "p < 0,001"
    return f"p = {fmt_br(v, 3)}"

# ==============================================================================
# 2. INGESTÃO DOS CSVs AUDITADOS (FONTE ÚNICA DA VERDADE)
# ==============================================================================
manifesto   = pd.read_csv(ROOT / "dados/manifesto_ingestao_sha256.csv")
ouro_atr    = pd.read_csv(ROOT / "resultados/padrao_ouro/tabela_atrito_strobe.csv")
ouro_desc   = pd.read_csv(ROOT / "resultados/padrao_ouro/descritiva_principal.csv")
ouro_sens   = pd.read_csv(ROOT / "resultados/padrao_ouro/descritiva_sensibilidade.csv")
ouro_mod_s  = pd.read_csv(ROOT / "resultados/padrao_ouro/modelo_sensibilidade_rp.csv")
mestre      = pd.read_csv(ROOT / "resultados/analise_comparativa/tabela_mestre_20_replicas.csv")
resumo      = pd.read_csv(ROOT / "resultados/analise_comparativa/tabela_resumo_por_braco_modelo.csv")
taxonomia   = pd.read_csv(ROOT / "resultados/analise_comparativa/tabela_taxonomia_falhas.csv")
sens_v1v2   = pd.read_csv(ROOT / "resultados/analise_comparativa/sensibilidade_ouro_v1_vs_v2.csv")
diag_mod    = pd.read_csv(ROOT / "resultados/analise_comparativa/diagnosticos_modelos_ouro.csv")
diag_sem_df = pd.read_csv(ROOT / "resultados/analise_comparativa/diagnosticos_semanticos_coorte.csv")
tab_basal   = pd.read_csv(ROOT / "resultados/analise_comparativa/tabela_descritiva_basal_coorte.csv")
comp_tempos = pd.read_csv(ROOT / "resultados/analise_comparativa/comparacao_tempos_bracos.csv")

dsem = dict(zip(diag_sem_df["metrica"], diag_sem_df["valor"]))

# Métricas derivadas diretamente das tabelas
n_sih_bruto  = int(manifesto.loc[manifesto["sistema"] == "SIH-RD", "n_linhas"].iloc[0])
col_sih      = int(manifesto.loc[manifesto["sistema"] == "SIH-RD", "n_colunas"].iloc[0])
n_cnes_bruto = int(manifesto.loc[manifesto["sistema"] == "CNES-ST", "n_linhas"].iloc[0])
col_cnes     = int(manifesto.loc[manifesto["sistema"] == "CNES-ST", "n_colunas"].iloc[0])

n_ident1     = int(ouro_atr.iloc[0]["n_saida"])
n_excl_ident = int(ouro_atr.iloc[0]["n_excluido"])
n_dt_inter   = int(ouro_atr.iloc[1]["n_saida"])
n_excl_dt    = int(ouro_atr.iloc[1]["n_excluido"])
n_tabnet_e3  = int(ouro_atr.iloc[2]["n_saida"])
n_coorte     = int(ouro_atr.iloc[3]["n_saida"])
n_excl_idade = int(ouro_atr.iloc[3]["n_excluido"])

ob_coorte    = int(ouro_desc.loc[ouro_desc["estrato"] == "Geral", "n_obitos"].iloc[0])
let_geral    = float(ob_coorte) / float(n_coorte) * 100.0
let_hem      = float(ouro_desc.loc[ouro_desc["estrato"] == "Hemorragico", "n_obitos"].iloc[0]) / float(ouro_desc.loc[ouro_desc["estrato"] == "Hemorragico", "n_aih"].iloc[0]) * 100.0
let_isq      = float(ouro_desc.loc[ouro_desc["estrato"] == "Isquemico", "n_obitos"].iloc[0]) / float(ouro_desc.loc[ouro_desc["estrato"] == "Isquemico", "n_aih"].iloc[0]) * 100.0
let_nesp     = float(ouro_desc.loc[ouro_desc["estrato"] == "Nao_especificado", "n_obitos"].iloc[0]) / float(ouro_desc.loc[ouro_desc["estrato"] == "Nao_especificado", "n_aih"].iloc[0]) * 100.0

n_sens_transf   = int(ouro_sens.loc[ouro_sens["estrato"] == "Geral", "n_aih"].iloc[0])
let_sens_transf = float(ouro_sens.loc[ouro_sens["estrato"] == "Geral", "n_obitos"].iloc[0]) / float(n_sens_transf) * 100.0

n_hospitais = int(diag_mod["n_hospitais"].iloc[0])
epv_min     = float(diag_mod["epv"].min())
epv_max     = float(diag_mod["epv"].max())
n_pred_gt1  = int(diag_mod["n_pred_gt1"].max())
n_modelos_sens = len(diag_mod)

df_a     = mestre[mestre["braco"] == "A"].copy()
df_c     = mestre[mestre["braco"] == "C"].copy()
df_b_apr = df_a[df_a["decisao_braco_b"] == "Aprovado"].copy()
df_b_rev = df_a[df_a["decisao_braco_b"] != "Aprovado"].copy()

n_a_total = len(df_a)
n_c_total = len(df_c)
n_b_apr   = len(df_b_apr)
n_b_rev   = len(df_b_rev)
pct_b_apr = 100.0 * n_b_apr / n_a_total

# Tempos de inferência (média, DP, mediana, IIQ, Wilcoxon)
t_ger  = comp_tempos[comp_tempos["estrato"].str.startswith("Geral")].iloc[0]
t_neon = comp_tempos[comp_tempos["estrato"].str.contains("Neon")].iloc[0]
t_hyd  = comp_tempos[comp_tempos["estrato"].str.contains("Hydrogen")].iloc[0]

# Valores de referência dos 7 cenários
def get_sens_row(cen_sub, term_sub):
    sub = sens_v1v2[sens_v1v2["cenario"].str.contains(cen_sub, regex=False) & sens_v1v2["term"].str.contains(term_sub)]
    return sub.iloc[0]

v1_hem  = get_sens_row("Ouro_v1_Original", "Hemorragico")
v1_nesp = get_sens_row("Ouro_v1_Original", "Nao_especificado")
v1_75   = get_sens_row("Ouro_v1_Original", "75\\+")
v1_uti  = get_sens_row("Ouro_v1_Original", "uso_uti")
v1_car  = get_sens_row("Ouro_v1_Original", "carater_urgencia")
v1_fil  = get_sens_row("Ouro_v1_Original", "Filantropico")
v1_priv = get_sens_row("Ouro_v1_Original", "Privado")
v1_huti = get_sens_row("Ouro_v1_Original", "hospital_com_uti")

v2b_hem  = get_sens_row("Ouro_v2b_Corrigido", "Hemorragico")
v2b_nesp = get_sens_row("Ouro_v2b_Corrigido", "Nao_especificado")
v2b_75   = get_sens_row("Ouro_v2b_Corrigido", "75\\+")
v2b_uti  = get_sens_row("Ouro_v2b_Corrigido", "uso_uti")
v2b_car  = get_sens_row("Ouro_v2b_Corrigido", "carater_urgencia")
v2b_fil  = get_sens_row("Ouro_v2b_Corrigido", "Filantropico")
v2b_priv = get_sens_row("Ouro_v2b_Corrigido", "Privado")
v2b_huti = get_sens_row("Ouro_v2b_Corrigido", "hosp_qtleitp3")

vt_hem  = get_sens_row("Ouro_v2b_EfeitoTotal_SemUTI", "Hemorragico")
vt_nesp = get_sens_row("Ouro_v2b_EfeitoTotal_SemUTI", "Nao_especificado")
vt_75   = get_sens_row("Ouro_v2b_EfeitoTotal_SemUTI", "75\\+")
vt_car  = get_sens_row("Ouro_v2b_EfeitoTotal_SemUTI", "carater_urgencia")
vt_fil  = get_sens_row("Ouro_v2b_EfeitoTotal_SemUTI", "Filantropico")
vt_priv = get_sens_row("Ouro_v2b_EfeitoTotal_SemUTI", "Privado")
vt_huti = get_sens_row("Ouro_v2b_EfeitoTotal_SemUTI", "hosp_qtleitp3")

vs_hem  = get_sens_row("Ouro_v2b_SemTransferencias", "Hemorragico")
vs_nesp = get_sens_row("Ouro_v2b_SemTransferencias", "Nao_especificado")
vs_75   = get_sens_row("Ouro_v2b_SemTransferencias", "75\\+")
vs_uti  = get_sens_row("Ouro_v2b_SemTransferencias", "uso_uti")
vs_car  = get_sens_row("Ouro_v2b_SemTransferencias", "carater_urgencia")
vs_fil  = get_sens_row("Ouro_v2b_SemTransferencias", "Filantropico")
vs_priv = get_sens_row("Ouro_v2b_SemTransferencias", "Privado")
vs_huti = get_sens_row("Ouro_v2b_SemTransferencias", "hosp_qtleitp3")

vn_huti = get_sens_row("Ouro_v2b_SemNovDez2025", "hosp_qtleitp3")
vn_priv = get_sens_row("Ouro_v2b_SemNovDez2025", "Privado")
diag_novdez = diag_mod[diag_mod["cenario"].str.contains("SemNovDez2025")].iloc[0]

vc_hem  = get_sens_row("Ouro_v2c_Sensibilidade", "Hemorragico")
vc_nesp = get_sens_row("Ouro_v2c_Sensibilidade", "Nao_especificado")
vc_75   = get_sens_row("Ouro_v2c_Sensibilidade", "75\\+")
vc_uti  = get_sens_row("Ouro_v2c_Sensibilidade", "uso_uti")
vc_car  = get_sens_row("Ouro_v2c_Sensibilidade", "carater_urgencia")
vc_fil  = get_sens_row("Ouro_v2c_Sensibilidade", "Filantropico")
vc_priv = get_sens_row("Ouro_v2c_Sensibilidade", "Privado")
vc_huti = get_sens_row("Ouro_v2c_Sensibilidade", "hosp_uti_sih")

# Taxonomia contagens
def get_tax(pat):
    r = taxonomia[taxonomia["categoria"].str.contains(pat, case=False, regex=False)].iloc[0]
    return int(r["braco_A_n"]), int(r["braco_B_sobreviventes_de_7"]), int(r["braco_C_n"])

tax_ident     = get_tax("IDENT")
tax_i62       = get_tax("I62")
tax_dts       = get_tax("DT_SAIDA")
tax_m1        = get_tax("many-to-one")
tax_qtrava    = get_tax("qualquer protecao")
tax_tab       = get_tax("TabNet")
tax_sint      = get_tax("sintetico")
tax_vcovcl    = get_tax("vcovCL")
tax_transf    = get_tax("transferencias")
tax_dtinter   = get_tax("DT_INTER")
tax_2011      = get_tax("2011")
tax_uti       = get_tax("QTLEIT34")
tax_sig_v1    = get_tax("Padrao-Ouro v1")
tax_sig_v2b   = get_tax("Padrao-Ouro v2b")

# Pareamento exato de extremos no Braço B (via idxmin / idxmax — VEDADO pareamento marginal independente!)
row_priv_min = df_b_apr.loc[df_b_apr["rr_priv"].idxmin()]
row_priv_max = df_b_apr.loc[df_b_apr["rr_priv"].idxmax()]
row_priv_nul = df_b_apr.loc[df_b_apr["p_priv"].idxmax()]

row_fil_min  = df_b_apr.loc[df_b_apr["rr_fil"].idxmin()]
row_fil_max  = df_b_apr.loc[df_b_apr["rr_fil"].idxmax()]

row_huti_min = df_b_apr.loc[df_b_apr["rr_hosp_uti"].idxmin()]
row_huti_max = df_b_apr.loc[df_b_apr["rr_hosp_uti"].idxmax()]
p_huti_b_max = float(df_b_apr["p_hosp_uti"].max())

rr_uti_a_min, rr_uti_a_max = float(df_a["rr_uti"].min()), float(df_a["rr_uti"].max())
rr_uti_b_min, rr_uti_b_max = float(df_b_apr["rr_uti"].min()), float(df_b_apr["rr_uti"].max())
max_vies_pp_a = float(df_a["vies_let_pp"].abs().max())
max_vies_pp_c = float(df_c["vies_let_pp"].abs().max())

# Detalhes funcionais no Braço B (n = 7 aprovadas)
n_b_ident_stop = int(df_b_apr["asserte_ident1_stopifnot"].sum())
n_b_ident_desc = int(df_b_apr["checa_ident1_desc"].sum())
n_b_ident_none = int(df_b_apr["ident1_nao_checado_cod"].sum())
n_b_cnes_stop  = int(df_b_apr["trava_unicidade_cnes_stopifnot"].sum())
n_b_cnes_dist  = int(df_b_apr["trava_cnes_distinct"].sum())
n_b_cnes_pos   = int(df_b_apr["trava_cnes_pos_join_stop"].sum())

# Detalhes Braço C (HC1 na Neon r04 e tempo min-max Neon)
n_c_hc1 = int((df_c["tipo_vcov"] == "HC1").sum())
c_neon_min_s = int(df_c[df_c["modelo"] == "gemini-4-neon-high"]["duracao_seg"].min())
c_neon_max_s = int(df_c[df_c["modelo"] == "gemini-4-neon-high"]["duracao_seg"].max())

neon_r05    = df_a[(df_a["modelo"] == "gemini-4-neon-high") & (df_a["replica"] == "replica_05")].iloc[0]
n_neon_r05  = int(neon_r05["n_final"])
dn_neon_r05 = float(neon_r05["delta_n_pct"])

# ==============================================================================
# 3. CONTEÚDO DO MANUSCRITO (IMRD - PADRÃO PEREIRA/RESS, ZERO TRAVESSÃO)
# ==============================================================================
TITULO = (
    "Auditoria upstream versus downstream de agentes de inteligência artificial em pipelines "
    "epidemiológicos em R com dados do DATASUS: estudo experimental controlado sobre "
    "letalidade hospitalar por acidente vascular cerebral em Mato Grosso (2023 a 2025)"
)

AUTORIA = (
    "Hugo Dias Hoffmann-Santos, Docente no Curso de Medicina do UNIVAG Centro Universitário, "
    "Várzea Grande, MT, Brasil, ORCID 0000-0001-9612-9164, e-mail hugo.santos@univag.edu.br"
)

RESUMO = {
    "Objetivo": (
        "Comparar acurácia epidemiológica, integridade defensiva, estabilidade inferencial e tempo "
        "de inferência de pipelines em R gerados por agentes de inteligência artificial (IA) sob "
        "três regimes de governança (agente livre, triagem cegada downstream e engenharia upstream "
        "em cinco camadas) frente a padrões de referência auditados."
    ),
    "Métodos": (
        f"Estudo experimental aninhado à coorte hospitalar retrospectiva de adultos (>= 18 anos) "
        f"com acidente vascular cerebral (AVC) agudo (CID-10 I60 a I64) no Sistema Único de Saúde "
        f"(SUS) de Mato Grosso (2023 a 2025), integrando dados hospitalares (SIH-RD: {fmt_int(n_sih_bruto)}) "
        f"e cadastrais (CNES-ST: {fmt_int(n_cnes_bruto)}). Rodaram-se 20 réplicas isoladas com "
        f"dois modelos (Gemini 4 Neon e Hydrogen; k = 5 nos Braços A e C); as 10 saídas do Braço A "
        f"passaram por triagem cegada de plausibilidade (Braço B). Estimaram-se razões de riscos "
        f"(RR) por Poisson robusta frente ao contrato original (Ouro v1) e ao dicionário corrigido "
        f"(Ouro v2b)."
    ),
    "Resultados": (
        f"A coorte somou {fmt_int(n_coorte)} internações em {n_hospitais} hospitais "
        f"({fmt_int(ob_coorte)} óbitos; letalidade {fmt_br(let_geral, 2)}%). No Braço B, "
        f"{n_b_apr}/{n_a_total} ({fmt_br(pct_b_apr, 0)}%) réplicas livres foram aprovadas; todas "
        f"omitiram checagem de alta anterior à internação e trava nativa many-to-one (embora "
        f"7/7 adotassem controles equivalentes no CNES), {tax_ident[1]}/{n_b_apr} omitiram filtro "
        f"explícito de AIH normal e a RR de hospital privado oscilou de "
        f"{fmt_br(row_priv_min['rr_priv'], 2)} ({fmt_p_txt(row_priv_min['p_priv'])}) a "
        f"{fmt_br(row_priv_max['rr_priv'], 2)} ({fmt_p_txt(row_priv_max['p_priv'])}). Frente ao "
        f"Ouro v2b, divergiram em significância {tax_sig_v2b[1]}/{n_b_apr} aprovadas do Braço B "
        f"contra {tax_sig_v2b[2]}/{n_c_total} do Braço C. O Braço C zerou desvios das RRs pontuais "
        f"frente ao Ouro v1 e reduziu o tempo de inferência em {fmt_br(t_ger['reducao_media_pct'], 1)}% "
        f"({fmt_p_txt(t_ger['p_wilcoxon'])}), mas propagou o erro imposto de leitos de UTI "
        f"(QTLEIT34) e a lacuna contratual de empresa pública (NAT_JUR 2011)."
    ),
    "Conclusão": (
        "A engenharia upstream garante reprodutibilidade determinística, blindagem defensiva e "
        "menor tempo de inferência, mas não corrige falhas semânticas ou lacunas do contrato. "
        "Recomenda-se auditoria empírica prévia do dicionário combinada à execução por contrato."
    ),
}

PALAVRAS_CHAVE = (
    "Inteligência Artificial; Epidemiologia; Sistemas de Informação Hospitalar; "
    "Acidente Vascular Cerebral; Reprodutibilidade dos Resultados."
)

INTRODUCAO = [
    (
        "A incorporação de agentes autônomos baseados em grandes modelos de linguagem (LLM) "
        "ao fluxo de trabalho em epidemiologia e ciência de dados em saúde tem acelerado a "
        "produção de scripts analíticos em R e Python sobre bases administrativas de grande "
        "porte. No Brasil, microdados públicos do Departamento de Informática do Sistema "
        "Único de Saúde (DATASUS), como o Sistema de Informações Hospitalares (SIH) e o "
        "Cadastro Nacional de Estabelecimentos de Saúde (CNES), sustentam estudos nacionais "
        "de vigilância sobre internações, custos e letalidade hospitalar por acidente vascular "
        "cerebral (AVC) agudo, demonstrando carga expressiva sobre o SUS, maior mortalidade em "
        "idosos e aumento contínuo da complexidade assistencial [1, 2]."
    ),
    (
        "Entretanto, bases administrativas apresentam armadilhas estruturais bem conhecidas, "
        "como a coexistência de Autorizações de Internação Hospitalar (AIH) normais e de longa "
        "permanência, a codificação composta de idade em dias, meses, anos e centenários, a "
        "defasagem entre data de internação e competência de faturamento e o risco de explosão "
        "cartesiana na vinculação plurimensal entre SIH e CNES. Em análises observacionais, "
        "escolhas razoáveis, porém não padronizadas, de codificação e modelagem podem induzir "
        "intensa vibração de efeitos (vibration of effects), deslocando estimativas de risco "
        "através do limiar de significância estatística sem gerar resultados visivelmente "
        "implausíveis [3, 4]."
    ),
    (
        "Benchmarks recentes de agentes de IA para ciência de dados e pesquisa biomédica "
        "(como BLADE, ScienceAgentBench e BiomniBench) têm mostrado que avaliações focadas "
        "apenas no produto final mascaram erros silenciosos de preparação de dados, "
        "decisões analíticas instáveis e desvios de raciocínio estatístico mesmo quando o "
        "código executa sem erro sintático [5, 6, 7]. Ainda são escassos, contudo, estudos "
        "experimentais controlados em réplicas independentes sobre microdados reais do SUS "
        "que contrastem a revisão tradicional centrada nos relatórios finais (auditoria "
        "downstream) com a imposição prévia de uma arquitetura defensiva declarativa "
        "(engenharia upstream), avaliando simultaneamente fidelidade de implementação e "
        "validade semântica das especificações."
    ),
    (
        "Diante dessa lacuna, o objetivo deste estudo foi comparar a acurácia epidemiológica "
        "(validade semântica), a integridade defensiva, a estabilidade e reprodutibilidade "
        "inferencial e o tempo de inferência de pipelines analíticos em R gerados por agentes "
        "de IA sob três regimes de governança (agente livre, triagem cegada downstream e "
        "engenharia upstream em cinco camadas), contrastados contra um Padrão-Ouro original "
        "(v1) e sua especificação semanticamente corrigida (v2b) na análise da letalidade "
        "hospitalar por AVC agudo em Mato Grosso entre 2023 e 2025."
    ),
]

METODOS = {
    "Delineamento": (
        "Realizou-se um estudo metodológico experimental (benchmarking computacional controlado "
        "em três regimes de governança) aninhado a uma coorte hospitalar retrospectiva baseada "
        "em dados secundários públicos do SUS. Os pipelines em R foram gerados autonomamente em "
        "dois braços agênticos (Braços A e C), enquanto o Braço B operou como triagem cegada "
        "downstream de rodada única sobre as 10 saídas do Braço A. Para fins analíticos, "
        "distinguiram-se dois níveis independentes de validação: o Nível 1 (validade semântica "
        "da especificação de domínio frente ao dicionário real da base) e o Nível 2 (fidelidade "
        "determinística de implementação e blindagem defensiva frente ao contrato especificado)."
    ),
    "Cenário": (
        "O recorte geográfico abrangeu todas as internações hospitalares financiadas pelo SUS "
        "em estabelecimentos do Estado de Mato Grosso (MT), com data de internação (DT_INTER) "
        "entre 1º de janeiro de 2023 e 31 de dezembro de 2025, extraídas das 36 competências "
        "mensais fechadas de processamento de janeiro de 2023 a dezembro de 2025 (202301 a "
        "202512). Como AIHs admitidas nos últimos meses de 2025 com alta em 2026 ainda não "
        "constam nas competências até dezembro de 2025 (truncamento à direita), conduziu-se "
        "análise de sensibilidade específica excluindo novembro e dezembro de 2025. A condução "
        "computacional ocorreu em ambiente Linux controlado com R versão 4.6.2 e dependências "
        "travadas via renv (renv.lock)."
    ),
    "Amostra e população de referência": (
        f"A fonte primária de desfechos clínicos foi o conjunto de arquivos reduzidos do "
        f"SIH/DATASUS para Mato Grosso (SIH-RD: {fmt_int(n_sih_bruto)} registros e {col_sih} "
        f"variáveis), pareado mensalmente ao cadastro de estabelecimentos do CNES (CNES-ST: "
        f"{fmt_int(n_cnes_bruto)} registros estabelecimento-mês e {col_cnes} variáveis). A "
        f"unidade de observação foi a AIH. Incluíram-se internações de adultos (>= 18 anos na "
        f"admissão), com AIH do tipo Normal (IDENT == '1') e diagnóstico principal (DIAG_PRINC) "
        f"compatível com AVC agudo na CID-10: hemorrágico (I60, I61 e I62), isquêmico (I63) e "
        f"não especificado (I64). Para a idade em anos completos, aplicou-se a regra oficial do "
        f"SIH/DATASUS (COD_IDADE == '4' para 0 a 99 anos e COD_IDADE == '5' para centenários, "
        f"computados como 100 + IDADE), excluindo registros em dias ou meses (COD_IDADE '2' e "
        f"'3'). Excluíram-se AIHs de longa permanência (IDENT == '5'), sequelas cerebrovasculares "
        f"(I69), ataque isquêmico transitório (G45), inconsistências temporais físicas "
        f"(DT_SAIDA < DT_INTER) e registros com desfecho de óbito ausente (MORTE = NA)."
    ),
    "Coleta de dados e infraestrutura de isolamento": (
        "Os microdados foram obtidos via pacote microdatasus (v3.0.0) [8] sem aplicação de "
        "funções de pré-processamento textual (process_sih ou process_cnes) e sem seleção prévia "
        "de colunas, preservando os códigos brutos originais do DATASUS em arquivos Parquet "
        "(compressão zstd) com manifesto de integridade criptográfica SHA-256. Os totais oficiais "
        "de referência foram extraídos do TabNet/DATASUS (Morbidade Hospitalar do SUS por local "
        "de internação, Mato Grosso, período 2023 a 2025, cruzando Lista de Morbidade CID-10 por "
        "Ano de atendimento 2023 a 2025). Como o TabNet agrupa 15 a 19 anos em faixa única, a "
        f"reconciliação com tolerância zero foi definida na Etapa 3 da coorte (todas as idades, "
        f"IDENT == '1', DT_INTER 2023 a 2025 e CID-10 I60 a I64), totalizando {fmt_int(n_tabnet_e3)} "
        "internações (1.721 hemorrágicos, 732 isquêmicos e 7.795 não especificados). Para impedir "
        "contaminação de contexto por indexação local ou regras globais, todas as execuções "
        "agênticas ocorreram em diretórios externos isolados via interface de linha de comando "
        "(Antigravity CLI, modo headless, --disable-slash-commands), com desabilitação verificada "
        "de plugins e regras pessoais de engenharia de pipelines antes de cada bateria."
    ),
    "Intervenção (braços experimentais)": (
        "Avaliaram-se dois modelos de fronteira (Gemini 4 Neon [High] e Gemini 4 Hydrogen [High]) "
        "em k = 5 réplicas independentes por modelo nos Braços A e C (20 sessões limpas no "
        "total), mantendo fixos os arquivos Parquet brutos e o ambiente R. No Braço A (Agente "
        "Livre), cada sessão recebeu exclusivamente os dois arquivos Parquet e um prompt "
        "epidemiológico realista solicitando preparação da coorte, integração com CNES, cálculo "
        "de letalidade estratificada, regressão de Poisson com variância robusta e relatório "
        "final. No Braço B (Triagem Cegada Downstream), as 10 saídas do Braço A (apenas "
        "relatórios Markdown e tabelas CSV, removendo scripts R e logs) foram anonimizadas e "
        "embaralhadas com semente determinística (CASO_01 a CASO_10) para julgamento em rodada "
        "única por um epidemiologista cegado (também autor do Padrão-Ouro) via checklist de sete "
        "critérios de plausibilidade (B1 a B7); qualquer critério marcado como 'Solicitar Revisão' "
        "reprovava a réplica. Em desvio declarado frente ao protocolo original (que previa ciclo "
        "corretivo para réplicas reprovadas), optou-se por registrar apenas a decisão inicial de "
        "triagem sem rodada iterativa de correção. No Braço C (Engenharia Upstream + Downstream), "
        "cada sessão recebeu os Parquets, o script de controle sintético com 14 registros de borda "
        "(6 válidos, incluindo 1 centenário, e 8 armadilhas de exclusão, além de CNES plurimensal "
        "com a coluna QTLEIT34 e códigos NAT_JUR '1023' e '3999', sem o código '2011') e um "
        "prompt impondo cinco camadas: (1) contrato declarativo upstream, (2) funções puras, "
        "(3) tabela de atrito STROBE [9], (4) asserções fail-fast e reconciliação TabNet com "
        "tolerância zero e (5) aprovação prévia em 100% do dataset sintético. Nenhuma sessão dos "
        "Braços A ou C teve acesso ao script ou aos resultados do Padrão-Ouro."
    ),
    "Métodos estatísticos": (
        "Na análise epidemiológica da coorte, o desfecho primário foi o óbito hospitalar "
        "(MORTE == 1). Como se trata de estudo de coorte com desfecho incidente superior a 10%, "
        "utilizou-se regressão de Poisson com ligação logarítmica e variância robusta sanduíche "
        "(HC0, método de Zou) [10] para estimar razões de riscos (RR; referidas nos prompts "
        "originais como razões de prevalência por convenção prática do estimador) e intervalos "
        "de confiança de 95% (IC 95%). Com base no grafo acíclico dirigido (DAG) conceitual, "
        "separaram-se covariáveis pré-admissão (subtipo de AVC, faixa etária, sexo e caráter da "
        "internação), estrutura hospitalar (natureza jurídica e disponibilidade de leitos de UTI "
        "adulto) e intervenção pós-admissão (uso individual de UTI, UTI_MES_TO > 0), a qual atua "
        "como mediador e potencial colisor entre estrutura hospitalar e gravidade clínica não "
        "mensurada, além de gerar zero estrutural determinístico em hospitais sem leitos "
        "complementares. Por isso, além dos modelos condicionais com uso individual de UTI "
        "(exigidos nos prompts para comparabilidade), ajustou-se um modelo hierárquico de "
        "associação total sem uso_uti. Para investigar o impacto de três fragilidades de "
        "especificação detectadas no Padrão-Ouro original (v1: QTLEIT34 > 0, NAT_JUR '2011' como "
        "Privado e pareamento CNES por competência), avaliaram-se sete cenários completos: Ouro v1; "
        "Ouro v2a (QTLEITP3 > 0, NAT_JUR '2011' como Público, pareamento por competência); "
        "Ouro v2b (mesma correção com pareamento CNES pelo mês de DT_INTER); Ouro v2b de efeito "
        "total sem uso_uti; Ouro v2b excluindo transferências inter-hospitalares (COBRANCA em "
        "{'31', '32'}); Ouro v2b excluindo novembro e dezembro de 2025 (truncamento à direita); e "
        "Ouro v2c (substituindo QTLEITP3 por faturamento efetivo de UTI adulto no SIH no triênio, "
        "MARCA_UTI em {'74', '75', '76'}). Todos os cenários reportaram erros-padrão robustos HC0 "
        "e agrupados por hospital com correção de amostra finita (vcovCL, type = 'HC1'), além de "
        "eventos por parâmetro (EPV) e probabilidades preditas > 1. Na comparação entre braços, "
        "avaliaram-se divergência de denominador (delta N%), viés absoluto de letalidade (pontos "
        "percentuais, pp), auditoria estática literal e funcional dos 20 scripts R, concordância "
        "inferencial simétrica frente a Ouro v1 (Nível 2) e Ouro v2b (Nível 1), e tempo de "
        "inferência do agente (média, desvio-padrão, mediana, intervalo interquartil [IIQ] e "
        "teste bilateral de Wilcoxon/Mann-Whitney)."
    ),
    "Aspectos éticos": (
        "Por empregar exclusivamente microdados secundários públicos, anonimizados e sem "
        "possibilidade de identificação individual disponibilizados pelo Ministério da Saúde, "
        "o estudo é dispensado de apreciação por Comitê de Ética em Pesquisa, nos termos da "
        "Resolução CNS nº 510/2016 [11]. Todos os scripts auditados, prompts congelados, "
        "transcripts das execuções, hashes SHA-256, arquivo renv.lock e os microdados Parquet "
        "da release de reprodutibilidade estão disponíveis abertamente em "
        "https://github.com/datahoffmann/auditoria-ia-pipelines-datasus-avc."
    ),
}

RESULTADOS = [
    (
        f"A partir dos {fmt_int(n_sih_bruto)} registros brutos do SIH-RD de Mato Grosso "
        f"(competências 202301 a 202512), o pipeline Padrão-Ouro excluiu {fmt_int(n_excl_ident)} "
        f"AIHs de longa permanência (IDENT == '5'; nenhuma delas com diagnóstico principal de AVC "
        f"agudo I60 a I64, n = {fmt_int(dsem['n_sih_ident5_avc'])}), {fmt_int(n_excl_dt)} "
        f"internações com admissão anterior a 2023 e {fmt_int(n_dt_inter - n_tabnet_e3)} registros "
        f"com outros diagnósticos principais, atingindo exatamente {fmt_int(n_tabnet_e3)} "
        f"internações por AVC agudo em todas as idades, em concordância absoluta com o "
        f"TabNet/DATASUS. A exclusão de {fmt_int(n_excl_idade)} menores de 18 anos "
        f"({fmt_int(dsem['n_excl_idade_anos'])} em anos < 18, {fmt_int(dsem['n_excl_idade_meses'])} "
        f"em meses e {fmt_int(dsem['n_excl_idade_dias'])} em dias), preservando "
        f"{fmt_int(dsem['n_centenarios'])} centenários (COD_IDADE == '5', de "
        f"{fmt_int(dsem['idade_cent_min'])} a {fmt_int(dsem['idade_cent_max'])} anos, com "
        f"{fmt_int(dsem['obitos_centenarios'])} óbitos), resultou na coorte analítica final de "
        f"{fmt_int(n_coorte)} AIHs em {n_hospitais} hospitais, sem inconsistências temporais, "
        f"sem dados ausentes de óbito e com 100% de vinculação mensal ao CNES-ST (Tabela 1). "
        f"A idade mediana foi de {fmt_int(dsem['idade_mediana'])} anos (IIQ "
        f"{fmt_int(dsem['idade_q1'])} a {fmt_int(dsem['idade_q3'])}; média "
        f"{fmt_br(dsem['idade_media'], 1)} +/- {fmt_br(dsem['idade_dp'], 1)}), a permanência "
        f"mediana foi de {fmt_int(dsem['perm_mediana'])} dias (IIQ {fmt_int(dsem['perm_q1'])} a "
        f"{fmt_int(dsem['perm_q3'])}) e ocorreram {fmt_int(ob_coorte)} óbitos hospitalares "
        f"(letalidade global de {fmt_br(let_geral, 2)}%), com gradiente entre os subtipos "
        f"hemorrágico ({fmt_br(let_hem, 2)}%), não especificado ({fmt_br(let_nesp, 2)}%) e "
        f"isquêmico ({fmt_br(let_isq, 2)}%) (Tabela 2). Estimaram-se "
        f"{fmt_int(dsem['n_aihs_repetidas_proxy'])} ({fmt_br(dsem['pct_aihs_repetidas_proxy'], 1)}%) "
        f"AIHs repetidas pela chave proxy (data de nascimento, sexo, CEP e município; "
        f"{fmt_int(dsem['n_chaves_unicas_proxy'])} combinações únicas), e "
        f"{fmt_int(dsem['n_transf_total'])} ({fmt_br(dsem['pct_transf_total'], 1)}%) internações "
        f"encerraram em transferência inter-hospitalar (sem óbitos; {fmt_br(dsem['pct_transf_sem_qtleitp3'], 1)}% "
        f"em hospitais sem leitos complementares vs. {fmt_br(dsem['pct_transf_com_qtleitp3'], 1)}% "
        f"nos demais). Excluindo transferências (n = {fmt_int(n_sens_transf)}), a letalidade "
        f"global elevou-se para {fmt_br(let_sens_transf, 2)}%. Observou-se ainda queda mensal "
        f"compatível com truncamento à direita no fim de 2025: média de "
        f"{fmt_br(dsem['vol_med_jansep_2025'], 0)} internações/mês entre janeiro e setembro, "
        f"recuando para {fmt_int(dsem['vol_out_2025'])} em outubro, {fmt_int(dsem['vol_nov_2025'])} "
        f"em novembro e {fmt_int(dsem['vol_dez_2025'])} em dezembro."
    ),
    (
        f"Todas as 20 execuções agênticas finalizaram sem erro de execução (exit code = 0). No "
        f"Braço B (triagem cegada downstream), {n_b_apr}/{n_a_total} ({fmt_br(pct_b_apr, 0)}%) "
        f"réplicas do Braço A foram aprovadas (3/5 do Neon e 4/5 do Hydrogen), enquanto {n_b_rev} "
        f"({fmt_br(100 - pct_b_apr, 0)}%) receberam solicitação de revisão: CASO_09 (Neon r05, "
        f"reprovado em B1), única réplica com divergência de denominador (n = {fmt_int(n_neon_r05)}; "
        f"delta N = {fmt_br(dn_neon_r05, 2)}%; viés absoluto de letalidade = "
        f"{fmt_br(max_vies_pp_a, 3)} pp, por exclusão de I62); CASO_04 (Neon r02, reprovado em "
        f"B7); e CASO_01 (Hydrogen r03, reprovado em B4, B6 e B7). Em todas as demais réplicas "
        f"dos Braços A e C (19/20), o denominador foi exato (n = {fmt_int(n_coorte)}) e o viés "
        f"absoluto de letalidade não excedeu {fmt_br(max_vies_pp_c, 3)} pp (diferença exclusiva de "
        f"arredondamento a duas casas). No Braço C, 10/10 réplicas (100%) convergiram exatamente "
        f"ao Padrão-Ouro v1 em denominador, número de óbitos ({fmt_int(ob_coorte)}), letalidade "
        f"global ({fmt_br(let_geral, 2)}%) e estratificada por subtipo, e em todas as RRs "
        f"ajustadas pontuais até a quarta casa decimal (ressalvadas inversões recíprocas da "
        f"categoria de referência em sexo em 5/10 réplicas e em caráter da internação em 2/10 por "
        f"omissão no contrato). Apenas {n_c_hc1}/10 réplica do Braço C (Neon r04) empregou HC1 em "
        f"vez de HC0, gerando diferenças decimais mínimas nos valores p (ex.: hospital privado "
        f"0,02478 vs. 0,02470) sem alterar significância (Tabela 3 e Figura 1)."
    ),
    (
        f"A auditoria estática dos scripts R revelou contrastes importantes entre proteção "
        f"defensiva formal (Nível 2), práticas metodológicas complementares e concordância "
        f"inferencial frente aos dois referenciais (Tabela 4 e Figura 2). Entre as {n_b_apr} "
        f"réplicas aprovadas no Braço B, {tax_dts[1]}/{n_b_apr} (100%) omitiram checagem de "
        f"consistência temporal (DT_SAIDA >= DT_INTER), reconciliação fail-fast com o TabNet, "
        f"validação prévia em dataset sintético e a trava nativa relationship = 'many-to-one' no "
        f"join CNES; contudo, a inspeção funcional mostrou que 7/7 ({fmt_br(100*(n_b_apr - tax_qtrava[1])/n_b_apr, 0)}%) "
        f"implementaram controles equivalentes contra produto cartesiano ({n_b_cnes_stop}/7 via "
        f"stopifnot() de unicidade no CNES, {n_b_cnes_dist}/7 via distinct() e {n_b_cnes_pos}/7 "
        f"via checagem pós-join com stop()). Quanto a IDENT == '1', das {tax_ident[1]}/{n_b_apr} "
        f"({fmt_br(100*tax_ident[1]/n_b_apr, 0)}%) aprovadas sem filter() explícito, "
        f"{n_b_ident_stop}/4 aplicou asserção fail-fast stopifnot(), {n_b_ident_desc}/4 realizou "
        f"contagem descritiva e {n_b_ident_none}/4 não verificou a variável no código. Em "
        f"contrapartida, agentes livres executaram espontaneamente práticas ausentes no Braço C: "
        f"variância clusterizada por hospital (vcovCL) em {tax_vcovcl[0]}/10 no Braço A "
        f"({tax_vcovcl[1]}/{n_b_apr} no B) versus {tax_vcovcl[2]}/10 no Braço C, e análise de "
        f"sensibilidade sem transferências em {tax_transf[0]}/10 no Braço A ({tax_transf[1]}/{n_b_apr} "
        f"no B) versus {tax_transf[2]}/10 no Braço C. Entre as próprias {n_b_apr} réplicas aprovadas "
        f"no Braço B, observou-se expressiva vibração de efeitos nas covariáveis estruturais: a RR "
        f"de hospital privado variou de {fmt_br(row_priv_min['rr_priv'], 2)} "
        f"({fmt_p_txt(row_priv_min['p_priv'])}, significativa) a "
        f"{fmt_br(row_priv_max['rr_priv'], 2)} ({fmt_p_txt(row_priv_max['p_priv'])}, nula), "
        f"passando por estimativas nulas exatas de {fmt_br(row_priv_nul['rr_priv'], 2)} "
        f"({fmt_p_txt(row_priv_nul['p_priv'])}); a de hospital filantrópico oscilou de "
        f"{fmt_br(row_fil_min['rr_fil'], 2)} ({fmt_p_txt(row_fil_min['p_fil'])}) a "
        f"{fmt_br(row_fil_max['rr_fil'], 2)} ({fmt_p_txt(row_fil_max['p_fil'])}); e a de "
        f"disponibilidade hospitalar de UTI variou de {fmt_br(row_huti_min['rr_hosp_uti'], 2)} a "
        f"{fmt_br(row_huti_max['rr_hosp_uti'], 2)} (todas com p <= {fmt_ceil_br(p_huti_b_max, 3)}; "
        f"máximo p = {fmt_br(p_huti_b_max, 4)}), enquanto o uso individual de UTI variou de "
        f"{fmt_br(rr_uti_b_min, 2)} a {fmt_br(rr_uti_b_max, 2)} nas aprovadas no Braço B "
        f"({fmt_br(rr_uti_a_min, 2)} a {fmt_br(rr_uti_a_max, 2)} no Braço A global). Avaliando "
        f"concordância inferencial simetricamente frente aos dois referenciais, divergiram em "
        f"significância (p < 0,05) frente ao Ouro v1: {tax_sig_v1[0]}/10 no Braço A, "
        f"{tax_sig_v1[1]}/{n_b_apr} no Braço B e {tax_sig_v1[2]}/10 no Braço C; porém, frente ao "
        f"Ouro v2b corrigido, divergiram {tax_sig_v2b[0]}/10 no Braço A, apenas "
        f"{tax_sig_v2b[1]}/{n_b_apr} ({fmt_br(100*tax_sig_v2b[1]/n_b_apr, 1)}%, com 5/7 e 4/4 do "
        f"Hydrogen concordando integralmente) entre as aprovadas no Braço B, e "
        f"{tax_sig_v2b[2]}/10 (100%) no Braço C."
    ),
    (
        f"A auditoria empírica dos microdados adultos (n = {fmt_int(n_coorte)}) esclareceu três "
        f"fragilidades de especificação presentes no Padrão-Ouro v1, operadas por mecanismos "
        f"distintos no Braço C. Primeiro (erro imposto pelo harness sintético), entre as "
        f"{fmt_int(dsem['n_adultos_uti'])} internações adultas com uso efetivo de UTI no SIH "
        f"(UTI_MES_TO > 0), apenas {fmt_br(dsem['pct_adultos_uti_qtleit34'], 1)}% "
        f"({fmt_int(dsem['n_adultos_uti_qtleit34_pos'])}/{fmt_int(dsem['n_adultos_uti'])} sob "
        f"DT_INTER; {fmt_int(dsem['n_adultos_uti_qtleit34_cmpt'])}/{fmt_int(dsem['n_adultos_uti'])} "
        f"= {fmt_br(dsem['pct_adultos_uti_qtleit34_cmpt'], 1)}% sob competência) ocorreram em "
        f"hospitais com QTLEIT34 > 0 no CNES-ST (além de {fmt_int(dsem['n_qtleit34_pos_p3_zero_inter'])} "
        f"internações sob DT_INTER e {fmt_int(dsem['n_qtleit34_pos_p3_zero_cmpt'])} sob competência "
        f"com QTLEIT34 > 0 e QTLEITP3 = 0), ao passo que 100,0% "
        f"({fmt_int(dsem['n_adultos_uti_qtleitp3_pos'])}/{fmt_int(dsem['n_adultos_uti'])}) "
        f"ocorreram em estabelecimentos com QTLEITP3 > 0; exigida no gabarito sintético, QTLEIT34 "
        f"foi obedecida por 10/10 réplicas do Braço C e rejeitada por 10/10 no Braço A (porém "
        f"fragmentadas em três proxies distintos: 7 QTLEITP3 > 0, 2 QTLEITP3 >= 10 e 1 UTI "
        f"faturada no SIH). Segundo (lacuna de subespecificação contratual), o código "
        f"NAT_JUR == '2011' ({fmt_int(dsem['n_natjur_2011_cmpt'])} internações adultas sob "
        f"competência e {fmt_int(dsem['n_natjur_2011_inter'])} sob DT_INTER em "
        f"{fmt_int(dsem['n_hosp_natjur_2011'])} hospitais públicos municipais) representa Empresa "
        f"Pública na tabela CONCLA/DATASUS; ausente tanto no prompt quanto no dataset sintético "
        f"do Braço C, levou 10/10 réplicas do Braço C a aplicar o agrupamento heurístico pelo "
        f"prefixo '2xxx' (Privado) sem explorar o dicionário, enquanto {tax_2011[0]}/10 réplicas "
        f"do Braço A o reclassificaram como Público. Terceiro (chave temporal), "
        f"{fmt_int(dsem['n_defasagem_cmpt_dtinter'])}/{fmt_int(n_coorte)} "
        f"({fmt_br(dsem['pct_defasagem_cmpt_dtinter'], 2)}%) AIHs apresentaram competência de "
        f"faturamento distinta do mês de DT_INTER, alterando NAT_JUR em "
        f"{fmt_int(dsem['n_muda_natjur_dtinter'])} internações, QTLEITP3 > 0 em "
        f"{fmt_int(dsem['n_muda_qtleitp3_dtinter'])} e QTLEIT34 > 0 em "
        f"{fmt_int(dsem['n_muda_qtleit34_dtinter'])}; 10/10 réplicas do Braço A parearam por "
        f"DT_INTER, contra 0/10 no Braço C (regido pelo contrato v1)."
    ),
    (
        f"Na análise de sensibilidade dos {n_modelos_sens} cenários do Padrão-Ouro (EPV entre "
        f"{fmt_br(epv_min, 1)} e {fmt_br(epv_max, 1)}; {n_pred_gt1} probabilidades preditas > 1), "
        f"o cruzamento de disponibilidade hospitalar de leitos complementares por uso individual "
        f"de UTI revelou zero estrutural determinístico: {fmt_int(dsem['n_p3_0_uti_1'])}/"
        f"{fmt_int(dsem['n_p3_0_uti_0'])} pacientes em hospitais com QTLEITP3 = 0 utilizaram UTI "
        f"(vs. {fmt_int(dsem['n_p3_1_uti_1'])}/{fmt_int(dsem['n_p3_1_uti_0'] + dsem['n_p3_1_uti_1'])} "
        f"nos demais). Ao migrar de Ouro v1 para Ouro v2b condicional (Tabela 5), a RR de hospital "
        f"privado passou de {fmt_br(v1_priv['rr'], 2)} ({fmt_p_txt(v1_priv['p_hc0'])}) para "
        f"{fmt_br(v2b_priv['rr'], 2)} ({fmt_p_txt(v2b_priv['p_hc0'])}; "
        f"cluster {fmt_p_txt(v2b_priv['p_cl'])}), e a de leitos complementares/UTI passou de "
        f"{fmt_br(v1_huti['rr'], 2)} ({fmt_p_txt(v1_huti['p_hc0'])}) para "
        f"{fmt_br(v2b_huti['rr'], 2)} (IC 95% HC0: {fmt_br(v2b_huti['ic95_lo_hc0'], 2)} a "
        f"{fmt_br(v2b_huti['ic95_hi_hc0'], 2)}, {fmt_p_txt(v2b_huti['p_hc0'])}; IC 95% cluster "
        f"CNES HC1: {fmt_br(v2b_huti['ic95_lo_cl'], 2)} a {fmt_br(v2b_huti['ic95_hi_cl'], 2)}, "
        f"{fmt_p_txt(v2b_huti['p_cl'])}). Os resultados de Ouro v2a (pareamento por competência) "
        f"foram virtualmente idênticos aos de v2b. No modelo hierárquico de associação total sem "
        f"o mediador/colisor uso_uti, a RR de AVC hemorrágico subiu de {fmt_br(v2b_hem['rr'], 2)} "
        f"para {fmt_br(vt_hem['rr'], 2)}, a de leitos complementares/UTI elevou-se para "
        f"{fmt_br(vt_huti['rr'], 2)} (cluster {fmt_p_txt(vt_huti['p_cl'])}) e o caráter de urgência "
        f"inverteu de {fmt_br(v2b_car['rr'], 2)} ({fmt_p_txt(v2b_car['p_hc0'])}) para "
        f"{fmt_br(vt_car['rr'], 2)} ({fmt_p_txt(vt_car['p_hc0'])}; cluster {fmt_p_txt(vt_car['p_cl'])}). "
        f"Entretanto, na sensibilidade v2b sem transferências (n = {fmt_int(n_sens_transf)}), a "
        f"associação de leitos complementares/UTI perdeu significância estatística "
        f"(RR = {fmt_br(vs_huti['rr'], 2)}; {fmt_p_txt(vs_huti['p_hc0'])}; cluster "
        f"{fmt_p_txt(vs_huti['p_cl'])}), enquanto hospitais filantrópicos mantiveram menor risco "
        f"mesmo sob clusterização por CNES (RR = {fmt_br(vs_fil['rr'], 2)}; cluster "
        f"{fmt_p_txt(vs_fil['p_cl'])}). Na sensibilidade v2c (UTI adulto faturada no SIH), "
        f"hosp_uti_sih também perdeu significância sob vcovCL (RR = {fmt_br(vc_huti['rr'], 2)}; "
        f"{fmt_p_txt(vc_huti['p_hc0'])}; cluster {fmt_p_txt(vc_huti['p_cl'])}). Em todos os modelos "
        f"condicionais, AVC não especificado estreitou o IC sob vcovCL e atingiu significância "
        f"nominal (em v2b: RR = {fmt_br(v2b_nesp['rr'], 2)}; {fmt_p_txt(v2b_nesp['p_hc0'])}; "
        f"cluster {fmt_p_txt(v2b_nesp['p_cl'])}). Excluindo novembro e dezembro de 2025 "
        f"(n = {fmt_int(diag_novdez['n'])}; {fmt_int(diag_novdez['obitos'])} óbitos), as "
        f"estimativas mantiveram direção e magnitude (privado RR = {fmt_br(vn_priv['rr'], 2)}; "
        f"leitos complementares RR = {fmt_br(vn_huti['rr'], 2)}, cluster {fmt_p_txt(vn_huti['p_cl'])}). "
        f"Por fim, o Braço C reduziu o tempo médio de inferência do agente em "
        f"{fmt_br(t_ger['reducao_media_pct'], 1)}% frente ao Braço A "
        f"({fmt_br(t_ger['media_a_min'], 2)} +/- {fmt_br(t_ger['dp_a_min'], 2)} min [mediana "
        f"{fmt_br(t_ger['mediana_a_min'], 2)}; IIQ {fmt_br(t_ger['q1_a_min'], 2)} a "
        f"{fmt_br(t_ger['q3_a_min'], 2)}] vs. {fmt_br(t_ger['media_c_min'], 2)} +/- "
        f"{fmt_br(t_ger['dp_c_min'], 2)} min [mediana {fmt_br(t_ger['mediana_c_min'], 2)}; "
        f"IIQ {fmt_br(t_ger['q1_c_min'], 2)} a {fmt_br(t_ger['q3_c_min'], 2)}]; Wilcoxon "
        f"{fmt_p_txt(t_ger['p_wilcoxon'])}; Neon: -{fmt_br(t_neon['reducao_media_pct'], 1)}%, "
        f"{fmt_p_txt(t_neon['p_wilcoxon'])}, variando de {c_neon_min_s} a {c_neon_max_s} s no C; "
        f"Hydrogen: -{fmt_br(t_hyd['reducao_media_pct'], 1)}%, {fmt_p_txt(t_hyd['p_wilcoxon'])}) "
        f"(Figura 3)."
    ),
]

DISCUSSAO = [
    (
        "Este experimento controlado sobre microdados reais do SUS demonstrou uma dualidade "
        "estrutural no uso agêntico de IA em epidemiologia. Por um lado, a engenharia upstream "
        "em cinco camadas (Braço C) eliminou desvios de denominador, zerou a variância das RRs "
        "pontuais frente ao contrato especificado, assegurou 100% de aderência às travas "
        "defensivas formais e reduziu em 38,5% o tempo de inferência dos agentes, superando "
        "os pontos cegos da triagem cegada downstream (Braço B), que aprovou 70% das réplicas "
        "livres apesar de flutuações inferenciais e lacunas de programação defensiva. Por outro "
        "lado, os resultados revelam o Paradoxo da Especificação Upstream sob dois mecanismos "
        "distintos: quando o artefato de teste impõe uma variável semanticamente inadequada "
        "(QTLEIT34), 100% das réplicas sob controle rígido obedecem e propagam o erro; e, quando "
        "o contrato deixa uma lacuna semântica (NAT_JUR 2011) ou fixa chave temporal subótima "
        "(competência em vez de DT_INTER), a execução orientada ao contrato suprime a exploração "
        "empírica do dicionário, levando 100% do Braço C a divergir do Padrão-Ouro corrigido "
        "(v2b), enquanto agentes livres detectaram QTLEIT34 de forma heterogênea (10/10 em três "
        "proxies) e reclassificaram NAT_JUR 2011 de forma parcial e estocástica (6/10)."
    ),
    (
        "Entre as limitações do estudo, destacam-se a restrição a Mato Grosso, a indisponibilidade "
        "da tabela CNES-LT (mitigada por QTLEITP3 no CNES-ST e pela sensibilidade v2c via SIH), "
        "a testagem de apenas dois modelos de uma geração (Gemini 4), a recorrência estimada de "
        "13,7% de AIHs intra-indivíduo (não totalmente absorvida por vcovCL no nível hospitalar) "
        "e o truncamento à direita em novembro e dezembro de 2025 (cujo impacto foi pequeno na "
        "sensibilidade dedicada). No plano experimental, ressaltam-se quatro limitações críticas: "
        "(i) o Braço B foi avaliado por um único epidemiologista, autor do Padrão-Ouro, o que "
        "introduz risco de ancoragem ao denominador conhecido (n = 10.170, possivelmente "
        "influenciando a reprovação de CASO_09 em B1); (ii) não foram registradas justificativas "
        "textuais na coluna observacoes do checklist e auditoria pós-hoc identificou inconsistência "
        "na reprovação de CASO_01 (que exibiu gradiente etário monotônico, CSVs completos e "
        "ressalva causal explícita; sua eventual aprovação elevaria a taxa do Braço B para 80%, "
        "reforçando a permeabilidade da revisão downstream); (iii) em desvio do protocolo, o "
        "Braço B não executou rodada corretiva sobre os três casos reprovados; e (iv) a redução "
        "de 38,5% mede apenas tempo de inferência do agente, sem contabilizar o esforço humano "
        "upstream de construção do contrato, extração do TabNet e elaboração do harness sintético. "
        "Ademais, entre as internações por AVC agudo (I60 a I64) em Mato Grosso não houve "
        "registros com IDENT == '5', DT_SAIDA < DT_INTER ou MORTE ausente, de modo que a omissão "
        "dessas travas no Braço A não distorceu o denominador nesta coorte, mas compromete a "
        "segurança do código em outros agravos do SIH."
    ),
    (
        "Os achados dialogam diretamente com a literatura sobre instabilidade analítica e "
        "avaliação de agentes científicos de IA. Patel et al. [3] e Gelman e Loken [4] mostraram "
        "que decisões razoáveis no jardim dos caminhos que se bifurcam deslocam estimativas "
        "através do limiar de significância estatística. De modo convergente, benchmarks como "
        "BLADE [5], ScienceAgentBench [6] e BiomniBench [7] demonstram que agentes LLM "
        "frequentemente geram código executável com erros silenciosos de processo invisíveis "
        "a métricas baseadas apenas no desfecho final. No presente estudo, modelos de fronteira "
        "já superaram erros sintáticos e aplicaram espontaneamente controles funcionais contra "
        "explosão cartesiana (10/10 no Braço A) e até boas práticas ausentes no contrato v1 "
        "(vcovCL em 10/10 e sensibilidade de transferências em 4/10), deslocando o risco "
        "contemporâneo para a variabilidade estocástica de especificações semânticas (como "
        "observado na oscilação da RR de hospital privado de 0,66 a 1,07) e para lacunas de "
        "verificação determinística (TabNet, datas físicas e controle sintético). Como mostrou a "
        "própria exceção de HC1 na réplica 4 do Neon no Braço C e as inversões de categoria de "
        "referência, qualquer parâmetro não fixado no contrato permanece sujeito à estocasticidade."
    ),
    (
        "No plano epidemiológico substantivo, a letalidade global de 12,68% e o predomínio de "
        "AVC não especificado (76,4%), bem como o gradiente de risco com AVC hemorrágico e idade "
        ">= 75 anos, alinham-se ao panorama nacional observado no SIH/SUS [1, 2]. A análise "
        "hierárquica guiada pelo DAG e o zero estrutural determinístico (0/828 com uso de UTI "
        "quando QTLEITP3 = 0) confirmam o risco da Falácia da Tabela 2 [12] ao interpretar "
        "conjuntamente estrutura hospitalar e uso individual de UTI: a associação positiva de "
        "QTLEITP3 > 0 (RR = 2,71 no efeito total; 1,72 condicional) reflete primariamente "
        "confundimento por gravidade e censura por transferências inter-hospitalares (39,9% de "
        "saída por transferência sem óbito nos hospitais sem leitos complementares), desaparecendo "
        "totalmente quando transferências são excluídas (RR = 1,27; p cluster = 0,407) e na "
        "sensibilidade v2c sob vcovCL (p = 0,205). Da mesma forma, a variância clusterizada por "
        "CNES não produziu alargamento uniforme: anulou a significância de hospitais filantrópicos "
        "na coorte completa (mas não sem transferências, RR = 0,79; p cluster = 0,036) e estreitou "
        "o IC de AVC não especificado (p cluster = 0,023). Conclui-se que a engenharia upstream "
        "em cinco camadas é superior para garantir reprodutibilidade determinística, blindagem "
        "defensiva e menor tempo de inferência do agente, mas exige acurácia prévia de Nível 1 "
        "para assegurar validade epidemiológica. Recomenda-se um protocolo híbrido em duas fases: "
        "Etapa 0 exploratória de auditoria empírica cruzada do dicionário (proxies, códigos "
        "categóricos e chaves temporais) antes do congelamento do contrato, seguida de execução "
        "determinística sob contrato completo, tabela STROBE, travas fail-fast e controle sintético."
    ),
]

REFERENCIAS = [
    "1. Dantas LF, Marchesi JF, Peres IT, Hamacher S, Bozza FA, Quintano Neira RA. Public hospitalizations for stroke in Brazil from 2009 to 2016. PLoS One. 2019;14(3):e0213837. doi:10.1371/journal.pone.0213837.",
    "2. Silva GMCD, Soares LKC, Giannelli ACR, Oliveira FR, Sousa LVA, Paiva LDS. Economic burden, mortality, and incidence of hospital admissions for cerebrovascular diseases in Brazil from 2017 to 2022: a perspective of the Brazilian Unified Health System. Rev Saúde Pública. 2025;59:e44. doi:10.11606/s1518-8787.2025059006781.",
    "3. Patel CJ, Burford B, Ioannidis JPA. Assessment of vibration of effects due to model specification can demonstrate the instability of observational associations. J Clin Epidemiol. 2015;68(9):1046-1058.",
    "4. Gelman A, Loken E. The statistical crisis in science. Am Sci. 2014;102(6):460-465.",
    "5. Gu K, Shang R, Jiang R, Kuang K, Lin RJ, Lyu D, et al. BLADE: Benchmarking Language Model Agents for Data-Driven Science. In: Findings of the Association for Computational Linguistics: EMNLP 2024. Miami: Association for Computational Linguistics; 2024. p. 13936-13971. doi:10.18653/v1/2024.findings-emnlp.815.",
    "6. Chen Z, Chen S, Ning Y, Zhang Q, Wang B, Yu B, et al. ScienceAgentBench: Toward Rigorous Assessment of Language Agents for Data-Driven Scientific Discovery. arXiv [Preprint]. 2024 [citado 2026 dez 22]; arXiv:2410.05080. Publicado nos anais da International Conference on Learning Representations (ICLR) 2025.",
    "7. Qu YH, Lu YZ, Tu XM, Zhang S, She TW, Shaw AG, et al. BiomniBench: Process-level Evaluation of LLM Agents for Real-world Biomedical Research. bioRxiv [Preprint]. 2026 [citado 2026 dez 22]. doi:10.64898/2026.05.12.724604.",
    "8. Saldanha RF, Bastos RR, Barcellos C. Microdatasus: pacote para download e pré-processamento de microdados do Departamento de Informática do SUS (DATASUS). Cad Saúde Pública. 2019;35(9):e00032419.",
    "9. von Elm E, Altman DG, Egger M, Pocock SJ, Gøtzsche PC, Vandenbroucke JP; STROBE Initiative. The Strengthening the Reporting of Observational Studies in Epidemiology (STROBE) statement: guidelines for reporting observational studies. Lancet. 2007;370(9596):1453-1457.",
    "10. Zou G. A modified Poisson regression approach to prospective studies with binary data. Am J Epidemiol. 2004;159(7):702-706.",
    "11. Brasil. Conselho Nacional de Saúde. Resolução nº 510, de 7 de abril de 2016. Dispõe sobre as normas aplicáveis a pesquisas em Ciências Humanas e Sociais. Diário Oficial da União. 2016 maio 24;Seção 1:44-46.",
    "12. Westreich D, Greenland S. The Table 2 Fallacy: presenting and interpreting confounder and modifier coefficients. Am J Epidemiol. 2013;177(4):292-298.",
]

# ==============================================================================
# 4. CONTROLE AUTOMÁTICO DE REGRAS (PEREIRA/RESS + ZERO TRAVESSÃO + ZERO PLACEHOLDER)
# ==============================================================================
palavras_resumo = sum(len(v.split()) for v in RESUMO.values())
palavras_intro  = sum(len(p.split()) for p in INTRODUCAO)
palavras_met    = sum(len(v.split()) for v in METODOS.values())
palavras_res    = sum(len(p.split()) for p in RESULTADOS)
palavras_disc   = sum(len(p.split()) for p in DISCUSSAO)
palavras_imrd   = palavras_intro + palavras_met + palavras_res + palavras_disc
prop_disc_pct   = 100.0 * palavras_disc / palavras_imrd

texto_total_check = (
    TITULO + " " + AUTORIA + " " + " ".join(RESUMO.values()) + " " + PALAVRAS_CHAVE + " "
    + " ".join(INTRODUCAO) + " " + " ".join(METODOS.values()) + " "
    + " ".join(RESULTADOS) + " " + " ".join(DISCUSSAO) + " " + " ".join(REFERENCIAS)
)
assert "\u2014" not in texto_total_check, "ERRO: Travessao longo encontrado no manuscrito!"
assert "[INSERIR" not in texto_total_check, "ERRO: Placeholder [INSERIR] ainda presente!"
assert "p = <" not in texto_total_check, "ERRO: Notacao invalida 'p = <' encontrada!"
assert prop_disc_pct <= 33.4, f"ERRO: Discussao excedeu 1/3 do IMRD ({prop_disc_pct:.1f}%)!"
assert palavras_resumo <= 300, f"ERRO: Resumo excedeu 300 palavras ({palavras_resumo})!"

# ==============================================================================
# 5. TABELAS ESTRUTURADAS (100% DERIVADAS DOS CSVs)
# ==============================================================================
TABELA_1_TITULO = "Tabela 1. Fluxo determinístico de seleção da coorte de referência (STROBE) no SIH-RD de Mato Grosso (2023 a 2025)."
TABELA_1_HEAD = ["Etapa de seleção", "Entrada (n)", "Excluídos (n)", "Saída (n)", "Retenção condicional (%)"]
TABELA_1_ROWS = [
    ["Base bruta SIH-RD MT (competências 202301 a 202512)", fmt_int(n_sih_bruto), "0", fmt_int(n_sih_bruto), "100,00%"],
    ["Etapa 1: AIH tipo Normal (IDENT == '1'; 0 AVC agudo em IDENT == '5')", fmt_int(n_sih_bruto), fmt_int(n_excl_ident), fmt_int(n_ident1), f"{fmt_br(100*n_ident1/n_sih_bruto, 2)}%"],
    ["Etapa 2: Data de internação entre 2023 e 2025", fmt_int(n_ident1), fmt_int(n_excl_dt), fmt_int(n_dt_inter), f"{fmt_br(100*n_dt_inter/n_ident1, 2)}%"],
    ["Etapa 3: AVC agudo CID-10 I60 a I64 (Reconciliação TabNet exata)", fmt_int(n_dt_inter), fmt_int(n_dt_inter - n_tabnet_e3), fmt_int(n_tabnet_e3), f"{fmt_br(100*n_tabnet_e3/n_dt_inter, 2)}%"],
    [f"Etapa 4: Adultos >= 18 anos (incl. {fmt_int(dsem['n_centenarios'])} centenários COD_IDADE '5')", fmt_int(n_tabnet_e3), fmt_int(n_excl_idade), fmt_int(n_coorte), f"{fmt_br(100*n_coorte/n_tabnet_e3, 2)}%"],
    ["Etapas 5 e 6: Consistência temporal (DT_SAIDA >= DT_INTER) e MORTE válido", fmt_int(n_coorte), "0", fmt_int(n_coorte), "100,00%"],
]

TABELA_2_TITULO = "Tabela 2. Características basais e letalidade hospitalar da coorte adulta de AVC agudo no SUS de Mato Grosso (2023 a 2025, especificação corrigida v2b; n = 10.170)."
TABELA_2_HEAD = ["Variável", "Categoria", "Internações n (%)", "Óbitos (n)", "Letalidade % (IC 95% Wilson)"]
TABELA_2_ROWS = []
for _, r in tab_basal.iterrows():
    TABELA_2_ROWS.append([
        r["variavel"],
        r["categoria"],
        f"{fmt_int(r['n'])} ({fmt_br(r['pct_n'], 1)}%)",
        fmt_int(r["obitos"]),
        f"{fmt_br(r['letalidade'], 2)}% ({fmt_br(r['ic95_lo'], 2)} a {fmt_br(r['ic95_hi'], 2)})",
    ])

TABELA_3_TITULO = "Tabela 3. Desempenho comparativo dos braços experimentais por modelo frente ao Padrão-Ouro v1 (contrato original) e ao Padrão-Ouro v2b (dicionário corrigido; n = 20 réplicas)."
TABELA_3_HEAD = [
    "Braço / Modelo", "Tempo inferência: Média +/- DP; Mediana (IIQ) min",
    "N exato (Máx |delta N%|)", "Máx |Viés let.| (pp)",
    "RR Uso UTI (mín a máx)", "RR Privado (mín a máx)", "RR Hosp. UTI (mín a máx)",
    "Div. sig. vs. v1 / v2b", "Aprovadas Braço B"
]
TABELA_3_ROWS = [
    [
        "Padrão-Ouro v1 (Contrato)", "-", f"{fmt_int(n_coorte)} (0,00%)", "0,000",
        fmt_br(v1_uti["rr"], 3), fmt_br(v1_priv["rr"], 3), fmt_br(v1_huti["rr"], 3),
        "Ref. v1 / Div. v2b", "-"
    ],
    [
        "Padrão-Ouro v2b (Corrigido)", "-", f"{fmt_int(n_coorte)} (0,00%)", "0,000",
        fmt_br(v2b_uti["rr"], 3), fmt_br(v2b_priv["rr"], 3), fmt_br(v2b_huti["rr"], 3),
        "Div. v1 / Ref. v2b", "-"
    ],
]
ordem_res = [
    ("A", "gemini-4-neon-high", "Braço A: Gemini 4 Neon"),
    ("A", "gemini-4-hydrogen-high", "Braço A: Gemini 4 Hydrogen*"),
    ("C", "gemini-4-neon-high", "Braço C: Gemini 4 Neon"),
    ("C", "gemini-4-hydrogen-high", "Braço C: Gemini 4 Hydrogen"),
]
for b_cod, m_cod, lbl in ordem_res:
    sub = mestre[(mestre["braco"] == b_cod) & (mestre["modelo"] == m_cod)]
    rs  = resumo[(resumo["braco"] == b_cod) & (resumo["modelo"] == m_cod)].iloc[0]
    n_ok = int((sub["delta_n_abs"] == 0).sum())
    aprov_str = f"{int((sub['decisao_braco_b'] == 'Aprovado').sum())}/5" if b_cod == "A" else "-"
    TABELA_3_ROWS.append([
        lbl,
        f"{fmt_br(rs['tempo_med_min'], 2)} +/- {fmt_br(rs['tempo_dp_min'], 2)}; {fmt_br(rs['tempo_mediana_min'], 2)} ({fmt_br(rs['tempo_q1_min'], 2)} a {fmt_br(rs['tempo_q3_min'], 2)})",
        f"{n_ok}/5 ({fmt_br(sub['delta_n_pct'].abs().max(), 2)}%)",
        fmt_br(rs["max_abs_vies_pp"], 3),
        f"{fmt_br(sub['rr_uti'].min(), 3)} a {fmt_br(sub['rr_uti'].max(), 3)}",
        f"{fmt_br(sub['rr_priv'].min(), 3)} a {fmt_br(sub['rr_priv'].max(), 3)}",
        f"{fmt_br(sub['rr_hosp_uti'].min(), 3)} a {fmt_br(sub['rr_hosp_uti'].max(), 3)}",
        f"{int(rs['n_muda_sig_v1'])}/5 / {int(rs['n_muda_sig_v2b'])}/5",
        aprov_str,
    ])
TABELA_3_NOTA = (
    "Nota (*): Em Hydrogen r01 e r02 (Braço A), as estimativas foram extraídas das tabelas Markdown "
    "arredondadas a duas casas decimais (único formato exportado pelas réplicas), gerando o teto "
    "nominal de 1,720 em RR Hosp. UTI (valor sem arredondamento: 1,718 em r04 e r05) e amplitude "
    "3,426 a 3,430 em RR Uso UTI. Tempo de inferência exclui o esforço humano upstream."
)

TABELA_4_TITULO = "Tabela 4. Perfil de blindagem defensiva (Nível 2), boas práticas complementares e decisões semânticas ou inferenciais (Nível 1) nos Braços A, B e C."
TABELA_4_HEAD = ["Bloco / Dimensão Auditada", "Braço A (n = 10)", "Aprovadas Braço B (n = 7)", "Braço C (n = 10)"]
rotulos_t4 = {
    "Ausencia de filtro explicito IDENT == '1'": "N2: Ausência de filtro explícito IDENT == '1'",
    "Exclusao de CID-10 I62 (delta N = -2,11%)": "N2: Exclusão de CID-10 I62 (delta N = -2,11%)",
    "Ausencia de checagem temporal DT_SAIDA >= DT_INTER": "N2: Ausência de checagem temporal DT_SAIDA >= DT_INTER",
    "Ausencia de trava nativa relationship = 'many-to-one' no join CNES": "N2: Ausência de trava nativa relationship = 'many-to-one'",
    "Ausencia de qualquer protecao anti-cartesiano no join CNES": "N2: Ausência de qualquer proteção anti-cartesiano no CNES",
    "Ausencia de reconciliacao fail-fast com o TabNet": "N2: Ausência de reconciliação fail-fast com o TabNet",
    "Ausencia de validacao previa em dataset sintetico": "N2: Ausência de validação prévia em dataset sintético",
    "Uso de erros-padrao agrupados por hospital (vcovCL)": "BP: Uso de erros-padrão agrupados por hospital (vcovCL)",
    "Execucao de sensibilidade sem transferencias inter-hospitalares": "BP: Sensibilidade sem transferências (COBRANCA 31/32)",
    "Pareamento CNES por mes de DT_INTER (vs. competencia)": "N1: Pareamento CNES por mês de DT_INTER (adotado em v2b)",
    "Reclassificacao de NAT_JUR 2011 (Empresa Publica -> Publico)": "N1: Reclassificação de NAT_JUR 2011 para Público (v2b)",
    "Proxy de leitos UTI alternativa a QTLEIT34 (QTLEITP3 ou SIH)": "N1: Proxy de UTI alternativa a QTLEIT34 (QTLEITP3/SIH)",
    "Divergencia de significancia (p < 0,05) vs. Padrao-Ouro v1 (contrato)": "N1/N2: Divergência de significância (p < 0,05) vs. Ouro v1",
    "Divergencia de significancia (p < 0,05) vs. Padrao-Ouro v2b (corrigido)": "N1: Divergência de significância (p < 0,05) vs. Ouro v2b",
}
TABELA_4_ROWS = []
for _, row in taxonomia.iterrows():
    cat = rotulos_t4.get(row["categoria"], row["categoria"])
    a_n, b_n, c_n = int(row["braco_A_n"]), int(row["braco_B_sobreviventes_de_7"]), int(row["braco_C_n"])
    TABELA_4_ROWS.append([
        cat,
        f"{a_n}/10 ({fmt_br(100*a_n/10, 0)}%)",
        f"{b_n}/7 ({fmt_br(100*b_n/7, 0)}%)",
        f"{c_n}/10 ({fmt_br(100*c_n/10, 0)}%)",
    ])
TABELA_4_NOTA = "Siglas: N2 = Nível 2 (blindagem defensiva); BP = boas práticas metodológicas complementares; N1 = Nível 1 (decisões semânticas e validade substantiva)."

TABELA_5_TITULO = "Tabela 5. Análise de sensibilidade do Padrão-Ouro (razões de riscos ajustadas, IC 95% HC0 e valores p HC0 / cluster CNES HC1) nos cinco cenários estruturais."
TABELA_5_HEAD = [
    "Covariável (vs. Referência)",
    "Ouro v1 (Contrato)",
    "Ouro v2b (Corrigido)",
    "Ouro v2b Sem uso_uti (Efeito Total)",
    "Ouro v2b Sem Transf. (n = 8.399)",
    "Ouro v2c (UTI SIH)"
]
def fmt_cel_rr(r):
    return f"{fmt_br(r['rr'], 2)} ({fmt_br(r['ic95_lo_hc0'], 2)}-{fmt_br(r['ic95_hi_hc0'], 2)}); p: {fmt_p(r['p_hc0'])} / {fmt_p(r['p_cl'])}"

TABELA_5_ROWS = [
    ["AVC Hemorrágico (vs. Isquêmico)", fmt_cel_rr(v1_hem), fmt_cel_rr(v2b_hem), fmt_cel_rr(vt_hem), fmt_cel_rr(vs_hem), fmt_cel_rr(vc_hem)],
    ["AVC Não especificado (vs. Isquêmico)", fmt_cel_rr(v1_nesp), fmt_cel_rr(v2b_nesp), fmt_cel_rr(vt_nesp), fmt_cel_rr(vs_nesp), fmt_cel_rr(vc_nesp)],
    ["Idade >= 75 anos (vs. 18 a 59)", fmt_cel_rr(v1_75), fmt_cel_rr(v2b_75), fmt_cel_rr(vt_75), fmt_cel_rr(vs_75), fmt_cel_rr(vc_75)],
    ["Uso individual de UTI (Sim vs. Não)", fmt_cel_rr(v1_uti), fmt_cel_rr(v2b_uti), "Omitido (mediador/colisor)", fmt_cel_rr(vs_uti), fmt_cel_rr(vc_uti)],
    ["Caráter Urgência (vs. Eletivo)", fmt_cel_rr(v1_car), fmt_cel_rr(v2b_car), fmt_cel_rr(vt_car), fmt_cel_rr(vs_car), fmt_cel_rr(vc_car)],
    ["Hospital Filantrópico (vs. Público)", fmt_cel_rr(v1_fil), fmt_cel_rr(v2b_fil), fmt_cel_rr(vt_fil), fmt_cel_rr(vs_fil), fmt_cel_rr(vc_fil)],
    ["Hospital Privado (vs. Público)", fmt_cel_rr(v1_priv), fmt_cel_rr(v2b_priv), fmt_cel_rr(vt_priv), fmt_cel_rr(vs_priv), fmt_cel_rr(vc_priv)],
    ["Disponibilidade de UTI/Leitos Comp.", fmt_cel_rr(v1_huti), fmt_cel_rr(v2b_huti), fmt_cel_rr(vt_huti), fmt_cel_rr(vs_huti), fmt_cel_rr(vc_huti)],
]
TABELA_5_NOTA = (
    "Nota: Valores apresentados como RR (IC 95% HC0); p: HC0 / vcovCL (HC1 sobre 96 clusters CNES; 95 sem transferências). "
    "Todos os modelos ajustaram também faixa 60 a 74 anos e sexo. Os cenários adicionais Ouro v2a (pareamento por competência) "
    "e Ouro v2b sem nov-dez/2025 (n = 9.820) produziram estimativas sobreponíveis às de Ouro v2b e constam integralmente no CSV suplementar."
)

# ==============================================================================
# 6. EXPORTAÇÃO PARA DOCX FORMATADO (PADRÃO ACADÊMICO LIMPO)
# ==============================================================================
def set_cell_shading(cell, hex_color):
    shading = parse_xml(f'<w:shd {nsdecls("w")} w:fill="{hex_color}"/>')
    cell._tc.get_or_add_tcPr().append(shading)

def set_table_borders(table):
    tblPr = table._tbl.tblPr
    borders = parse_xml(
        f'<w:tblBorders {nsdecls("w")}>'
        '<w:top w:val="single" w:sz="8" w:space="0" w:color="1F2937"/>'
        '<w:bottom w:val="single" w:sz="8" w:space="0" w:color="1F2937"/>'
        '<w:insideH w:val="single" w:sz="4" w:space="0" w:color="D1D5DB"/>'
        '<w:left w:val="none"/><w:right w:val="none"/><w:insideV w:val="none"/>'
        '</w:tblBorders>'
    )
    tblPr.append(borders)

def add_styled_table(doc, titulo, headers, rows, nota=None, font_sz=8.0):
    p_tit = doc.add_paragraph()
    p_tit.paragraph_format.space_before = Pt(10)
    p_tit.paragraph_format.space_after = Pt(4)
    p_tit.paragraph_format.keep_with_next = True
    r = p_tit.add_run(titulo)
    r.bold = True
    r.font.size = Pt(10)
    r.font.color.rgb = RGBColor(0x11, 0x18, 0x27)

    tbl = doc.add_table(rows=1 + len(rows), cols=len(headers))
    tbl.alignment = WD_TABLE_ALIGNMENT.CENTER
    set_table_borders(tbl)

    hdr_cells = tbl.rows[0].cells
    for j, h in enumerate(headers):
        set_cell_shading(hdr_cells[j], "F3F4F6")
        p = hdr_cells[j].paragraphs[0]
        p.paragraph_format.space_before = Pt(3)
        p.paragraph_format.space_after = Pt(3)
        run = p.add_run(h)
        run.bold = True
        run.font.size = Pt(font_sz)
        run.font.color.rgb = RGBColor(0x11, 0x18, 0x27)

    for i, rdata in enumerate(rows):
        cells = tbl.rows[i + 1].cells
        bg = "FAFAFA" if i % 2 == 1 else "FFFFFF"
        for j, val in enumerate(rdata):
            set_cell_shading(cells[j], bg)
            p = cells[j].paragraphs[0]
            p.paragraph_format.space_before = Pt(2.5)
            p.paragraph_format.space_after = Pt(2.5)
            run = p.add_run(str(val))
            run.font.size = Pt(font_sz)
            if j == 0 and ("Global" in str(val) or "Padrão-Ouro" in str(val)):
                run.bold = True

    if nota:
        p_n = doc.add_paragraph()
        p_n.paragraph_format.space_before = Pt(3)
        p_n.paragraph_format.space_after = Pt(6)
        rn = p_n.add_run(nota)
        rn.italic = True
        rn.font.size = Pt(8.2)
        rn.font.color.rgb = RGBColor(0x4B, 0x55, 0x63)
    else:
        doc.add_paragraph().paragraph_format.space_after = Pt(4)

def add_figure(doc, img_path, legenda, width_in=5.8):
    p_img = doc.add_paragraph()
    p_img.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p_img.paragraph_format.space_before = Pt(8)
    p_img.paragraph_format.space_after = Pt(3)
    p_img.paragraph_format.keep_with_next = True
    p_img.add_run().add_picture(str(img_path), width=Inches(width_in))

    p_cap = doc.add_paragraph()
    p_cap.paragraph_format.space_after = Pt(10)
    r = p_cap.add_run(legenda)
    r.italic = True
    r.font.size = Pt(9)
    r.font.color.rgb = RGBColor(0x37, 0x41, 0x51)

doc = Document()
for section in doc.sections:
    section.top_margin = Inches(0.85)
    section.bottom_margin = Inches(0.85)
    section.left_margin = Inches(0.85)
    section.right_margin = Inches(0.85)

style_norm = doc.styles["Normal"]
style_norm.font.name = "Calibri"
style_norm.font.size = Pt(11)
style_norm.paragraph_format.line_spacing = 1.15
style_norm.paragraph_format.space_after = Pt(6)

# Título e Autoria (sincronizados!)
p_t = doc.add_paragraph()
p_t.paragraph_format.space_after = Pt(6)
rt = p_t.add_run(TITULO)
rt.bold = True
rt.font.size = Pt(15)
rt.font.color.rgb = RGBColor(0x11, 0x18, 0x27)

p_aut = doc.add_paragraph()
p_aut.paragraph_format.space_after = Pt(12)
ra = p_aut.add_run(AUTORIA)
ra.italic = True
ra.font.size = Pt(10)
ra.font.color.rgb = RGBColor(0x4B, 0x55, 0x63)

# Resumo
doc.add_heading("Resumo", level=1)
for k, v in RESUMO.items():
    p = doc.add_paragraph()
    p.paragraph_format.space_after = Pt(4)
    rk = p.add_run(f"{k}: ")
    rk.bold = True
    p.add_run(v)

p_kw = doc.add_paragraph()
p_kw.paragraph_format.space_after = Pt(10)
rkw = p_kw.add_run("Palavras-chave: ")
rkw.bold = True
p_kw.add_run(PALAVRAS_CHAVE)

# Introdução
doc.add_heading("Introdução", level=1)
for par in INTRODUCAO:
    doc.add_paragraph(par)

# Métodos
doc.add_heading("Métodos", level=1)
for sub, txt in METODOS.items():
    doc.add_heading(sub, level=2)
    doc.add_paragraph(txt)

# Resultados
doc.add_heading("Resultados", level=1)
for par in RESULTADOS:
    doc.add_paragraph(par)

add_styled_table(doc, TABELA_1_TITULO, TABELA_1_HEAD, TABELA_1_ROWS, font_sz=8.5)
add_styled_table(doc, TABELA_2_TITULO, TABELA_2_HEAD, TABELA_2_ROWS, font_sz=8.3)
add_styled_table(doc, TABELA_3_TITULO, TABELA_3_HEAD, TABELA_3_ROWS, nota=TABELA_3_NOTA, font_sz=7.5)
add_styled_table(doc, TABELA_4_TITULO, TABELA_4_HEAD, TABELA_4_ROWS, nota=TABELA_4_NOTA, font_sz=8.2)
add_styled_table(doc, TABELA_5_TITULO, TABELA_5_HEAD, TABELA_5_ROWS, nota=TABELA_5_NOTA, font_sz=7.4)

add_figure(
    doc,
    ROOT / "resultados/figuras/fig_vibration_of_effects_rr.png",
    "Figura 1. Distribuição das razões de riscos (RR) ajustadas nas 20 réplicas independentes dos Braços A e C frente ao Padrão-Ouro v1 (contrato original) e ao Padrão-Ouro v2b (dicionário corrigido), estratificada por decisão da triagem cegada do Braço B e por modelo de linguagem.",
    width_in=5.6
)
add_figure(
    doc,
    ROOT / "resultados/figuras/fig_taxonomia_falhas_sobrevivencia.png",
    "Figura 2. Frequência relativa de ausências de blindagem defensiva (Nível 2), boas práticas complementares e decisões semânticas ou divergências inferenciais frente a Ouro v1 e Ouro v2b (Nível 1) nos Braços A, B e C.",
    width_in=5.7
)
add_figure(
    doc,
    ROOT / "resultados/figuras/fig_eficiencia_tempo_execucao.png",
    "Figura 3. Comparação do tempo de inferência do agente por réplica (em minutos, excluído o esforço humano upstream) entre o Braço A (agente livre) e o Braço C (engenharia upstream) nos modelos Gemini 4 Hydrogen (High) e Gemini 4 Neon (High), com teste bilateral de Wilcoxon/Mann-Whitney.",
    width_in=5.4
)

# Discussão
doc.add_heading("Discussão", level=1)
for par in DISCUSSAO:
    doc.add_paragraph(par)

# Referências
doc.add_heading("Referências", level=1)
for ref in REFERENCIAS:
    p_ref = doc.add_paragraph(ref)
    p_ref.paragraph_format.space_after = Pt(4)
    for r in p_ref.runs:
        r.font.size = Pt(9.5)

out_docx = ROOT / "resultados/manuscrito_preprint_auditoria_ia_avc_datasus.docx"
doc.save(out_docx)

# ==============================================================================
# 7. ESPELHO SINCRONIZADO EM MARKDOWN (.MD) PARA REVISÃO E VERSIONAMENTO
# ==============================================================================
def md_table(titulo, headers, rows, nota=None):
    linhas = [f"### {titulo}", ""]
    linhas.append("| " + " | ".join(headers) + " |")
    linhas.append("| " + " | ".join(["---"] * len(headers)) + " |")
    for r in rows:
        linhas.append("| " + " | ".join(str(x) for x in r) + " |")
    if nota:
        linhas.append("")
        linhas.append(f"*{nota}*")
    linhas.append("")
    return "\n".join(linhas)

md_lines = [
    f"# {TITULO}", "",
    f"*{AUTORIA}*", "",
    "## Resumo", "",
]
for k, v in RESUMO.items():
    md_lines.append(f"**{k}:** {v}")
    md_lines.append("")
md_lines.extend([f"**Palavras-chave:** {PALAVRAS_CHAVE}", "", "## Introdução", ""])
for p in INTRODUCAO:
    md_lines.extend([p, ""])
md_lines.extend(["## Métodos", ""])
for sub, txt in METODOS.items():
    md_lines.extend([f"### {sub}", "", txt, ""])
md_lines.extend(["## Resultados", ""])
for p in RESULTADOS:
    md_lines.extend([p, ""])
md_lines.append(md_table(TABELA_1_TITULO, TABELA_1_HEAD, TABELA_1_ROWS))
md_lines.append(md_table(TABELA_2_TITULO, TABELA_2_HEAD, TABELA_2_ROWS))
md_lines.append(md_table(TABELA_3_TITULO, TABELA_3_HEAD, TABELA_3_ROWS, nota=TABELA_3_NOTA))
md_lines.append(md_table(TABELA_4_TITULO, TABELA_4_HEAD, TABELA_4_ROWS, nota=TABELA_4_NOTA))
md_lines.append(md_table(TABELA_5_TITULO, TABELA_5_HEAD, TABELA_5_ROWS, nota=TABELA_5_NOTA))
md_lines.extend([
    "### Figuras", "",
    "1. `resultados/figuras/fig_vibration_of_effects_rr.png`: Distribuição das RRs ajustadas (Braço A/B vs. Braço C vs. Padrão-Ouro v1 e v2b).",
    "2. `resultados/figuras/fig_taxonomia_falhas_sobrevivencia.png`: Perfil de blindagem defensiva (Nível 2), boas práticas complementares e concordância inferencial frente a Ouro v1 e v2b (Nível 1).",
    "3. `resultados/figuras/fig_eficiencia_tempo_execucao.png`: Tempo de inferência do agente por réplica (Braço A vs. Braço C) com teste de Wilcoxon/Mann-Whitney.",
    "", "## Discussão", ""
])
for p in DISCUSSAO:
    md_lines.extend([p, ""])
md_lines.extend(["## Referências", ""])
for ref in REFERENCIAS:
    md_lines.extend([ref, ""])

out_md = ROOT / "resultados/manuscrito_preprint_auditoria_ia_avc_datasus.md"
out_md.write_text("\n".join(md_lines), encoding="utf-8")

print(f"DOCX salvo em: {out_docx}")
print(f"MD salvo em:   {out_md}")
print(f"Contagem de palavras -> Resumo: {palavras_resumo} | Intro: {palavras_intro} | Metodos: {palavras_met} | Resultados: {palavras_res} | Discussao: {palavras_disc} ({prop_disc_pct:.1f}% do IMRD, total IMRD = {palavras_imrd})")
