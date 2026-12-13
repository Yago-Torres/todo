"""Monta static/mundo.html (el mundo de vóxeles del rediseño de Tom) a partir de plantilla.html, el motor
(bloque-vox.js, con el zorro) y la escena (escena-hoy.js). La web la sirve tal cual y la app de iPhone la lleva en su
paquete (ios/Hoy/Mundo/, junto a three-0.128.0.min.js). El motor y el zorro salen de las maquetas del rediseño
(~/backups/rediseno-tom-2026-12-13/, monta-zorro-mod.py); aquí se copian ya montados."""
from pathlib import Path

AQUI = Path(__file__).resolve().parent
t = (AQUI / "plantilla.html").read_text("utf-8")
for marca, fichero in (("/*BLOQUE*/", "bloque-vox.js"), ("/*ESCENA*/", "escena-hoy.js")):
    assert t.count(marca) == 1, marca
    t = t.replace(marca, (AQUI / fichero).read_text("utf-8"))
(AQUI.parent / "static" / "mundo.html").write_text(t, "utf-8")
print("static/mundo.html", len(t) // 1024, "KB")
