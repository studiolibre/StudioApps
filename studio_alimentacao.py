#!/usr/bin/env python3
"""Registro simples de alimentação e água, por dia, feito pela própria pessoa (app ou web).

Quatro contadores de porções por dia: frutas, legumes e verduras, alimentos integrais e copos de água. É um registro aproximado, sem calorias nem
pesagem: serve para o acompanhamento enxergar o hábito (studio_habitos) e para a pessoa ver a própria semana. A água também pode vir do app Saúde
(série x:dietary_water, em mL); `agua_ml` junta as duas fontes por dia, ficando com o maior valor para não contar duas vezes o mesmo copo.
"""
import sys
from datetime import date, datetime, timedelta
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import studio_banco as banco  # noqa: E402

GRUPOS = (("frutas", "Frutas"), ("legumes", "Legumes e verduras"), ("integrais", "Alimentos integrais"), ("agua", "Copos de água"))
ROTULOS = dict(GRUPOS)
COPO_ML = 250
MAXIMO = 20
DIAS_EDITAVEIS = 7     # a pessoa corrige até 7 dias atrás; dia futuro nunca


class ErroAlimentacao(Exception):
    pass


def _ler(sql: str, p: tuple = ()) -> list:
    con = banco.conectar()
    try:
        return [dict(r) for r in con.execute(sql, p).fetchall()]
    finally:
        con.close()


def registrar(grupo: str, porcoes, dia: str = "", hoje: date = None) -> dict:
    hoje = hoje or date.today()
    if grupo not in ROTULOS:
        raise ErroAlimentacao("Grupo inválido.")
    try:
        n = int(porcoes)
    except (TypeError, ValueError):
        raise ErroAlimentacao("Informe um número de porções.") from None
    if not 0 <= n <= MAXIMO:
        raise ErroAlimentacao(f"Informe de 0 a {MAXIMO} porções.")
    try:
        d = date.fromisoformat(dia) if dia else hoje
    except ValueError:
        raise ErroAlimentacao("Data inválida.") from None
    if d > hoje or (hoje - d).days > DIAS_EDITAVEIS:
        raise ErroAlimentacao(f"Só dá para registrar o dia de hoje e os {DIAS_EDITAVEIS} dias anteriores.")
    con = banco.conectar()
    try:
        con.execute("INSERT INTO alimentacao_diaria (dia, grupo, porcoes, atualizado) VALUES (?,?,?,?) ON CONFLICT(dia, grupo) DO UPDATE SET porcoes=excluded.porcoes, atualizado=excluded.atualizado",
                    (d.isoformat(), grupo, n, datetime.now().isoformat(timespec="seconds")))
        con.commit()
    finally:
        con.close()
    return {"dia": d.isoformat(), "grupo": grupo, "porcoes": n}


def do_dia(dia: str = "", hoje: date = None) -> dict:
    """{grupo: porções} do dia (zero quando não há registro)."""
    d = dia or (hoje or date.today()).isoformat()
    por = {r["grupo"]: r["porcoes"] for r in _ler("SELECT grupo, porcoes FROM alimentacao_diaria WHERE dia = ?", (d,))}
    return {g: por.get(g, 0) for g, _ in GRUPOS}


def serie(grupo: str, de: str) -> dict:
    return {r["dia"]: r["porcoes"] for r in _ler("SELECT dia, porcoes FROM alimentacao_diaria WHERE grupo = ? AND dia >= ? ORDER BY dia", (grupo, de))}


def agua_ml(de: str) -> dict:
    """mL por dia: o maior entre o registro da pessoa (copos) e o que veio do app Saúde."""
    import studio_saude as hs
    por_dia = {d: v for d, v in hs._serie_bruta("x:dietary_water", de).items()}
    for d, copos in serie("agua", de).items():
        por_dia[d] = max(por_dia.get(d, 0), copos * COPO_ML)
    return por_dia


def semana(hoje: date = None) -> list:
    """Os últimos 7 dias (do mais antigo ao de hoje) com as porções de cada grupo, para a pessoa ver o próprio hábito."""
    hoje = hoje or date.today()
    de = (hoje - timedelta(days=6)).isoformat()
    por = {}
    for r in _ler("SELECT dia, grupo, porcoes FROM alimentacao_diaria WHERE dia >= ?", (de,)):
        por.setdefault(r["dia"], {})[r["grupo"]] = r["porcoes"]
    return [{"dia": (hoje - timedelta(days=i)).isoformat(), **{g: por.get((hoje - timedelta(days=i)).isoformat(), {}).get(g, 0) for g, _ in GRUPOS}} for i in range(6, -1, -1)]
