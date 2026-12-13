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


t = (AQUI / "archipielago-base.html").read_text("utf-8")
t = rep(t, '<script src="https://cdnjs.cloudflare.com/ajax/libs/three.js/r128/three.min.js"></script>', '<script src="three-0.128.0.min.js"></script>')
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
  addEventListener("load", () => avisa({listo: true}));
""", ) if False else t.replace("<script>\n(() => {\n", """<script>
(() => {
  const avisa = msg => {
    try { window.webkit?.messageHandlers?.mundo?.postMessage(msg); } catch (e) {}
    if (window.parent !== window) window.parent.postMessage({mundo: msg}, location.origin === "null" ? "*" : location.origin);
  };
  const RUTAS = {pueblo: "/habitos.html", ruina: "/entreno.html", arbol: "/salud.html", embalse: "/gastos.html", inversion: "/inversiones.html", pendientes: "/pendientes.html"};
  addEventListener("load", () => avisa({listo: true}));
""", 1)
t = rep(t, "${ISLAS[i].sec} · en Tom, tocar aquí abriría la sección", "${ISLAS[i].sec} · toca para abrir")
t = rep(t, "    enfoca(mejor === foco ? null : mejor);\n", """    if (mejor != null && mejor === foco && RUTAS[ISLAS[mejor].id]) { avisa({abrir: RUTAS[ISLAS[mejor].id]}); return; }
    enfoca(mejor === foco ? null : mejor);
""")
t = rep(t, '  el.addEventListener("pointerdown", e => { g.arrastra = true;', """  focoEl.addEventListener("pointerdown", e => e.stopPropagation());
  focoEl.addEventListener("pointerup", e => e.stopPropagation());
  focoEl.addEventListener("click", e => { e.stopPropagation(); if (foco != null && RUTAS[ISLAS[foco].id]) avisa({abrir: RUTAS[ISLAS[foco].id]}); });
  el.addEventListener("pointerdown", e => { g.arrastra = true;""")
(AQUI.parent / "static" / "archipielago.html").write_text(t, "utf-8")
print("static/archipielago.html", len(t) // 1024, "KB")
