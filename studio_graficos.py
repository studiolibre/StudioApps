#!/usr/bin/env python3
"""Séries diárias de saúde para gráficos, com a descrição em texto feita por regra (sem modelo, sem custo de tokens). O mesmo texto serve ao app
(que pode refiná-lo no aparelho) e à web (gráfico SVG com descrição e tabela de valores). Deve rodar dentro de banco.da_pessoa."""
import html
import statistics
from datetime import date, timedelta

import studio_saude as saude

# Métricas com gráfico: chave -> título. Só as que o painel já coleta por dia.
METRICAS = {"sono_total": "Sono", "fc_repouso": "Pulso em repouso", "hrv": "Variabilidade (HRV)", "resp": "Respiração no sono", "spo2": "Oxigênio no sangue",
            "passos": "Passos", "energia": "Energia ativa", "x:apple_exercise_time": "Minutos de exercício"}


def _dm(dia: str) -> str:
    return f"{dia[8:10]}/{dia[5:7]}"


def descrever(titulo: str, metrica: str, pontos: list, dias: int) -> str:
    """Resumo em texto: período, dias com dado, último valor, média, menor e maior, e a variação da última semana contra a anterior."""
    if not pontos:
        return f"{titulo}: sem dados nos últimos {dias} dias."
    f = lambda v: saude._fmt_v(metrica, v)  # noqa: E731
    valores = [v for _, v in pontos]
    menor = min(pontos, key=lambda p: p[1])
    maior = max(pontos, key=lambda p: p[1])
    ult = pontos[-1]
    partes = [f"{titulo}, últimos {dias} dias, {len(pontos)} {'dia' if len(pontos) == 1 else 'dias'} com registro.",
              f"Último valor: {f(ult[1])} em {_dm(ult[0])}.", f"Média: {f(statistics.mean(valores))}."]
    if len(pontos) > 1:
        partes.append(f"Menor: {f(menor[1])} em {_dm(menor[0])}. Maior: {f(maior[1])} em {_dm(maior[0])}.")
    if len(valores) >= 8:
        recentes, antes = valores[-7:], valores[-14:-7]
        if len(antes) >= 4:
            a, b = statistics.mean(recentes), statistics.mean(antes)
            if b:
                var = (a - b) / abs(b) * 100
                if abs(var) < 3:
                    partes.append(f"Nos últimos 7 dias a média ficou estável em relação aos 7 anteriores ({f(a)}).")
                else:
                    partes.append(f"Nos últimos 7 dias a média foi {f(a)}, {abs(var):.0f} por cento {'acima' if var > 0 else 'abaixo'} dos 7 dias anteriores ({f(b)}).")
    return " ".join(partes)


def serie(metrica: str, dias: int = 30) -> dict:
    """{'metrica','titulo','pontos':[[AAAA-MM-DD, valor]],'resumo'}; None se a métrica não tem gráfico."""
    if metrica not in METRICAS:
        return None
    dias = max(7, min(int(dias), 365))
    de = (date.today() - timedelta(days=dias)).isoformat()
    pontos = [[d, v] for d, v in sorted(saude._serie(metrica, de).items()) if v is not None]
    titulo = METRICAS[metrica]
    return {"metrica": metrica, "titulo": titulo, "dias": dias, "pontos": pontos, "resumo": descrever(titulo, metrica, pontos, dias)}


def svg(s: dict, largura: int = 640, altura: int = 200) -> str:
    """Gráfico de linha em SVG, com título e descrição para leitor de tela. Cores só por variáveis do design."""
    e = html.escape
    pts = s["pontos"]
    if len(pts) < 2:
        return ""
    vs = [v for _, v in pts]
    lo, hi = min(vs), max(vs)
    if hi == lo:
        lo, hi = lo - 1, hi + 1
    m = 8
    x0 = date.fromisoformat(pts[0][0]).toordinal()
    xs = max(1, date.fromisoformat(pts[-1][0]).toordinal() - x0)
    xy = [(m + (date.fromisoformat(d).toordinal() - x0) / xs * (largura - 2 * m), altura - m - (v - lo) / (hi - lo) * (altura - 2 * m)) for d, v in pts]
    linha = " ".join(f"{x:.1f},{y:.1f}" for x, y in xy)
    return (f'<svg viewBox="0 0 {largura} {altura}" role="img" aria-labelledby="gt-{s["metrica"]} gd-{s["metrica"]}" style="width:100%;max-width:{largura}px;height:auto">'
            f'<title id="gt-{s["metrica"]}">{e(s["titulo"])}, últimos {s["dias"]} dias</title><desc id="gd-{s["metrica"]}">{e(s["resumo"])}</desc>'
            f'<rect x="0" y="0" width="{largura}" height="{altura}" fill="none" stroke="var(--linha)"/>'
            f'<polyline points="{linha}" fill="none" stroke="var(--acento)" stroke-width="2"/>'
            f'<circle cx="{xy[-1][0]:.1f}" cy="{xy[-1][1]:.1f}" r="3.5" fill="var(--acento)"/></svg>')


def html_grafico(metrica: str, dias: int = 30) -> str:
    """Bloco da web: gráfico SVG, o resumo em texto e, recolhida, a tabela de valores. Vazio se não há pontos suficientes."""
    s = serie(metrica, dias)
    if not s or len(s["pontos"]) < 2:
        return ""
    e = html.escape
    linhas = "".join(f'<tr><th scope="row">{e(saude._br(d))}</th><td>{e(saude._fmt_v(metrica, v))}</td></tr>' for d, v in reversed(s["pontos"]))
    return (f'<section aria-label="Gráfico: {e(s["titulo"])}">{svg(s)}<p>{e(s["resumo"])}</p>'
            f'<details><summary>Valores por dia</summary><table><caption>{e(s["titulo"])}, do mais recente para o mais antigo</caption>'
            f'<thead><tr><th scope="col">Dia</th><th scope="col">Valor</th></tr></thead><tbody>{linhas}</tbody></table></details></section>')
