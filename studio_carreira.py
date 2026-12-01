#!/usr/bin/env python3
"""Carreira no Studio Miner: concursos, editais, bolsas e processos seletivos.

A pessoa informa os termos que acompanha (cargo, área, instituição) e os endereços de páginas ou feeds (RSS) onde as oportunidades são publicadas: página de concursos
de um órgão, de uma banca, de uma universidade ou de uma agência de fomento. Todo dia o Miner lê cada endereço (respeitando o robots.txt, sem login e sem captcha)
e avisa os trechos com os termos. Os editais de contratação pública também chegam pela fonte Licitações, e as publicações oficiais pelo Diário Oficial.
"""
import html
import sys
from datetime import timedelta

import studio_cidadania as cid
import studio_diarios as diarios
import studio_miner_dados as dados

CHAVE, ROTULO, INTERVALO = "carreira", "Concursos, editais e bolsas", timedelta(hours=20)
MAX_PAGINAS = 10


def _e(t) -> str:
    return html.escape(str(t), quote=True)


def configurado(c: dict) -> bool:
    return bool(c.get("palavras")) and bool(c.get("paginas"))


def salvar(campos: dict) -> str:
    c = {"palavras": cid.lista(campos.get("palavras", "")), "paginas": []}
    for t in cid.lista(campos.get("paginas", ""), minimo=12, maximo_item=300, maximo=MAX_PAGINAS, o_que="páginas ou feeds"):
        c["paginas"].append(cid.validar_url(t))
    cid.salvar_cfg(CHAVE, c)
    return "Concursos, editais e bolsas salvos."


def executar(c) -> dict:
    conf = cid.cfg(CHAVE)
    novos, erros = diarios.vigiar(conf.get("paginas", []), conf.get("palavras", []), c, fonte="carreira", rotulo="Oportunidade em")
    return {"novos": novos, "erros": erros, "resumo": f"{len(conf.get('paginas', []))} página(s)"}


def formulario(csrf: str) -> str:
    c = cid.cfg(CHAVE)
    est = cid.estado(sys.modules[__name__])
    return ('<h2 id="h-carreira">Concursos, editais e bolsas</h2>'
            f'<form method="post" action="/ajustes/fontes/{CHAVE}"><input type="hidden" name="csrf" value="{_e(csrf)}">'
            f'<p><label for="kpal">Termos a procurar (um por linha)</label><br><textarea id="kpal" name="palavras" rows="4" cols="40">{_e(chr(10).join(c.get("palavras", [])))}</textarea></p>'
            f'<p><label for="kpag">Páginas ou feeds de oportunidades (endereço https, um por linha, até {MAX_PAGINAS})</label><br>'
            f'<textarea id="kpag" name="paginas" rows="3" cols="50">{_e(chr(10).join(c.get("paginas", [])))}</textarea></p>'
            '<button type="submit">Salvar oportunidades</button></form>' + (f'<p class="meta" role="status">{_e(est)}</p>' if est else ""))
