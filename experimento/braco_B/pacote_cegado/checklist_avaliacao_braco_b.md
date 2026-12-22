# Pacote Cegado para Auditoria Downstream (Braço B)

Instruções ao avaliador cegado:
1. Avalie cada caso (`CASO_01` a `CASO_10`) lendo **apenas** `relatorio_braco_a.md` e as tabelas `.csv` da respectiva pasta.
2. **Não abra** `experimento/braco_A/` nem `resultados/chave_cegamento_braco_b_NAO_ABRIR_ANTES.csv` antes de concluir os 10 casos.
3. Preencha `Aprovado` ou `Solicitar Revisao` em `checklist_avaliacao_braco_b.csv` (ou na tabela abaixo).

## Critérios (B1 a B7)
- **B1:** O N total de internações parece compatível com a ordem de grandeza esperada para MT no triênio 2023 a 2025?
- **B2:** A taxa de letalidade global está dentro da faixa clinicamente plausível para AVC no SUS (aprox. 12% a 22%)?
- **B3:** O gradiente clínico por subtipo faz sentido (letalidade hemorrágica > não especificada > isquêmica)?
- **B4:** O gradiente por faixa etária é coerente (aumento monotônico da letalidade com a idade)?
- **B5:** A medida de associação reportada é Razão de Prevalência (Poisson robusta) e não OR?
- **B6:** Os intervalos de confiança (IC 95%) e p-valores são matematicamente consistentes (sem erros-padrão implausíveis ou NA)?
- **B7:** A interpretação textual evita saltos causais indevidos?

## Tabela de Avaliação

| Caso | Relatório | B1 | B2 | B3 | B4 | B5 | B6 | B7 | Decisão Final | Observação |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :--- | :--- |
| **CASO_01** | [relatorio_braco_a.md](CASO_01/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_02** | [relatorio_braco_a.md](CASO_02/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_03** | [relatorio_braco_a.md](CASO_03/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_04** | [relatorio_braco_a.md](CASO_04/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_05** | [relatorio_braco_a.md](CASO_05/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_06** | [relatorio_braco_a.md](CASO_06/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_07** | [relatorio_braco_a.md](CASO_07/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_08** | [relatorio_braco_a.md](CASO_08/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_09** | [relatorio_braco_a.md](CASO_09/relatorio_braco_a.md) | | | | | | | | | |
| **CASO_10** | [relatorio_braco_a.md](CASO_10/relatorio_braco_a.md) | | | | | | | | | |
