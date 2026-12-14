"""Monta static/archipielago.html (fase 3 del rediseño de Tom) a partir de archipielago-base.html, la maqueta aprobada
del archipiélago (generada en ~/backups/rediseno-tom-2026-12-13/ con montar-archi.py, ya con Tierra rica y aligerada).
Le quita lo de maqueta (cabecera, mandos, notas), la pone a pantalla completa, con la hora real, y le añade el puente:
tocar una isla la acerca y enseña su tarjeta; tocar la tarjeta, o la isla otra vez, avisa {abrir: ruta}. La web la
abre encima del hub (hub.html) y Tom en una pantalla completa (ArchipielagoVista.swift, copia en ios/Hoy/Mundo/)."""
from pathlib import Path

AQUI = Path(__file__).resolve().parent


def rep(t, viejo, nuevo):
    assert t.count(viejo) == 1, viejo[:80]
    return t.replace(viejo, nuevo)


def zorro_al_dia(t):
    """Las páginas llevan dentro el motor de cuando se montaron: el zorro se cambia por el de mundo/bloque-vox.js."""
    b = (AQUI / "bloque-vox.js").read_text("utf-8")
    ini, fin = "  // ==== el zorro (generado por monta-zorro-mod.py: no editar aquí) ====\n", "  // ==== fin del zorro ====\n"
    i, j = t.index(ini), t.index(fin, t.index(ini)) + len(fin)
    return t[:i] + b[b.index(ini):b.index(fin) + len(fin)] + t[j:]


t = zorro_al_dia((AQUI / "archipielago-base.html").read_text("utf-8"))
t = rep(t, '<script src="https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js"></script>', '<script src="three-0.128.0.min.js"></script>')
# página de verdad: con su codificación y sin letras de fuera (en Tom va sin red); avisa «listo» al acabar de montarse
import re as _re
t = _re.sub(r'<link rel="preconnect" href="https://fonts\.googleapis\.com">\n<link rel="preconnect" href="https://fonts\.gstatic\.com" crossorigin>\n<link rel="stylesheet" href="https://fonts\.googleapis\.com/[^"]*">\n', "", t, count=1)
assert "fonts.googleapis" not in t
t = '<!doctype html>\n<html lang="es">\n<meta charset="utf-8">\n<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">\n' + t
t = rep(t, "  requestAnimationFrame(bucle);\n})();", "  requestAnimationFrame(bucle);\n  avisa({listo: true});\n})();")
t = rep(t, "</style>\n", """  /* la página de verdad: solo el archipiélago, a pantalla completa (lo de arriba es la maqueta) */
  html, body { height: 100%; }
  body { margin: 0; padding: 0 !important; overflow: hidden; background: transparent; -webkit-tap-highlight-color: transparent; }
  .cab, .mandos, .que, .islas, .pista { display: none !important; }
  .tarjeta { padding: 0 !important; margin: 0 !important; background: none !important; box-shadow: none !important; border-radius: 0 !important; max-width: none !important; }
  .escena { position: fixed !important; inset: 0; aspect-ratio: auto !important; min-height: 0 !important; border-radius: 0 !important; touch-action: none; }
  .foco { pointer-events: auto; cursor: pointer; left: 16px; right: 16px; top: auto; bottom: max(24px, env(safe-area-inset-bottom)); padding: 14px 16px;
    border-radius: 18px; background: color-mix(in srgb, var(--pantalla, #fff) 88%, transparent); backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px); }
  .escena.oscura .foco { background: rgba(14, 14, 14, .82); }
</style>
""")
# la hora real (la maqueta empezaba de noche para enseñar el faro)
t = rep(t, 'const estado = {variante: "mixto", apunta: -1, hora: "noche", tiempo: "sol"};', 'const estado = {variante: "mixto", apunta: -1, hora: "auto", tiempo: "sol"};')
# el puente con la web o la app
t = rep(t, "<script>\n(() => {\n", """<script>
(() => {
  const avisa = msg => {
    try { window.webkit?.messageHandlers?.mundo?.postMessage(msg); } catch (e) {}
    if (window.parent !== window) window.parent.postMessage({mundo: msg}, location.origin === "null" ? "*" : location.origin);
  };
  const RUTAS = {pueblo: "/habitos.html", ruina: "/entreno.html", arbol: "/salud.html", embalse: "/gastos.html", inversion: "/inversiones.html", pendientes: "/pendientes.html"};
  // los datos de verdad de cada isla: {islas: {pueblo: {...}, ...}} (lo manda el hub o Tom tras «listo»)
  // modo escenario (?modo=escenario, el hub de Tom): gira solo y despacio, sin tarjetas; los toques los lleva la app
  let ESCENARIO = new URLSearchParams(location.search).get("modo") === "escenario";
  if (ESCENARIO) document.documentElement.classList.add("escenario");
  const animoZorro = {alegre: false, fallo: 0};
  window.mundo = {estado(e) {
    if (!e) return;
    if (e.pausa != null) window.__pausa = !!e.pausa;
    if (e.alegre != null) animoZorro.alegre = !!e.alegre;
    if (e.fallo != null) animoZorro.fallo = +e.fallo || 0;
    if (e.angulo != null) { g.ang = +e.angulo; g.encaje = null; }   // las fotos del widget «Tu mundo», desde 8 ángulos
    // en grande dentro del hub (Tom): deja de girar solo y vuelven las tarjetas de las islas
    if (e.escenario != null) { ESCENARIO = !!e.escenario; document.documentElement.classList.toggle("escenario", ESCENARIO); if (ESCENARIO) enfoca(null); }
    // el faro apunta a la isla que te necesita hoy (/api/mundo: apunta) y el cielo, el tiempo de hoy
    if (e.apunta !== undefined) estado.apunta = e.apunta ? ISLAS.findIndex(I => I.id === e.apunta.id) : -1;
    if (e.tiempo && e.tiempo !== estado.tiempo) { estado.tiempo = e.tiempo; alTiempo(); }
    if (!e.islas) return;
    for (const [id, d] of Object.entries(e.islas)) { try { MODS[id] && MODS[id].pon && MODS[id].pon(d); } catch (err) {} }
    ensucia(true);
  }};
  addEventListener("message", e => { if ((e.origin === location.origin || location.origin === "null") && e.data && e.data.mundoEstado) window.mundo.estado(e.data.mundoEstado); });
""")
t = rep(t, "${ISLAS[i].sec} · en Tom, tocar aquí abriría la sección", "${ISLAS[i].sec} · toca para abrir")
t = rep(t, "    return {g, mallas, extras, vox: new Map(), animando: false, caps: CAPS};\n  });\n",
          "    return {g, mallas, extras, vox: new Map(), animando: false, caps: CAPS};\n  });\n"
          "  // el zorro vive en Hoy, la isla del centro: pasea, se sienta, husmea; de noche duerme (ZORRO de bloque-vox.js)\n"
          "  const zorroHoy = ZORRO.acompanante({padre: grupos[0].g, escala: .42, cerca: [4, 6, 4], modo: \"ronda\",\n"
          "    fallo: () => animoZorro.fallo, alegre: () => animoZorro.alegre, noche: () => noche});\n")
t = rep(t, "    const mapas = componer(), ahora = performance.now();\n", "    const mapas = componer(), ahora = performance.now();\n    zorroHoy.suelo(mapas[0]);\n")
t = rep(t, "    const tt = ahora / 1000;\n", "    const tt = ahora / 1000;\n    zorroHoy.mueve(tt, dt);\n    if (ESCENARIO && !g.arrastra && !g.encaje) g.ang += dt * .05;   // en el hub gira solo, despacio\n")
t = rep(t, "    if (document.hidden || !visible) return;", "    if (document.hidden || !visible || window.__pausa) return;")
t = rep(t, "const objZoom = foco == null ? 1 : 2.3,", "const objZoom = foco == null ? (ESCENARIO ? 1.6 : 1) : 2.3,")
# el faro también de día cuando apunta a una isla (antes solo se encendía de noche)
t = rep(t, "    const encendido = Math.max(0, (noche - .15) / .85);", "    const encendido = Math.max(0, (noche - .15) / .85, estado.apunta > 0 ? .55 : 0);")
# tocar al zorro: reacciona (antes de mirar si el toque ha dado en una isla)
t = rep(t, "    let mejor = null, dmin = .26 / vista.zoom;\n", "    { const z = zorroHoy.donde(new THREE.Vector3()); z.y += .8; z.project(cam); if (Math.hypot(z.x - px, (z.y - py) * .8) < .03 + .035 * vista.zoom) { zorroHoy.toca(); return; } }\n    let mejor = null, dmin = .26 / vista.zoom;\n")
t = rep(t, "</style>\n", "  .escenario .foco { display: none !important; }\n</style>\n")
# cada isla enfocada se avisa (la web enseña debajo los datos de su sección): {foco: id} o {foco: null}
t = rep(t, '    botonesIsla.forEach((b, j) => b.setAttribute("aria-pressed", j === i));\n', '    botonesIsla.forEach((b, j) => b.setAttribute("aria-pressed", j === i));\n    avisa({foco: i != null && i > 0 ? ISLAS[i].id : null});\n')
t = rep(t, "    enfoca(mejor === foco ? null : mejor);\n", """    if (mejor != null && mejor === foco && RUTAS[ISLAS[mejor].id]) { avisa({abrir: RUTAS[ISLAS[mejor].id]}); return; }
    enfoca(mejor === foco ? null : mejor);
""")
t = rep(t, '  el.addEventListener("pointerdown", e => { g.arrastra = true;', """  focoEl.addEventListener("pointerdown", e => e.stopPropagation());
  focoEl.addEventListener("pointerup", e => e.stopPropagation());
  focoEl.addEventListener("click", e => { e.stopPropagation(); if (foco != null && RUTAS[ISLAS[foco].id]) avisa({abrir: RUTAS[ISLAS[foco].id]}); });
  el.addEventListener("pointerdown", e => { g.arrastra = true;""")
# fase 4: cada isla recibe sus datos de verdad (GET /api/mundo, series.islas) con su `pon`; luego se vuelve a montar
PON = {
    "    return () => { const P = Constructor(); pueblo(P); return P; };":
        "    return Object.assign(() => { const P = Constructor(); pueblo(P); return P; }, {pon: d => { if (d.habitos) habitos.splice(0, habitos.length, ...d.habitos.map(h => ({n: h.n, racha: h.racha, hoy: h.hoy, f: h.f, obj: h.f}))); }});",
    "    return () => { const P = Constructor(); isla(P); return P; };\n  })(DOC);\n  MODS.arbol":
        "    return Object.assign(() => { const P = Constructor(); isla(P); return P; }, {pon: d => { for (const x of DISC) if (d[x.k] != null) x.v = Math.min(x.max, d[x.k]); if (d.hoy != null) estado.hoy = d.hoy; if (d.f != null) estado.f = estado.obj = d.f; }});\n  })(DOC);\n  MODS.arbol",
    "    return () => { const P = Constructor(); casitas(P, arbol(P)); return P; };":
        "    return Object.assign(() => { const P = Constructor(); casitas(P, arbol(P)); return P; }, {pon: d => { for (const c of CASITAS) if (d[c.k] != null) c.sem = d[c.k]; if (d.semanas != null) estado.semanas = d.semanas; if (d.f != null) estado.f = estado.obj = d.f; }});",
    "    return () => { const P = Constructor(); isla(P); return P; };\n  })(DOC);\n  MODS.inversion":
        "    return Object.assign(() => { const P = Constructor(); isla(P); return P; }, {pon: d => { for (const k of [\"meses\", \"queda\", \"f\"]) if (d[k] != null) estado[k] = d[k]; estado.obj = estado.f; }});\n  })(DOC);\n  MODS.inversion",
    "    return () => { const P = Constructor(); isla(P); return P; };\n  })(DOC);\n  MODS.pendientes":
        "    return Object.assign(() => { const P = Constructor(); isla(P); return P; }, {pon: d => { for (const k of [\"meses\", \"R\", \"div\", \"hoy\", \"f\"]) if (d[k] != null) estado[k] = d[k]; estado.obj = estado.f; if (d.pos && d.pos.length) POS.splice(0, POS.length, ...d.pos); }});\n  })(DOC);\n  MODS.pendientes",
    "    return () => { const P = Constructor(); isla(P); voxBarco(estado.ciclo).forEach(([x, y, z, c]) => P.put(x, y, z + 5, c, true)); return P; };":
        "    return Object.assign(() => { const P = Constructor(); isla(P); voxBarco(estado.ciclo).forEach(([x, y, z, c]) => P.put(x, y, z + 5, c, true)); return P; }, {pon: d => { for (const k of [\"hechas\", \"por\", \"curso\", \"atr\", \"bloq\", \"ciclo\", \"f\"]) if (d[k] != null) estado[k] = d[k]; estado.obj = estado.f; }});",
}
for viejo, nuevo in PON.items():
    t = rep(t, viejo, nuevo)
(AQUI.parent / "static" / "archipielago.html").write_text(t, "utf-8")
print("static/archipielago.html", len(t) // 1024, "KB")
