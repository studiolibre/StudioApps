#!/usr/bin/env python3
"""Vagas de emprego, na área Carreira do Studio Miner.

A pessoa informa até 5 cargos ou termos (por exemplo "engenheiro de dados") e liga as fontes: as páginas públicas de vagas do Vagas.com.br e do portal de vagas da Gupy
(que reúne as páginas de carreira de muitas empresas). Todo dia o Miner lê essas páginas, respeitando o robots.txt, sem login e sem captcha, e avisa cada vaga nova.
A primeira leitura só registra as vagas que já existem. O LinkedIn não tem leitura automática permitida e a Catho bloqueia leitores automáticos: para eles, use o
alerta de vagas por e-mail de cada site, que o Correio do Miner lê como qualquer e-mail oficial.
"""
import html
import json
import re
import sys
import unicodedata
import urllib.parse
from datetime import timedelta

import studio_cidadania as cid
import studio_miner_dados as dados

CHAVE, ROTULO, INTERVALO = "vagas", "Vagas de emprego", timedelta(hours=12)
MAX_TERMOS = 5
MAX_AVISOS = 15
MAX_VISTAS = 600
FONTES = {"vagas_com": "Vagas.com.br", "gupy": "Gupy"}


def _e(t) -> str:
    return html.escape(str(t), quote=True)


def configurado(c: dict) -> bool:
    return bool(c.get("termos")) and bool(c.get("fontes"))


def _slug(t: str) -> str:
    s = unicodedata.normalize("NFKD", t).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9]+", "-", s).strip("-")


def salvar(campos: dict) -> str:
    c = cid.cfg(CHAVE)
    termos = cid.lista(campos.get("termos", ""), minimo=3, maximo_item=60, maximo=MAX_TERMOS, o_que="cargos")
    fontes = [k for k in FONTES if campos.get(k) == "1"]
    if termos and not fontes:
        raise dados.ErroMiner("Escolha pelo menos uma fonte de vagas.")
    c.update({"termos": termos, "fontes": fontes, "remoto": campos.get("remoto") == "1"})
    c.setdefault("vistas", [])
    cid.salvar_cfg(CHAVE, c)
    return "Vagas salvas. A primeira leitura registra as vagas existentes; os avisos vêm das vagas novas."


def _pagina(url: str, c, nome: str) -> str:
    if not cid.robots_permite(url, c.urlopen):
        raise cid.ErroFonte(f"{nome} não permite a leitura automática (robots.txt).")
    _, corpo, _ = cid.http(url, {"Accept": "text/html"}, urlopen=c.urlopen, dormir=c.dormir, nome=nome, limite=3_000_000)
    return corpo.decode("utf-8", "replace")


def vagas_com(termo: str, c) -> list:
    pg = _pagina(f"https://www.vagas.com.br/vagas-de-{_slug(termo)}", c, "O Vagas.com.br")
    vagas, vistos = [], set()
    for m in re.finditer(r'<a[^>]+href="(/vagas/v(\d+)/[^"]+)"[^>]*>(.*?)</a>', pg, re.S):
        ident = "vc" + m.group(2)
        titulo = cid.limpo(re.sub(r"<[^>]+>", " ", html.unescape(m.group(3))), 120)
        if ident in vistos or not titulo:
            continue
        vistos.add(ident)
        vagas.append({"id": ident, "titulo": titulo, "empresa": "", "onde": "", "url": "https://www.vagas.com.br" + m.group(1), "fonte": "Vagas.com.br"})
    return vagas


def gupy(termo: str, c) -> list:
    pg = _pagina("https://portal.gupy.io/job-search/term=" + urllib.parse.quote(termo), c, "A Gupy")
    m = re.search(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', pg, re.S)
    if not m:
        raise cid.ErroFonte("A Gupy respondeu num formato inesperado.")
    try:
        itens = json.loads(m.group(1))["props"]["pageProps"]["initialJobList"]["data"]
    except (ValueError, KeyError, TypeError):
        raise cid.ErroFonte("A Gupy respondeu num formato inesperado.") from None
    vagas = []
    for j in itens if isinstance(itens, list) else []:
        if not isinstance(j, dict) or not j.get("id") or not str(j.get("jobUrl", "")).startswith("https://"):
            continue
        onde = "remoto" if j.get("workplaceType") == "remote" else ", ".join(x for x in (j.get("city"), j.get("state")) if x)
        vagas.append({"id": "gp" + str(j["id"]), "titulo": cid.limpo(j.get("name"), 120), "empresa": cid.limpo(j.get("careerPageName"), 60), "onde": onde,
                      "url": j["jobUrl"], "fonte": "Gupy", "remoto": j.get("workplaceType") == "remote"})
    return vagas


def alerta_vaga(v: dict, termo: str) -> dict:
    quem = f" na empresa {v['empresa']}" if v.get("empresa") else ""
    onde = f" Local: {v['onde']}." if v.get("onde") else ""
    return {"id": f"vaga:{v['id']}", "titulo": f"Vaga nova: {v['titulo'][:70]}", "nivel": "medio", "fonte": "carreira",
            "resumo": f"{v['fonte']} publicou a vaga {v['titulo']}{quem}, que combina com o termo {termo}.{onde} O que significa: é uma vaga aberta agora; as primeiras candidaturas "
                      f"costumam ter mais chance. O que fazer: abra a vaga no site de origem, confira requisitos e prazo e candidate-se se fizer sentido. Endereço: {v['url']}"}


def executar(c) -> dict:
    conf = cid.cfg(CHAVE)
    vistas = list(conf.get("vistas", []))
    primeira = not conf.get("iniciado")
    novos, erros = 0, []
    for termo in conf.get("termos", []):
        for fonte in conf.get("fontes", []):
            try:
                vagas = {"vagas_com": vagas_com, "gupy": gupy}[fonte](termo, c)
            except cid.ErroFonte as ex:
                erros.append(str(ex))
                continue
            for v in vagas:
                if conf.get("remoto") and v.get("remoto") is False:
                    continue
                if v["id"] in vistas:
                    continue
                vistas.append(v["id"])
                if not primeira and novos < MAX_AVISOS:
                    novos += c.avisar(alerta_vaga(v, termo))
    if not erros or len(erros) < len(conf.get("termos", [])) * len(conf.get("fontes", [])):
        conf["iniciado"] = True
    conf["vistas"] = vistas[-MAX_VISTAS:]
    cid.salvar_cfg(CHAVE, conf)
    return {"novos": novos, "erros": erros, "resumo": f"{len(conf.get('termos', []))} termo(s)"}


def formulario(csrf: str) -> str:
    c = cid.cfg(CHAVE)
    est = cid.estado(sys.modules[__name__])
    marcas = "".join(f'<p><input id="vg-{k}" type="checkbox" name="{k}" value="1"{" checked" if k in c.get("fontes", []) else ""}> <label for="vg-{k}">{_e(v)}</label></p>' for k, v in FONTES.items())
    return ('<h2 id="h-vagas">Vagas de emprego</h2>'
            f'<form method="post" action="/ajustes/fontes/{CHAVE}"><input type="hidden" name="csrf" value="{_e(csrf)}">'
            f'<p><label for="vgt">Cargos ou termos (um por linha, até {MAX_TERMOS})</label><br><textarea id="vgt" name="termos" rows="3" cols="40">{_e(chr(10).join(c.get("termos", [])))}</textarea></p>'
            f'{marcas}<p><input id="vg-r" type="checkbox" name="remoto" value="1"{" checked" if c.get("remoto") else ""}> <label for="vg-r">Só vagas remotas (vale para a Gupy)</label></p>'
            '<button type="submit">Salvar vagas</button></form>' + (f'<p class="meta" role="status">{_e(est)}</p>' if est else ""))
