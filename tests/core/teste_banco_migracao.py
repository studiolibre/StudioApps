"""Migração do banco pessoal: heimdall.db e studio.db viram studiolibre.db (dono e pessoas), com cópia de segurança, sem sobrescrever nem apagar."""
import sqlite3
import sys
import tempfile
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(RAIZ))
import studio_pastas as sp  # noqa: E402

falhas = 0


def confere(nome, ok, extra=""):
    global falhas
    print(("ok   " if ok else "FALHOU ") + nome + ("" if ok else f" ({extra})"))
    falhas += 0 if ok else 1


def banco(arq, valor):
    arq.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(arq)
    con.execute("PRAGMA journal_mode=WAL")
    con.execute("CREATE TABLE IF NOT EXISTS t (v TEXT)")
    con.execute("INSERT INTO t VALUES (?)", (valor,))
    con.commit()
    con.close()


d = Path(tempfile.mkdtemp())
banco(d / "heimdall.db", "dono")
banco(d / "people" / "ana" / "heimdall.db", "ana")
(d / "copies").mkdir()
(d / "copies" / "heimdall-2026-11-20.db").write_text("c")
sp.migrar_bancos(d)
confere("dono: studiolibre.db existe e heimdall.db saiu", (d / "studiolibre.db").is_file() and not (d / "heimdall.db").exists())
confere("dado preservado", sqlite3.connect(d / "studiolibre.db").execute("SELECT v FROM t").fetchone()[0] == "dono")
confere("fica cópia de segurança", (d / "heimdall.db.antes-do-studiolibre").is_file())
confere("pessoa migrada", sqlite3.connect(d / "people" / "ana" / "studiolibre.db").execute("SELECT v FROM t").fetchone()[0] == "ana")
confere("cópias diárias renomeadas", (d / "copies" / "studiolibre-2026-11-20.db").is_file() and not (d / "copies" / "heimdall-2026-11-20.db").exists())
sp.migrar_bancos(d)
confere("rodar de novo não muda nada", (d / "studiolibre.db").is_file() and not (d / "heimdall.db").exists())
e = Path(tempfile.mkdtemp())
banco(e / "heimdall.db", "velho")
banco(e / "studiolibre.db", "novo")
sp.migrar_bancos(e)
confere("se studiolibre.db já existe, nada é sobrescrito nem apagado", sqlite3.connect(e / "studiolibre.db").execute("SELECT v FROM t").fetchone()[0] == "novo" and (e / "heimdall.db").is_file())
g = Path(tempfile.mkdtemp())
banco(g / "studio.db", "meio")
(g / "copies").mkdir()
(g / "copies" / "studio-2026-11-26.db").write_text("c")
sp.migrar_bancos(g)
confere("studio.db também vira studiolibre.db, com cópias", sqlite3.connect(g / "studiolibre.db").execute("SELECT v FROM t").fetchone()[0] == "meio" and (g / "studio.db.antes-do-studiolibre").is_file() and (g / "copies" / "studiolibre-2026-11-26.db").is_file())
print("\nFALHAS:", falhas)
sys.exit(1 if falhas else 0)
