#!/usr/bin/env python3
"""Rotina de saúde por pessoa: o que roda depois de cada coleta e o resumo diário.

O dono tem o resumo das 7h também no fluxo do n8n (com texto redigido pelo modelo). Aqui roda o mesmo para os convidados, e vale para o dono quando
o fluxo não existe: o resumo é montado por regras a partir do que já está no banco da pessoa, comparando com o normal dela, e nunca é diagnóstico.
Tudo roda dentro de `banco.da_pessoa(pessoa)` e `pessoas.definir(pessoa)`: cada pessoa usa só os dados dela.
"""
import json
import sys
import time
from datetime import datetime, timedelta

import studio_alertas as alertas
import studio_anomalias as anomalias
import studio_avisos as avisos
import studio_banco as banco
import studio_notificar as notificar
import studio_pessoas as pessoas
import studio_saude as saude

def _hora_resumo() -> tuple:
    """Hora do resumo diário (padrão 7h, igual à do fluxo do n8n; STUDIO_SAUDE_RESUMO_HORA=HH:MM troca)."""
    import os
    try:
        h, m = os.environ.get("STUDIO_SAUDE_RESUMO_HORA", "7:00").split(":")
        return (max(0, min(23, int(h))), max(0, min(59, int(m))))
    except ValueError:
        return (7, 0)


def apos_coleta(res: dict) -> dict:
    """Avisos que nascem de uma coleta (ECG com fibrilação, pulso alto na madrugada, anomalias). Mexe em `res['triagem']` e o devolve.
    Cada falha é registrada e ignorada: os dados já foram gravados."""
    for f in res.pop("ecg_fibrilacao", []):   # a Apple classificou como fibrilação atrial: não é diagnóstico
        try:
            alertas.publicar({"id": f["id"], "titulo": "ECG classificado pela Apple como fibrilação atrial",
                              "resumo": f"Gravação de {f['inicio']}. Não é diagnóstico: mostre ao seu médico.", "nivel": "alto", "fonte": "saude"})
            res["triagem"] = res.get("triagem", 0) + 1
        except Exception as e:  # noqa: BLE001
            sys.stderr.write(f"{time.strftime('%H:%M:%S')} aviso do ECG falhou: {str(e)[:120]}\n")
    try:
        alerta = saude.alerta_fc() if res.get("fc_horas") else None
        if alerta:
            alertas.publicar(alerta)
            res["triagem"] = res.get("triagem", 0) + 1
    except Exception as e:  # noqa: BLE001
        sys.stderr.write(f"{time.strftime('%H:%M:%S')} alerta de frequência cardíaca falhou: {str(e)[:120]}\n")
    try:
        alerta = anomalias.alerta()
        if alerta:
            estado_novo = alerta.pop("_estado", None)
            alertas.publicar(alerta)
            if estado_novo:
                anomalias.salvar_estado(estado_novo)   # só depois de publicado: aviso perdido não conta como entregue
            res["triagem"] = res.get("triagem", 0) + 1
    except Exception as e:  # noqa: BLE001
        sys.stderr.write(f"{time.strftime('%H:%M:%S')} alerta de anomalias falhou: {str(e)[:120]}\n")
    return res


def _valor(dia: str, metrica: str):
    r = saude._ler("SELECT valor FROM saude_diaria WHERE dia = ? AND metrica = ?", (dia, metrica))
    return r[0]["valor"] if r else None


def _duracao(minutos) -> str:
    m = int(round(minutos))
    return f"{m // 60} h {m % 60:02d} min" if m >= 60 else f"{m} min"


def montar_resumo(hoje: str = None) -> str:
    """Texto do resumo do dia: sono da noite, passos de ontem e o que saiu do normal da pessoa (ou que nada saiu)."""
    hoje = hoje or datetime.now().strftime("%Y-%m-%d")
    ontem = (datetime.strptime(hoje, "%Y-%m-%d") - timedelta(days=1)).strftime("%Y-%m-%d")
    linhas = []
    sono, passos = _valor(hoje, "sono_total"), _valor(ontem, "passos")
    if sono:
        linhas.append(f"Sono da noite: {_duracao(sono)}.")
    if passos:
        linhas.append(f"Passos de ontem: {int(passos)}.")
    r = anomalias.analisar(hoje)
    fortes = [a for a in r["achados"] if a["nivel"] == "forte"]
    outros = [a for a in r["achados"] if a["nivel"] != "forte"]
    if r["combos"]:
        linhas += [c["texto"] + "." for c in r["combos"]]
    if fortes or outros:
        linhas.append("Mudanças em relação ao seu normal dos últimos 30 dias: " + "; ".join(a["texto"] for a in (fortes + outros)[:5]) + ".")
    elif r["analisadas"]:
        linhas.append("Nada saiu do esperado em relação ao seu normal dos últimos 30 dias.")
    else:
        linhas.append("Ainda estou formando o seu normal de referência; os números acima são só registro.")
    linhas.append("Procure atendimento médico se houver febre, falta de ar, dor no peito, palpitação forte, desmaio ou confusão. Este resumo não é diagnóstico.")
    return "\n".join(linhas)


def resumo_do_dia(hoje: str = None) -> dict:
    """Grava o resumo do dia da pessoa em uso (saude_resumos e subaba Alertas) e avisa pelo app, se ela o tiver. Uma vez por dia."""
    hoje = hoje or datetime.now().strftime("%Y-%m-%d")
    if saude._ler("SELECT 1 FROM saude_resumos WHERE dia = ?", (hoje,)):
        return {"feito": False, "motivo": "já existe"}
    if not saude._ler("SELECT 1 FROM saude_diaria WHERE dia >= ? LIMIT 1", ((datetime.strptime(hoje, "%Y-%m-%d") - timedelta(days=2)).strftime("%Y-%m-%d"),)):
        return {"feito": False, "motivo": "sem dados recentes"}
    texto = montar_resumo(hoje)
    banco.gravar("saude_resumos", [{"dia": hoje, "titulo": "Saúde", "texto": texto}])
    avisos.do_servico("saude").gravar("Saúde: resumo do dia", texto)
    app = notificar.enviar(avisos.texto_bark("saude"))
    return {"feito": True, "app": app}


def rodar_convidados(agora: datetime = None) -> dict:
    """A partir da hora do resumo (7h), faz o resumo do dia de cada convidado que ainda não tem. Devolve {pessoa: resultado}."""
    agora = agora or datetime.now()
    if (agora.hour, agora.minute) < _hora_resumo():
        return {}
    saida = {}
    for p in pessoas.existentes(banco.DB_DIR):
        if p == pessoas.DONO:
            continue   # o dono tem o fluxo do n8n, com o texto redigido pelo modelo
        try:
            with pessoas.definir(p), banco.da_pessoa(p):
                saida[p] = resumo_do_dia(agora.strftime("%Y-%m-%d"))
        except Exception as e:  # noqa: BLE001 - uma pessoa com problema não impede as outras
            sys.stderr.write(f"{time.strftime('%H:%M:%S')} resumo de saúde ({p}): {type(e).__name__}: {str(e)[:120]}\n")
    return saida
