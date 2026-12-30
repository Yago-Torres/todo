/* La ventana principal en Windows, sin el marco de Windows (Yago, 14/12: «que la ventana no tenga los iconos default de
   Windows y sea semitransparente donde tenga sentido»). main.rs la crea sin decoraciones, transparente y con Mica, e
   inyecta esto en cada página (initialization_script):
   - una barra de título propia: el zorro, «todo» y minimizar, maximizar y cerrar, con los colores de la página. Se
     arrastra (data-tauri-drag-region) y el doble clic maximiza. Cerrar la deja en la bandeja, como siempre.
   - el fondo de la página, translúcido: deja ver la Mica de Windows 11; las tarjetas y el texto siguen opacos.
   Los botones llaman a la ventana por el IPC de Tauri; capabilities/ventana.json solo le permite eso a esta ventana.
   30/12 (Yago: «tiene ahí el poner grande, minimizar y cerrar» dentro de la foto de Hoy): WebView2 corre esto también
   en los iframes (el archipiélago), así que solo va en la página de arriba. El botón de maximizar pasa a «restaurar»
   con la ventana maximizada, y el alto de la barra queda en --todo-marco para que las páginas de una pantalla lo
   descuenten de su 100dvh (si no, sobraban justo 36 px de scroll). */
(() => {
  if (window.__todoBarra || location.hostname !== "127.0.0.1" || window.top !== window) return;
  window.__todoBarra = true;
  const ALTO = 36;
  const llama = (orden) => window.__TAURI_INTERNALS__?.invoke(`plugin:window|${orden}`, {label: "principal"}).catch(() => {});
  const icono = (d) => `<svg viewBox="0 0 12 12" width="12" height="12" aria-hidden="true">${d}</svg>`;
  const MAX = icono('<rect x="1.5" y="1.5" width="9" height="9" rx="1.5"/>');
  const RESTAURA = icono('<rect x="1.5" y="3.5" width="7" height="7" rx="1.2"/><path d="M3.5 3.5V2.7c0-.66.54-1.2 1.2-1.2h4.6c.66 0 1.2.54 1.2 1.2v4.6c0 .66-.54 1.2-1.2 1.2h-.8"/>');
  const css = `
    html { --todo-marco: ${ALTO}px; padding-top: ${ALTO}px !important; background: var(--todo-fondo-vidrio, transparent) !important; }
    body { background-color: transparent !important; }
    #todo-barra { position: fixed; z-index: 2147483000; inset: 0 0 auto 0; height: ${ALTO}px; display: flex; align-items: center;
      gap: 8px; padding-left: 12px; color: var(--texto, #0B0B0B); font: 600 13px/1 "Work Sans", system-ui, sans-serif;
      -webkit-user-select: none; user-select: none; background: transparent; }
    #todo-barra img { width: 18px; height: 18px; border-radius: 5px; pointer-events: none; }
    #todo-barra .titulo { pointer-events: none; letter-spacing: .01em; opacity: .85; }
    #todo-barra .hueco { flex: 1; align-self: stretch; }
    #todo-barra button { width: 46px; height: ${ALTO}px; border: 0; background: transparent; color: inherit; display: grid;
      place-items: center; cursor: default; opacity: .8; }
    #todo-barra button:hover { background: color-mix(in srgb, currentColor 10%, transparent); opacity: 1; }
    #todo-barra button.cerrar:hover { background: #C42B1C; color: #fff; }
    #todo-barra svg { stroke: currentColor; stroke-width: 1; fill: none; }
    /* lo que va pegado arriba (diálogos y capas a pantalla completa) deja sitio a la barra */
    .v-grande, dialog[open] { margin-top: ${ALTO}px; }`;
  // el fondo translúcido sale del color de fondo de la propia página (claro u oscuro, el tema que sea)
  function vidrio() {
    document.documentElement.style.removeProperty("--todo-fondo-vidrio");
    const b = getComputedStyle(document.body).backgroundColor, h = getComputedStyle(document.documentElement).backgroundColor;
    const c = [b, h].find(x => x && x !== "transparent" && !/rgba\(.*,\s*0\)$/.test(x)) || "rgb(255, 255, 255)";
    const m = c.match(/\d+(\.\d+)?/g) || ["255", "255", "255"];
    document.documentElement.style.setProperty("--todo-fondo-vidrio", `rgba(${m[0]}, ${m[1]}, ${m[2]}, .82)`);
  }
  function monta() {
    if (document.getElementById("todo-barra")) return;
    const st = document.createElement("style");
    st.id = "todo-barra-css";
    st.textContent = css;
    const bar = document.createElement("div");
    bar.id = "todo-barra";
    bar.setAttribute("data-tauri-drag-region", "");
    bar.innerHTML = `<img src="/icon.svg" alt=""><span class="titulo">todo</span><span class="hueco" data-tauri-drag-region></span>
      <button type="button" class="min" aria-label="Minimizar">${icono('<path d="M1.5 6h9"/>')}</button>
      <button type="button" class="max" aria-label="Maximizar">${MAX}</button>
      <button type="button" class="cerrar" aria-label="Cerrar">${icono('<path d="M2 2l8 8M10 2l-8 8"/>')}</button>`;
    bar.querySelector(".min").onclick = () => llama("minimize");
    const max = bar.querySelector(".max");
    max.onclick = () => llama("toggle_maximize");
    // maximizar o restaurar (también con doble clic o Win+↑) cambia el tamaño de la página: ahí se mira cómo está
    let grande = null;
    const mira = () => window.__TAURI_INTERNALS__?.invoke("plugin:window|is_maximized", {label: "principal"}).then(si => {
      if (si === grande) return;
      grande = si;
      max.innerHTML = si ? RESTAURA : MAX;
      max.setAttribute("aria-label", si ? "Restaurar" : "Maximizar");
    }).catch(() => {});
    mira(); addEventListener("resize", mira);
    bar.querySelector(".cerrar").onclick = () => llama("close");
    // primero se mide el fondo de la página (sin esta hoja) y después se vuelve translúcido
    vidrio();
    document.head.append(st);
    document.body.append(bar);
    matchMedia("(prefers-color-scheme: dark)").addEventListener("change", () => { st.disabled = true; vidrio(); st.disabled = false; });
    addEventListener("calma-tema", () => { st.disabled = true; vidrio(); st.disabled = false; });   // calma.js al cambiar el tema
  }
  document.readyState === "loading" ? addEventListener("DOMContentLoaded", monta) : monta();
})();
