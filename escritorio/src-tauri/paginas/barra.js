/* La ventana principal en Windows, sin el marco de Windows (Yago, 14/12: «que la ventana no tenga los iconos default de
   Windows y sea semitransparente donde tenga sentido»). main.rs la crea sin decoraciones, transparente y con Mica, e
   inyecta esto en cada página (initialization_script):
   - una barra de título propia: el zorro, «todo» y minimizar, maximizar y cerrar, con los colores de la página. Se
     arrastra (data-tauri-drag-region) y el doble clic maximiza. Cerrar la deja en la bandeja, como siempre.
   - el fondo de la página, translúcido: deja ver la Mica de Windows 11; las tarjetas y el texto siguen opacos.
   Los botones llaman a la ventana por el IPC de Tauri; capabilities/ventana.json solo le permite eso a esta ventana. */
(() => {
  if (window.__todoBarra || location.hostname !== "127.0.0.1") return;
  window.__todoBarra = true;
  const ALTO = 36;
  const llama = (orden) => window.__TAURI_INTERNALS__?.invoke(`plugin:window|${orden}`, {label: "principal"}).catch(() => {});
  const icono = (d) => `<svg viewBox="0 0 12 12" width="12" height="12" aria-hidden="true">${d}</svg>`;
  const css = `
    html { padding-top: ${ALTO}px !important; background: var(--todo-fondo-vidrio, transparent) !important; }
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
      <button type="button" class="max" aria-label="Maximizar">${icono('<rect x="1.5" y="1.5" width="9" height="9" rx="1.5"/>')}</button>
      <button type="button" class="cerrar" aria-label="Cerrar">${icono('<path d="M2 2l8 8M10 2l-8 8"/>')}</button>`;
    bar.querySelector(".min").onclick = () => llama("minimize");
    bar.querySelector(".max").onclick = () => llama("toggle_maximize");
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
