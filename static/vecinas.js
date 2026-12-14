/* Islas vecinas: la navegación de la web (rediseño, 14/12; Yago la eligió frente a la barra lateral).
   La isla de la sección ocupa la cabecera y a los lados asoman la anterior y la siguiente, en foto (static/islas/,
   las saca mundo/fotos-islas.sh). Tocar una, o ← y → en el teclado, o deslizar sobre la isla, viaja a ella; con las
   View Transitions entre páginas la foto de la vecina se convierte en la isla de la página nueva (mismo
   view-transition-name). Debajo, un punto por sección y Calendario, Docs y Ajustes.
   La cargan calma.js (todas las páginas de todo y gastos) y hub.html (la portada, con su archipiélago en el centro).
   Dentro de Tom no: allí la navegación y las islas son nativas. */
(() => {
  if (window.VECINAS || window.webkit?.messageHandlers?.hoy) return;
  const ORDEN = [
    {ruta: "/", n: "Hoy", isla: "archipielago"},
    {ruta: "/habitos.html", n: "Hábitos", isla: "pueblo"},
    {ruta: "/pendientes.html", n: "Pendientes", isla: "pendientes"},
    {ruta: "/entreno.html", n: "Entreno", isla: "ruina"},
    {ruta: "/salud.html", n: "Salud", isla: "arbol"},
    {ruta: "/gastos.html", n: "Gastos", isla: "embalse"},
    {ruta: "/inversiones.html", n: "Inversión", isla: "inversion"},
  ];
  const OTRAS = [["/calendario.html", "Calendario"], ["/documentos.html", "Docs"], ["/ajustes.html", "Ajustes"]];
  const ALIAS = {"/index.html": "/habitos.html", "/hoy.html": "/", "/hub.html": "/", "/carrera.html": "/entreno.html", "/sueno.html": "/salud.html",
                 "/gastos-aitana.html": "/gastos.html"};
  const aqui = ALIAS[location.pathname] || location.pathname;
  const i = ORDEN.findIndex(x => x.ruta === aqui);
  const quieto = () => matchMedia("(prefers-reduced-motion: reduce)").matches;
  const esc = s => String(s).replace(/[&<>"]/g, c => ({"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;"})[c]);

  const css = `
  html.v-con nav.c-dock { display: none !important; }
  html.v-con body:has(nav.c-dock) .app, html.v-con body:has(nav.c-dock):not(:has(.app)) { padding-bottom: calc(24px + env(safe-area-inset-bottom, 0px)) !important; }
  .v-nav { display: grid; grid-template-columns: minmax(56px, 170px) minmax(0, 1fr) minmax(56px, 170px); gap: 12px; align-items: stretch;
    margin: 12px 12px 0; }
  .v-nav.v-sin-isla { grid-template-columns: minmax(0, 1fr); }
  .v-centro { position: relative; height: clamp(180px, 28vh, 280px); border-radius: 22px; overflow: hidden; cursor: pointer; touch-action: pan-y;
    background: #E8DCC2; }
  .v-centro iframe { position: absolute; inset: 0; width: 100%; height: 100%; border: 0; background: transparent; pointer-events: none; }
  .v-centro::after { content: ""; position: absolute; inset: 0; }   /* el toque es de la caja: la isla en franja no los recibe */
  .v-centro:focus-visible, .v-lado:focus-visible, .v-puntos a:focus-visible { outline: 2px solid currentColor; outline-offset: 2px; }
  .v-lado { position: relative; border-radius: 22px; overflow: hidden; text-decoration: none; color: #fff; background: #E8DCC2;
    transition: transform .35s cubic-bezier(.3, 1.4, .5, 1), opacity .25s; opacity: .82; }
  .v-lado:hover { opacity: 1; transform: scale(1.02); }
  .v-lado img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
  .v-lado span { position: absolute; left: 0; right: 0; bottom: 0; padding: 26px 12px 10px; font: 600 14px/1.1 system-ui, sans-serif;
    background: linear-gradient(transparent, rgba(0, 0, 0, .45)); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .v-ant span { text-align: left; } .v-sig span { text-align: right; }
  .v-puntos { grid-column: 1 / -1; display: flex; align-items: center; justify-content: center; flex-wrap: wrap; gap: 4px 6px; margin-top: 2px; }
  .v-puntos a { display: inline-flex; align-items: center; justify-content: center; min-width: 24px; min-height: 28px; text-decoration: none; color: inherit; }
  .v-punto i { width: 8px; height: 8px; border-radius: 50%; background: currentColor; opacity: .25; transition: opacity .2s, width .3s; }
  .v-punto:hover i { opacity: .6; } .v-punto[aria-current] i { opacity: .9; width: 22px; border-radius: 4px; }
  .v-otra { padding: 0 10px; border-radius: 999px; font: 500 13px system-ui, sans-serif; opacity: .65; }
  .v-otra:hover, .v-otra[aria-current] { opacity: 1; }
  .v-sep { width: 1px; height: 14px; background: currentColor; opacity: .2; margin: 0 6px; }
  .v-grande { position: fixed; inset: 0; z-index: 400; background: #E8DCC2; animation: v-entra .35s ease; }
  .v-grande iframe { width: 100%; height: 100%; border: 0; }
  .v-grande button { position: absolute; top: calc(14px + env(safe-area-inset-top, 0px)); right: 14px; width: 44px; height: 44px; border-radius: 50%;
    border: 0; background: rgba(255, 255, 255, .85); color: #111; font-size: 18px; cursor: pointer; }
  @keyframes v-entra { from { opacity: 0; transform: scale(.98); } }
  /* en el móvil las vecinas solo asoman por los bordes */
  @media (max-width: 700px) {
    .v-nav { grid-template-columns: 30px minmax(0, 1fr) 30px; gap: 8px; margin: 10px 0 0; }
    .v-lado span { display: none; }
    .v-ant { border-radius: 0 16px 16px 0; } .v-sig { border-radius: 16px 0 0 16px; }
    .v-puntos { gap: 2px; flex-wrap: nowrap; } .v-puntos a { min-width: 18px; } .v-otra { padding: 0 6px; font-size: 12px; } .v-sep { margin: 0 3px; }
  }
  @media (prefers-reduced-motion: reduce) { .v-lado, .v-punto i { transition: none; } .v-grande { animation: none; } }`;

  function puntos() {
    return `<div class="v-puntos">` + ORDEN.map(x => `<a class="v-punto" href="${x.ruta}" title="${x.n}" aria-label="${x.n}"${x.ruta === aqui ? ' aria-current="page"' : ""}><i></i></a>`).join("")
      + `<span class="v-sep" aria-hidden="true"></span>`
      + OTRAS.map(([r, n]) => `<a class="v-otra" href="${r}"${r === aqui ? ' aria-current="page"' : ""}>${n}</a>`).join("") + `</div>`;
  }
  const lado = (x, clase, flecha) => `<a class="v-lado ${clase}" href="${x.ruta}" aria-label="Ir a ${x.n}"><img src="/islas/${x.isla}.webp" alt="" loading="lazy" style="view-transition-name: isla-${x.isla}"><span>${flecha === "←" ? "← " + esc(x.n) : esc(x.n) + " →"}</span></a>`;

  function vete(ruta) {
    if (!ruta || ruta === location.pathname) return;
    location.href = ruta;
  }

  /* monta(): la barra de islas. `centro` = un elemento que ya existe (el archipiélago del hub) o, sin él, la franja
     de la isla de esta sección. `antes` = dónde va (por defecto, antes de .app). */
  function monta({centro, antes} = {}) {
    if (document.querySelector(".v-nav")) return;
    document.head.insertAdjacentHTML("beforeend", `<style id="v-css">${css}</style>`);
    document.documentElement.classList.add("v-con");
    const nav = document.createElement("nav");
    nav.className = "v-nav" + (i < 0 ? " v-sin-isla" : "");
    nav.setAttribute("aria-label", "Secciones");
    if (i < 0) {
      nav.innerHTML = puntos();
    } else {
      const ant = ORDEN[(i - 1 + ORDEN.length) % ORDEN.length], sig = ORDEN[(i + 1) % ORDEN.length], yo = ORDEN[i];
      nav.innerHTML = lado(ant, "v-ant", "←") + `<div class="v-centro" tabindex="0" role="button" aria-label="Abrir la isla de ${yo.n}"></div>` + lado(sig, "v-sig", "→") + puntos();
      const caja = nav.querySelector(".v-centro");
      if (centro) {   // el hub: su archipiélago, con sus toques
        caja.replaceWith(centro);
        centro.classList.add("v-centro-propio");
        centro.style.viewTransitionName = `isla-${yo.isla}`;
      } else {
        caja.style.viewTransitionName = `isla-${yo.isla}`;
        caja.innerHTML = `<iframe src="/isla-${yo.isla}.html?modo=franja" title="Isla de ${yo.n}" tabindex="-1"></iframe>`;
        caja.addEventListener("click", () => { if (!arrastrado) abre(yo); });
        caja.addEventListener("keydown", e => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); abre(yo); } });
        datos(yo.isla);
      }
      desliza(nav.querySelector(".v-centro, .v-centro-propio") || centro, ant, sig);
      teclas(ant, sig);
    }
    const sitio = antes || document.querySelector("body > .app");
    if (sitio) sitio.before(nav); else document.body.prepend(nav);
    return nav;
  }

  // ---------- la isla de la sección: sus datos y a pantalla completa ----------
  let mundo = null;
  const trae = () => mundo || (mundo = fetch("/api/mundo", {credentials: "same-origin"}).then(r => r.ok ? r.json() : null).catch(() => null));
  const manda = (f, d) => { try { f.contentWindow.mundo?.estado(d); } catch { /* aún no */ } };
  function datos(isla) {
    addEventListener("message", async e => {
      const m = e.data?.mundo;
      if (!m || e.origin !== location.origin) return;
      const f = [...document.querySelectorAll(".v-centro iframe, .v-grande iframe")].find(x => x.contentWindow === e.source);
      if (!f) return;
      if (m.listo) { const d = await trae(); if (d?.islas?.[isla]) manda(f, {isla: d.islas[isla]}); }
      if (m.toque && f.closest(".v-centro")) abre(ORDEN[i]);
    });
  }
  function abre(yo) {
    if (document.querySelector(".v-grande")) return;
    const capa = Object.assign(document.createElement("div"), {className: "v-grande"});
    capa.innerHTML = `<iframe src="/isla-${yo.isla}.html" title="Isla de ${esc(yo.n)}"></iframe><button type="button" aria-label="Cerrar">✕</button>`;
    const cierra = () => { capa.remove(); removeEventListener("keydown", tecla, true); };
    const tecla = e => { if (e.key === "Escape") { e.stopPropagation(); cierra(); } };
    capa.querySelector("button").onclick = cierra;
    addEventListener("keydown", tecla, true);
    document.body.append(capa);
    capa.querySelector("button").focus();
  }

  // ---------- ← → del teclado y deslizar sobre la isla ----------
  function teclas(ant, sig) {
    addEventListener("keydown", e => {
      if (e.defaultPrevented || e.altKey || e.ctrlKey || e.metaKey || e.shiftKey) return;
      if (e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
      const t = e.target;
      if (t.closest?.("input, textarea, select, [contenteditable=''], [contenteditable='true'], dialog, [role='slider'], .v-grande")) return;
      if (document.querySelector("dialog[open], .v-grande")) return;
      e.preventDefault();
      vete((e.key === "ArrowLeft" ? ant : sig).ruta);
    });
  }
  let arrastrado = false;
  function desliza(el, ant, sig) {
    if (!el) return;
    let x0 = null, y0 = 0;
    el.addEventListener("pointerdown", e => { x0 = e.clientX; y0 = e.clientY; arrastrado = false; });
    el.addEventListener("pointermove", e => {
      if (x0 == null) return;
      const dx = e.clientX - x0;
      if (Math.abs(dx) > 12 && Math.abs(dx) > Math.abs(e.clientY - y0)) {
        arrastrado = true;
        if (!quieto()) el.style.transform = `translateX(${dx * 0.25}px)`;
      }
    });
    const suelta = e => {
      if (x0 == null) return;
      const dx = e.clientX - x0;
      x0 = null; el.style.transform = "";
      if (arrastrado && Math.abs(dx) > 60) vete((dx > 0 ? ant : sig).ruta);
      setTimeout(() => { arrastrado = false; }, 0);
    };
    el.addEventListener("pointerup", suelta);
    el.addEventListener("pointercancel", () => { x0 = null; el.style.transform = ""; });
  }

  window.VECINAS = {monta, ORDEN};
  // las páginas de calma.js la montan solas; el hub la monta él con su archipiélago (hub.html)
  const sola = () => { if (!document.querySelector("main.hub")) monta(); };
  document.readyState === "loading" ? addEventListener("DOMContentLoaded", sola) : sola();
})();
