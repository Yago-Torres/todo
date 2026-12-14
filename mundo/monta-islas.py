"""Monta static/isla-<id>.html (fase 4 del rediseño de Tom): la isla de cada sección, de verdad, con el zorro.
Parte de las maquetas aprobadas (mundo/islas-base/, ya con Tierra rica y el zorro acompañante; se generaron en
~/backups/rediseno-tom-2026-12-13/) y les quita lo de maqueta (cabecera, mandos, notas), la pone a pantalla completa,
con la hora real, sin letras de fuera (en Tom van sin red) y con el puente:

    entra  window.mundo.estado({isla: {...}, pausa})   los datos de /api/mundo (series.islas) para esta isla
    sale   {listo}  al montarse;  {toque: "isla"}  al tocarla en modo franja (?modo=franja)

Tom las enseña arriba de cada sección (IslaSeccion.swift, copia en ios/Hoy/Mundo/): en franja, y al tocarla, a pantalla
completa con sus zonas. Los datos se aplican con las mismas cuentas que el archipiélago (monta-archi.py)."""
import re
from pathlib import Path

AQUI = Path(__file__).resolve().parent

# página de la maqueta → id de la isla (el de /api/mundo) y cómo se le ponen los datos
ISLAS = {
    "habitos": ("pueblo", "if (d.habitos) habitos.splice(0, habitos.length, ...d.habitos.map(h => ({n: h.n, racha: h.racha, hoy: h.hoy, f: h.f, obj: h.f})));"),
    "entreno": ("ruina", "for (const x of DISC) if (d[x.k] != null) x.v = Math.min(x.max, d[x.k]); if (d.hoy != null) estado.hoy = d.hoy; if (d.f != null) estado.f = estado.obj = d.f;"),
    "salud": ("arbol", "for (const c of CASITAS) if (d[c.k] != null) c.sem = d[c.k]; if (d.semanas != null) estado.semanas = d.semanas; if (d.f != null) estado.f = estado.obj = d.f;"),
    "dinero": ("embalse", "for (const k of [\"meses\", \"queda\", \"f\"]) if (d[k] != null) estado[k] = d[k]; estado.obj = estado.f;"),
    "distrito": ("inversion", "for (const k of [\"meses\", \"R\", \"div\", \"hoy\", \"f\"]) if (d[k] != null) estado[k] = d[k]; estado.obj = estado.f; if (d.pos && d.pos.length) POS.splice(0, POS.length, ...d.pos);"),
    "puerto": ("pendientes", "for (const k of [\"hechas\", \"por\", \"curso\", \"atr\", \"bloq\", \"ciclo\", \"f\"]) if (d[k] != null) estado[k] = d[k]; estado.obj = estado.f;"),
}


def rep(t, viejo, nuevo):
    assert t.count(viejo) == 1, viejo[:80]
    return t.replace(viejo, nuevo)


def zorro_al_dia(t):
    """Las páginas llevan dentro el motor de cuando se montaron: el zorro se cambia por el de mundo/bloque-vox.js."""
    b = (AQUI / "bloque-vox.js").read_text("utf-8")
    ini, fin = "  // ==== el zorro (generado por monta-zorro-mod.py: no editar aquí) ====\n", "  // ==== fin del zorro ====\n"
    i, j = t.index(ini), t.index(fin, t.index(ini)) + len(fin)
    return t[:i] + b[b.index(ini):b.index(fin) + len(fin)] + t[j:]


for pagina, (id_, pon) in ISLAS.items():
    t = zorro_al_dia((AQUI / "islas-base" / f"isla-{pagina}.html").read_text("utf-8"))
    t = rep(t, '<script src="https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js"></script>', '<script src="three-0.128.0.min.js"></script>')
    t = re.sub(r'<link rel="preconnect" href="https://fonts\.googleapis\.com">\n<link rel="preconnect" href="https://fonts\.gstatic\.com" crossorigin>\n<link rel="stylesheet" href="https://fonts\.googleapis\.com/[^"]*">\n', "", t, count=1)
    assert "fonts.googleapis" not in t, pagina
    t = '<!doctype html>\n<html lang="es">\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">\n' + t
    t = rep(t, "</style>\n", """  /* la isla de verdad: solo la escena, a pantalla completa (lo demás era de la maqueta) */
  html, body { height: 100%; }
  body { margin: 0; padding: 0 !important; overflow: hidden; background: transparent; -webkit-tap-highlight-color: transparent; }
  .cab, .lista, .panel, .que, .bajo, .pista, .mandos, .tabla { display: none !important; }
  .tarjeta { padding: 0 !important; margin: 0 !important; background: none !important; box-shadow: none !important; border-radius: 0 !important; max-width: none !important; }
  .escena { position: fixed !important; inset: 0 !important; width: auto !important; height: auto !important; max-height: none !important; aspect-ratio: auto !important; min-height: 0 !important; border-radius: 0 !important; touch-action: none; }
  .franja .foco, .franja .zonas { display: none !important; }
  /* todo lo de la maqueta fuera de la vista; solo queda la escena (fija, a pantalla completa) */
  body * { visibility: hidden; }
  .escena, .escena * { visibility: visible; }
  .franja .foco, .franja .zonas, .franja .foco *, .franja .zonas * { visibility: hidden; }
</style>
""")
    # la hora real (las maquetas empezaban de día)
    t, n = re.subn(r'(const estado = \{[^}]*)hora: "dia"', r'\1hora: HORA_REAL', t, count=1)
    assert n == 1, pagina
    t = rep(t, "<script>\n(() => {\n", f"""<script>
(() => {{
  const avisa = msg => {{
    try {{ window.webkit?.messageHandlers?.mundo?.postMessage(msg); }} catch (e) {{}}
    if (window.parent !== window) window.parent.postMessage({{mundo: msg}}, location.origin === "null" ? "*" : location.origin);
  }};
  const HORA_REAL = (h => h >= 8 && h < 18 ? "dia" : (h >= 18 && h < 21) || (h >= 6 && h < 8) ? "tarde" : "noche")(new Date().getHours());
  // en franja (arriba de la sección) tocarla pide abrirla a pantalla completa; arrastrar la sigue girando
  const FRANJA = new URLSearchParams(location.search).get("modo") === "franja";
  if (FRANJA) document.documentElement.classList.add("franja");
  let toque0 = null;
  addEventListener("pointerdown", e => {{ toque0 = [e.clientX, e.clientY]; }}, true);
  addEventListener("pointerup", e => {{
    if (!toque0 || Math.hypot(e.clientX - toque0[0], e.clientY - toque0[1]) >= 6) return;
    if (FRANJA) {{ avisa({{toque: "isla"}}); return; }}
    // a pantalla completa, tocar al zorro lo hace reaccionar
    try {{ const z = zorro.donde(new THREE.Vector3()); z.y += .8; z.project(cam); const b = document.getElementById("esc").getBoundingClientRect();
      const px = (e.clientX - b.left) / b.width * 2 - 1, py = -((e.clientY - b.top) / b.height) * 2 + 1;
      if (Math.hypot(z.x - px, (z.y - py) * .8) < .07) zorro.toca(); }} catch (err) {{}}
  }}, true);
  // los datos de verdad de esta isla ({id_} en /api/mundo) y la pausa cuando no se ve
  window.mundo = {{estado(e) {{
    if (!e) return;
    if (e.pausa != null) window.__pausa = !!e.pausa;
    if (e.isla) {{ const d = e.isla; try {{ {pon} }} catch (err) {{}} try {{ pinta(); }} catch (err) {{}} ensucia(true); }}
  }}}};
  addEventListener("message", e => {{ if ((e.origin === location.origin || location.origin === "null") && e.data && e.data.mundoEstado) window.mundo.estado(e.data.mundoEstado); }});
""")
    t = rep(t, "    if (document.hidden) return;\n", "    if (document.hidden || window.__pausa) return;\n")
    # en franja, la cámara más cerca: la franja es baja y las islas altas (el pueblo, el árbol) quedarían pequeñas
    t = rep(t, "cam.zoom = vista.zoom;", "cam.zoom = vista.zoom * (FRANJA ? 1.3 : 1);")
    t = rep(t, "requestAnimationFrame(bucle);\n})();", "requestAnimationFrame(bucle);\n  avisa({listo: true});\n})();")
    (AQUI.parent / "static" / f"isla-{id_}.html").write_text(t, "utf-8")
    print(f"static/isla-{id_}.html", len(t) // 1024, "KB")
